-- ============================================================================
-- Phase 2 — Platform RPC functions (server-side business logic)
-- Migration: 021_platform_rpcs.sql
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Validate coupon and return discount amount (does NOT redeem — call at checkout)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION validate_coupon(
    p_code TEXT,
    p_restaurant_id UUID,
    p_customer_id UUID,
    p_subtotal DECIMAL
)
RETURNS TABLE (
    coupon_id UUID,
    discount_amount DECIMAL,
    is_valid BOOLEAN,
    error_message TEXT
) AS $$
DECLARE
    v_coupon coupons%ROWTYPE;
    v_discount DECIMAL(12, 2);
    v_user_uses INTEGER;
BEGIN
    SELECT * INTO v_coupon FROM coupons
    WHERE upper(code) = upper(trim(p_code))
      AND is_active = TRUE
      AND (restaurant_id IS NULL OR restaurant_id = p_restaurant_id)
      AND (starts_at IS NULL OR starts_at <= NOW())
      AND (expires_at IS NULL OR expires_at >= NOW())
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN QUERY SELECT NULL::UUID, 0::DECIMAL, FALSE, 'Invalid or expired coupon';
        RETURN;
    END IF;

    IF p_subtotal < v_coupon.min_order_amount THEN
        RETURN QUERY SELECT v_coupon.id, 0::DECIMAL, FALSE,
            format('Minimum order amount is %s', v_coupon.min_order_amount);
        RETURN;
    END IF;

    IF v_coupon.usage_limit IS NOT NULL AND v_coupon.usage_count >= v_coupon.usage_limit THEN
        RETURN QUERY SELECT v_coupon.id, 0::DECIMAL, FALSE, 'Coupon usage limit reached';
        RETURN;
    END IF;

    IF p_customer_id IS NOT NULL AND v_coupon.usage_per_user IS NOT NULL THEN
        SELECT COUNT(*) INTO v_user_uses FROM coupon_redemptions
        WHERE coupon_id = v_coupon.id AND customer_id = p_customer_id;
        IF v_user_uses >= v_coupon.usage_per_user THEN
            RETURN QUERY SELECT v_coupon.id, 0::DECIMAL, FALSE,
                'You have already used this coupon';
            RETURN;
        END IF;
    END IF;

    IF v_coupon.discount_type = 'percentage' THEN
        v_discount := ROUND(p_subtotal * v_coupon.discount_value / 100, 2);
        IF v_coupon.max_discount_amount IS NOT NULL THEN
            v_discount := LEAST(v_discount, v_coupon.max_discount_amount);
        END IF;
    ELSE
        v_discount := LEAST(v_coupon.discount_value, p_subtotal);
    END IF;

    RETURN QUERY SELECT v_coupon.id, v_discount, TRUE, NULL::TEXT;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- ---------------------------------------------------------------------------
-- Calculate and persist order financials (commission split)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION calculate_order_financials(p_order_id UUID)
RETURNS order_financials AS $$
DECLARE
    v_order orders%ROWTYPE;
    v_settings commission_settings%ROWTYPE;
    v_result order_financials%ROWTYPE;
    v_restaurant_rate DECIMAL(5, 2);
    v_driver_rate DECIMAL(5, 2);
    v_platform_rate DECIMAL(5, 2);
    v_gross DECIMAL(12, 2);
BEGIN
    SELECT * INTO v_order FROM orders WHERE id = p_order_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order not found: %', p_order_id;
    END IF;

    SELECT * INTO v_settings FROM commission_settings
    WHERE restaurant_id = v_order.restaurant_id AND is_active = TRUE
    ORDER BY effective_from DESC LIMIT 1;

    IF NOT FOUND THEN
        SELECT * INTO v_settings FROM commission_settings
        WHERE scope_type = 'platform_default' AND is_active = TRUE
        LIMIT 1;
    END IF;

    v_restaurant_rate := COALESCE(v_settings.restaurant_commission_rate, 10);
    v_driver_rate := COALESCE(v_settings.driver_commission_rate, 80);
    v_platform_rate := COALESCE(v_settings.platform_fee_rate, 5);

    v_gross := v_order.subtotal - v_order.discount_amount - COALESCE(v_order.coupon_discount, 0);

    v_result.order_id := p_order_id;
    v_result.subtotal := v_order.subtotal;
    v_result.discount_amount := v_order.discount_amount;
    v_result.coupon_discount := COALESCE(v_order.coupon_discount, 0);
    v_result.delivery_fee := COALESCE(v_order.delivery_fee, 0);
    v_result.tax_amount := COALESCE(v_order.tax_amount, 0);
    v_result.total := v_order.total;
    v_result.restaurant_commission_rate := v_restaurant_rate;
    v_result.restaurant_commission := ROUND(v_gross * v_restaurant_rate / 100, 2);
    v_result.restaurant_earnings := v_gross - v_result.restaurant_commission;
    v_result.driver_earnings := CASE
        WHEN v_order.order_type = 'delivery' AND v_order.rider_id IS NOT NULL
        THEN ROUND(v_result.delivery_fee * v_driver_rate / 100, 2)
        ELSE 0
    END;
    v_result.platform_fee := ROUND(v_gross * v_platform_rate / 100, 2);
    v_result.platform_revenue := v_result.restaurant_commission + v_result.platform_fee;
    v_result.payment_method := (
        SELECT method FROM payments WHERE order_id = p_order_id LIMIT 1
    );
    v_result.payment_status := CASE v_order.status
        WHEN 'refunded' THEN 'refunded'
        WHEN 'cancelled' THEN 'failed'
        ELSE 'paid'
    END;
    v_result.refund_amount := COALESCE(v_order.refund_amount, 0);
    v_result.calculated_at := NOW();

    INSERT INTO order_financials (
        order_id, subtotal, discount_amount, coupon_discount, delivery_fee,
        tax_amount, total, restaurant_commission_rate, restaurant_commission,
        restaurant_earnings, driver_earnings, platform_fee, platform_revenue,
        payment_method, payment_status, refund_amount, calculated_at
    ) VALUES (
        v_result.order_id, v_result.subtotal, v_result.discount_amount,
        v_result.coupon_discount, v_result.delivery_fee, v_result.tax_amount,
        v_result.total, v_result.restaurant_commission_rate,
        v_result.restaurant_commission, v_result.restaurant_earnings,
        v_result.driver_earnings, v_result.platform_fee, v_result.platform_revenue,
        v_result.payment_method, v_result.payment_status, v_result.refund_amount,
        v_result.calculated_at
    )
    ON CONFLICT (order_id) DO UPDATE SET
        subtotal = EXCLUDED.subtotal,
        discount_amount = EXCLUDED.discount_amount,
        coupon_discount = EXCLUDED.coupon_discount,
        delivery_fee = EXCLUDED.delivery_fee,
        tax_amount = EXCLUDED.tax_amount,
        total = EXCLUDED.total,
        restaurant_commission_rate = EXCLUDED.restaurant_commission_rate,
        restaurant_commission = EXCLUDED.restaurant_commission,
        restaurant_earnings = EXCLUDED.restaurant_earnings,
        driver_earnings = EXCLUDED.driver_earnings,
        platform_fee = EXCLUDED.platform_fee,
        platform_revenue = EXCLUDED.platform_revenue,
        payment_method = EXCLUDED.payment_method,
        payment_status = EXCLUDED.payment_status,
        refund_amount = EXCLUDED.refund_amount,
        calculated_at = EXCLUDED.calculated_at;

    RETURN v_result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- Redeem coupon atomically when order is confirmed
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION redeem_coupon(
    p_coupon_id UUID,
    p_order_id UUID,
    p_customer_id UUID,
    p_discount_amount DECIMAL
)
RETURNS VOID AS $$
BEGIN
    INSERT INTO coupon_redemptions (coupon_id, order_id, customer_id, discount_amount)
    VALUES (p_coupon_id, p_order_id, p_customer_id, p_discount_amount);

    UPDATE coupons SET usage_count = usage_count + 1, updated_at = NOW()
    WHERE id = p_coupon_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant execute to authenticated and anon (validate at checkout)
GRANT EXECUTE ON FUNCTION validate_coupon TO authenticated, anon;
GRANT EXECUTE ON FUNCTION calculate_order_financials TO authenticated;
GRANT EXECUTE ON FUNCTION redeem_coupon TO authenticated;
GRANT EXECUTE ON FUNCTION apply_wallet_transaction TO authenticated;
