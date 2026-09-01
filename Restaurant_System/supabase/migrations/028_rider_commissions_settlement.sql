-- ============================================================================
-- Phase 8 — Rider commissions, wallet settlement, FCM webhook prep
-- Migration: 028_rider_commissions_settlement.sql
-- ============================================================================

-- Ensure driver wallet exists (idempotent).
CREATE OR REPLACE FUNCTION ensure_driver_wallet(p_rider_id UUID)
RETURNS UUID AS $$
DECLARE
    v_wallet_id UUID;
BEGIN
    SELECT id INTO v_wallet_id
    FROM wallets
    WHERE owner_type = 'driver' AND owner_id = p_rider_id;

    IF NOT FOUND THEN
        INSERT INTO wallets (owner_type, owner_id)
        VALUES ('driver', p_rider_id)
        RETURNING id INTO v_wallet_id;
    END IF;

    RETURN v_wallet_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Mark delivery complete, calculate financials, credit driver wallet.
CREATE OR REPLACE FUNCTION rider_complete_delivery(
    p_order_id UUID,
    p_rider_id UUID
)
RETURNS JSONB AS $$
DECLARE
    v_order orders%ROWTYPE;
    v_fin order_financials%ROWTYPE;
    v_wallet_id UUID;
BEGIN
    SELECT * INTO v_order FROM orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order not found';
    END IF;

    IF v_order.rider_id IS DISTINCT FROM p_rider_id THEN
        RAISE EXCEPTION 'Order is not assigned to this rider';
    END IF;

    IF v_order.status = 'delivered' THEN
        PERFORM calculate_order_financials(p_order_id);
        SELECT * INTO v_fin FROM order_financials WHERE order_id = p_order_id;
        RETURN jsonb_build_object(
            'order_id', p_order_id,
            'status', 'delivered',
            'driver_earnings', COALESCE(v_fin.driver_earnings, 0),
            'delivery_fee', COALESCE(v_fin.delivery_fee, v_order.delivery_fee, 0)
        );
    END IF;

    IF v_order.status NOT IN ('out_for_delivery', 'ready') THEN
        RAISE EXCEPTION 'Cannot deliver order in status %', v_order.status;
    END IF;

    UPDATE orders SET
        status = 'delivered',
        delivered_at = NOW(),
        completed_at = NOW(),
        updated_at = NOW()
    WHERE id = p_order_id;

    PERFORM calculate_order_financials(p_order_id);
    SELECT * INTO v_fin FROM order_financials WHERE order_id = p_order_id;

    IF COALESCE(v_fin.driver_earnings, 0) > 0 THEN
        v_wallet_id := ensure_driver_wallet(p_rider_id);
        PERFORM apply_wallet_transaction(
            v_wallet_id,
            'earning',
            v_fin.driver_earnings,
            'order',
            p_order_id,
            format('Delivery earnings for order #%s', v_order.order_number),
            'driver-earning-' || p_order_id::text,
            NULL
        );
    END IF;

    IF v_order.customer_id IS NOT NULL THEN
        PERFORM enqueue_notification(
            'customer', v_order.customer_id,
            'Order delivered',
            'Order #' || v_order.order_number || ' has been delivered.',
            'order_delivered', 'order', p_order_id
        );
    END IF;

    RETURN jsonb_build_object(
        'order_id', p_order_id,
        'status', 'delivered',
        'driver_earnings', COALESCE(v_fin.driver_earnings, 0),
        'delivery_fee', COALESCE(v_fin.delivery_fee, v_order.delivery_fee, 0)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Rider earnings summary (Delivra uses anon + rider id).
CREATE OR REPLACE FUNCTION get_rider_earnings_summary(p_rider_id UUID)
RETURNS JSONB AS $$
DECLARE
    v_wallet_balance DECIMAL(14, 2) := 0;
    v_total_earnings DECIMAL(14, 2) := 0;
    v_delivery_count INT := 0;
    v_commission_rate DECIMAL(5, 2) := 80;
    v_restaurant_id UUID;
BEGIN
    SELECT COALESCE(w.balance, 0) INTO v_wallet_balance
    FROM wallets w
    WHERE w.owner_type = 'driver' AND w.owner_id = p_rider_id;

    SELECT
        COALESCE(SUM(of.driver_earnings), 0),
        COUNT(*)
    INTO v_total_earnings, v_delivery_count
    FROM orders o
    JOIN order_financials of ON of.order_id = o.id
    WHERE o.rider_id = p_rider_id
      AND o.order_type = 'delivery'
      AND o.status = 'delivered';

    SELECT r.restaurant_id INTO v_restaurant_id
    FROM riders r WHERE r.id = p_rider_id;

    IF v_restaurant_id IS NOT NULL THEN
        SELECT cs.driver_commission_rate INTO v_commission_rate
        FROM commission_settings cs
        WHERE cs.restaurant_id = v_restaurant_id AND cs.is_active = TRUE
        ORDER BY cs.effective_from DESC
        LIMIT 1;
    END IF;

    IF v_commission_rate IS NULL THEN
        SELECT cs.driver_commission_rate INTO v_commission_rate
        FROM commission_settings cs
        WHERE cs.scope_type = 'platform_default' AND cs.is_active = TRUE
        LIMIT 1;
    END IF;

    RETURN jsonb_build_object(
        'wallet_balance', COALESCE(v_wallet_balance, 0),
        'total_earnings', COALESCE(v_total_earnings, 0),
        'delivery_count', COALESCE(v_delivery_count, 0),
        'driver_commission_rate', COALESCE(v_commission_rate, 80)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- Delivered orders with persisted driver earnings.
CREATE OR REPLACE FUNCTION get_rider_delivery_history(
    p_rider_id UUID,
    p_limit INT DEFAULT 50
)
RETURNS TABLE (
    id UUID,
    order_number INT,
    status TEXT,
    total DECIMAL,
    delivery_fee DECIMAL,
    driver_earnings DECIMAL,
    delivered_at TIMESTAMPTZ,
    customer_name TEXT,
    delivery_address TEXT
) AS $$
BEGIN
    RETURN QUERY
    SELECT
        o.id,
        o.order_number,
        o.status,
        o.total,
        COALESCE(of.delivery_fee, o.delivery_fee, 0::DECIMAL),
        COALESCE(of.driver_earnings, 0::DECIMAL),
        o.delivered_at,
        o.customer_name,
        o.delivery_address
    FROM orders o
    LEFT JOIN order_financials of ON of.order_id = o.id
    WHERE o.rider_id = p_rider_id
      AND o.order_type = 'delivery'
      AND o.status = 'delivered'
    ORDER BY o.delivered_at DESC NULLS LAST
    LIMIT GREATEST(p_limit, 1);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- Owner reads commission settings for their restaurant.
CREATE OR REPLACE FUNCTION get_owner_commission_settings(p_restaurant_id UUID)
RETURNS JSONB AS $$
DECLARE
    v_settings commission_settings%ROWTYPE;
    v_default commission_settings%ROWTYPE;
BEGIN
    IF p_restaurant_id <> get_user_restaurant_id() AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT * INTO v_settings FROM commission_settings
    WHERE restaurant_id = p_restaurant_id AND is_active = TRUE
    ORDER BY effective_from DESC
    LIMIT 1;

    SELECT * INTO v_default FROM commission_settings
    WHERE scope_type = 'platform_default' AND is_active = TRUE
    LIMIT 1;

    RETURN jsonb_build_object(
        'restaurant_id', p_restaurant_id,
        'driver_commission_rate',
            COALESCE(v_settings.driver_commission_rate, v_default.driver_commission_rate, 80),
        'restaurant_commission_rate',
            COALESCE(v_settings.restaurant_commission_rate, v_default.restaurant_commission_rate, 10),
        'platform_fee_rate',
            COALESCE(v_settings.platform_fee_rate, v_default.platform_fee_rate, 5),
        'has_restaurant_override', v_settings.id IS NOT NULL,
        'platform_default_driver_rate', COALESCE(v_default.driver_commission_rate, 80)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- Owner sets per-restaurant driver commission (% of delivery fee).
CREATE OR REPLACE FUNCTION upsert_owner_commission_settings(
    p_restaurant_id UUID,
    p_driver_commission_rate DECIMAL,
    p_restaurant_commission_rate DECIMAL DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_id UUID;
BEGIN
    IF p_restaurant_id <> get_user_restaurant_id() AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    IF p_driver_commission_rate < 0 OR p_driver_commission_rate > 100 THEN
        RAISE EXCEPTION 'Driver commission rate must be between 0 and 100';
    END IF;

    UPDATE commission_settings
    SET is_active = FALSE, updated_at = NOW()
    WHERE restaurant_id = p_restaurant_id AND is_active = TRUE;

    INSERT INTO commission_settings (
        scope_type,
        restaurant_id,
        driver_commission_rate,
        restaurant_commission_rate,
        platform_fee_rate,
        is_active
    ) VALUES (
        'restaurant',
        p_restaurant_id,
        p_driver_commission_rate,
        COALESCE(
            p_restaurant_commission_rate,
            (
                SELECT restaurant_commission_rate
                FROM commission_settings
                WHERE scope_type = 'platform_default' AND is_active = TRUE
                LIMIT 1
            ),
            10
        ),
        COALESCE(
            (
                SELECT platform_fee_rate
                FROM commission_settings
                WHERE scope_type = 'platform_default' AND is_active = TRUE
                LIMIT 1
            ),
            5
        ),
        TRUE
    )
    RETURNING id INTO v_id;

    RETURN jsonb_build_object(
        'id', v_id,
        'restaurant_id', p_restaurant_id,
        'driver_commission_rate', p_driver_commission_rate
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Back-fill financials for delivered orders missing breakdown.
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN
        SELECT o.id
        FROM orders o
        LEFT JOIN order_financials of ON of.order_id = o.id
        WHERE of.order_id IS NULL
          AND o.status IN ('delivered', 'completed')
    LOOP
        PERFORM calculate_order_financials(r.id);
    END LOOP;

    FOR r IN
        SELECT o.id
        FROM orders o
        JOIN order_financials of ON of.order_id = o.id
        WHERE o.status IN ('delivered', 'completed')
          AND of.driver_earnings = 0
          AND o.order_type = 'delivery'
          AND o.rider_id IS NOT NULL
          AND COALESCE(o.delivery_fee, 0) > 0
    LOOP
        PERFORM calculate_order_financials(r.id);
    END LOOP;
END $$;

GRANT EXECUTE ON FUNCTION ensure_driver_wallet(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION rider_complete_delivery(UUID, UUID) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_rider_earnings_summary(UUID) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_rider_delivery_history(UUID, INT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_owner_commission_settings(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION upsert_owner_commission_settings(UUID, DECIMAL, DECIMAL) TO authenticated;
