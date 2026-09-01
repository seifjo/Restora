-- ============================================================================
-- 045: 12-digit order reference + card orders are not placed until paid
-- ============================================================================
-- Two changes to how customer orders are created:
--
-- 1. Every order gets a unique 12-digit `order_reference`. The restaurant keeps
--    its short per-restaurant `order_number` for kitchen and POS use; the
--    customer app shows the last 4 digits of the reference as "#1234".
--
-- 2. Card orders are held until the money actually arrives. The order row has
--    to exist before charging, because the amount must be computed by the
--    server from the real total (delivery fee, tax, discount) rather than
--    trusted from the client. So the row is created with `awaiting_payment`
--    set, which hides it from the restaurant and sends no notifications. The
--    Stripe webhook releases it on payment; an abandoned or failed payment
--    discards it, so no unpaid order is ever "placed".
-- ============================================================================

ALTER TABLE orders ADD COLUMN IF NOT EXISTS order_reference TEXT;
ALTER TABLE orders
    ADD COLUMN IF NOT EXISTS awaiting_payment BOOLEAN NOT NULL DEFAULT FALSE;

CREATE UNIQUE INDEX IF NOT EXISTS uq_orders_reference
    ON orders(order_reference) WHERE order_reference IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_orders_awaiting_payment
    ON orders(awaiting_payment) WHERE awaiting_payment;

-- ---------------------------------------------------------------------------
-- 12-digit reference generator
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION generate_order_reference()
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_candidate TEXT;
    v_attempt INT := 0;
BEGIN
    LOOP
        -- 12 digits, never leading zero so the printed length is stable.
        v_candidate := (100000000000::BIGINT
            + FLOOR(RANDOM() * 899999999999::BIGINT)::BIGINT)::TEXT;

        EXIT WHEN NOT EXISTS (
            SELECT 1 FROM orders WHERE order_reference = v_candidate
        );

        v_attempt := v_attempt + 1;
        IF v_attempt > 20 THEN
            RAISE EXCEPTION 'Could not allocate an order reference';
        END IF;
    END LOOP;

    RETURN v_candidate;
END;
$$;

-- Back-fill orders created before this migration.
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN SELECT id FROM orders WHERE order_reference IS NULL LOOP
        UPDATE orders
        SET order_reference = generate_order_reference()
        WHERE id = r.id;
    END LOOP;
END $$;

-- ---------------------------------------------------------------------------
-- Staff must not see an order that has not been paid for yet.
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Users can view orders in their restaurant" ON orders;
CREATE POLICY "Users can view orders in their restaurant"
    ON orders FOR SELECT
    USING (
        restaurant_id = get_user_restaurant_id()
        AND awaiting_payment = FALSE
    );

-- ---------------------------------------------------------------------------
-- CREATE CUSTOMER ORDER (adds p_awaiting_payment + order_reference)
-- Dropped first: adding a defaulted parameter would leave two overloads and
-- make existing calls ambiguous.
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS create_customer_order(
    UUID, TEXT, JSONB, UUID, TEXT, DECIMAL, DECIMAL, TEXT, TEXT, TEXT, TEXT,
    TIMESTAMPTZ, TEXT
);

CREATE OR REPLACE FUNCTION create_customer_order(
    p_restaurant_id UUID,
    p_order_type TEXT,
    p_items JSONB,
    p_address_id UUID DEFAULT NULL,
    p_delivery_address TEXT DEFAULT NULL,
    p_delivery_latitude DECIMAL DEFAULT NULL,
    p_delivery_longitude DECIMAL DEFAULT NULL,
    p_delivery_instructions TEXT DEFAULT NULL,
    p_payment_method TEXT DEFAULT 'cash',
    p_coupon_code TEXT DEFAULT NULL,
    p_notes TEXT DEFAULT NULL,
    p_scheduled_for TIMESTAMPTZ DEFAULT NULL,
    p_idempotency_key TEXT DEFAULT NULL,
    p_awaiting_payment BOOLEAN DEFAULT FALSE
)
RETURNS JSONB AS $$
DECLARE
    v_customer_id UUID;
    v_restaurant restaurants%ROWTYPE;
    v_order_id UUID;
    v_order_number INTEGER;
    v_reference TEXT;
    v_subtotal DECIMAL(12, 2) := 0;
    v_tax DECIMAL(12, 2) := 0;
    v_delivery_fee DECIMAL(12, 2) := 0;
    v_coupon_discount DECIMAL(12, 2) := 0;
    v_coupon_id UUID;
    v_total DECIMAL(12, 2);
    v_item JSONB;
    v_product products%ROWTYPE;
    v_unit_price DECIMAL(12, 2);
    v_line_total DECIMAL(12, 2);
    v_qty INTEGER;
    v_item_id UUID;
    v_existing UUID;
    v_addr customer_addresses%ROWTYPE;
    v_cust customers%ROWTYPE;
BEGIN
    v_customer_id := get_customer_id();
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer authentication required';
    END IF;

    SELECT * INTO v_cust FROM customers WHERE id = v_customer_id;

    IF p_idempotency_key IS NOT NULL THEN
        SELECT id INTO v_existing FROM orders
        WHERE idempotency_key = p_idempotency_key AND customer_id = v_customer_id;
        IF FOUND THEN
            RETURN jsonb_build_object('order_id', v_existing, 'duplicate', true);
        END IF;
    END IF;

    IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'Order must contain at least one item';
    END IF;

    IF p_order_type NOT IN ('delivery', 'takeaway') THEN
        RAISE EXCEPTION 'Invalid order type for customer checkout';
    END IF;

    SELECT * INTO v_restaurant FROM restaurants
    WHERE id = p_restaurant_id AND status = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Restaurant not available';
    END IF;

    IF v_restaurant.availability_status NOT IN ('open', 'busy') THEN
        RAISE EXCEPTION 'Restaurant is not accepting orders right now';
    END IF;

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        SELECT * INTO v_product FROM products
        WHERE id = (v_item->>'product_id')::UUID
          AND restaurant_id = p_restaurant_id
          AND is_active = TRUE AND is_available = TRUE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Product unavailable: %', v_item->>'product_id';
        END IF;

        v_qty := GREATEST(1, COALESCE((v_item->>'quantity')::INTEGER, 1));
        v_unit_price := COALESCE(v_product.discount_price, v_product.price);
        v_line_total := v_unit_price * v_qty
            + COALESCE((v_item->>'modifier_total')::DECIMAL, 0);
        v_subtotal := v_subtotal + v_line_total;
    END LOOP;

    IF v_subtotal < v_restaurant.minimum_order THEN
        RAISE EXCEPTION 'Minimum order amount is %', v_restaurant.minimum_order;
    END IF;

    IF p_order_type = 'delivery' THEN
        v_delivery_fee := COALESCE(v_restaurant.delivery_fee, 0);
        IF p_address_id IS NOT NULL THEN
            SELECT * INTO v_addr FROM customer_addresses
            WHERE id = p_address_id AND customer_id = v_customer_id;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'Invalid delivery address';
            END IF;
        ELSIF p_delivery_address IS NULL OR char_length(trim(p_delivery_address)) = 0 THEN
            RAISE EXCEPTION 'Delivery address is required';
        END IF;
    END IF;

    IF p_coupon_code IS NOT NULL AND char_length(trim(p_coupon_code)) > 0 THEN
        SELECT c.coupon_id, c.discount_amount INTO v_coupon_id, v_coupon_discount
        FROM validate_coupon(p_coupon_code, p_restaurant_id, v_customer_id, v_subtotal) c
        WHERE c.is_valid = TRUE;
        IF v_coupon_id IS NULL THEN
            RAISE EXCEPTION 'Invalid coupon';
        END IF;
    END IF;

    v_tax := ROUND(v_subtotal * COALESCE(v_restaurant.tax_rate, 0) / 100, 2);
    v_total := v_subtotal - v_coupon_discount + v_tax + v_delivery_fee;
    IF v_total < 0 THEN v_total := 0; END IF;

    v_order_id := uuid_generate_v4();
    v_order_number := next_order_number(p_restaurant_id);
    v_reference := generate_order_reference();

    INSERT INTO orders (
        id, restaurant_id, order_number, order_reference, order_type, customer_id,
        customer_address_id, customer_name, customer_phone,
        delivery_address, delivery_latitude, delivery_longitude,
        delivery_instructions, delivery_fee, coupon_id, coupon_code,
        coupon_discount, notes, subtotal, tax_amount, total,
        status, order_source, scheduled_for, is_scheduled,
        idempotency_key, sync_status, awaiting_payment
    ) VALUES (
        v_order_id, p_restaurant_id, v_order_number, v_reference, p_order_type,
        v_customer_id,
        p_address_id, v_cust.display_name, v_cust.phone,
        COALESCE(p_delivery_address, v_addr.address_line),
        COALESCE(p_delivery_latitude, v_addr.latitude),
        COALESCE(p_delivery_longitude, v_addr.longitude),
        COALESCE(p_delivery_instructions, v_addr.delivery_instructions),
        v_delivery_fee, v_coupon_id, p_coupon_code, v_coupon_discount,
        p_notes, v_subtotal, v_tax, v_total,
        'pending', 'customer_app', p_scheduled_for, p_scheduled_for IS NOT NULL,
        p_idempotency_key, 'synced', COALESCE(p_awaiting_payment, FALSE)
    );

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        SELECT * INTO v_product FROM products
        WHERE id = (v_item->>'product_id')::UUID;
        v_qty := GREATEST(1, COALESCE((v_item->>'quantity')::INTEGER, 1));
        v_unit_price := COALESCE(v_product.discount_price, v_product.price);
        v_line_total := v_unit_price * v_qty
            + COALESCE((v_item->>'modifier_total')::DECIMAL, 0);
        v_item_id := uuid_generate_v4();

        INSERT INTO order_items (
            id, order_id, product_id, product_name, unit_price,
            quantity, total_price, modifiers, modifier_total, notes
        ) VALUES (
            v_item_id, v_order_id, v_product.id, v_product.name, v_unit_price,
            v_qty, v_line_total,
            COALESCE(v_item->'modifiers', '[]'::jsonb),
            COALESCE((v_item->>'modifier_total')::DECIMAL, 0),
            v_item->>'notes'
        );
    END LOOP;

    INSERT INTO payments (order_id, method, amount, status, sync_status)
    VALUES (v_order_id, p_payment_method, v_total, 'pending', 'synced');

    IF v_coupon_id IS NOT NULL THEN
        PERFORM redeem_coupon(v_coupon_id, v_order_id, v_customer_id, v_coupon_discount);
    END IF;

    PERFORM calculate_order_financials(v_order_id);

    -- An order awaiting payment is not announced to anyone: the restaurant must
    -- not start cooking, and telling the customer it is "placed" would be false.
    -- release_paid_order() sends these once the payment settles.
    IF NOT COALESCE(p_awaiting_payment, FALSE) THEN
        PERFORM notify_restaurant_staff(
            p_restaurant_id,
            'New order #' || v_order_number,
            'A customer placed a new ' || p_order_type || ' order.',
            'new_order', 'order', v_order_id
        );

        PERFORM enqueue_notification(
            'customer', v_customer_id,
            'Order placed',
            'Your order #' || v_order_number || ' was submitted.',
            'order_created', 'order', v_order_id
        );
    END IF;

    RETURN jsonb_build_object(
        'order_id', v_order_id,
        'order_number', v_order_number,
        'order_reference', v_reference,
        'total', v_total,
        'awaiting_payment', COALESCE(p_awaiting_payment, FALSE),
        'status', 'pending'
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION create_customer_order(
    UUID, TEXT, JSONB, UUID, TEXT, DECIMAL, DECIMAL, TEXT, TEXT, TEXT, TEXT,
    TIMESTAMPTZ, TEXT, BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- Release a held order once its payment has settled.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION release_paid_order(p_order_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_order orders%ROWTYPE;
BEGIN
    SELECT * INTO v_order FROM orders WHERE id = p_order_id;
    IF NOT FOUND OR NOT v_order.awaiting_payment THEN
        RETURN;
    END IF;

    UPDATE orders SET awaiting_payment = FALSE WHERE id = p_order_id;

    PERFORM notify_restaurant_staff(
        v_order.restaurant_id,
        'New order #' || v_order.order_number,
        'A customer placed a new ' || v_order.order_type || ' order.',
        'new_order', 'order', p_order_id
    );

    IF v_order.customer_id IS NOT NULL THEN
        PERFORM enqueue_notification(
            'customer', v_order.customer_id,
            'Order placed',
            'Your order #' || v_order.order_number || ' was submitted.',
            'order_created', 'order', p_order_id
        );
    END IF;
END;
$$;

REVOKE ALL ON FUNCTION release_paid_order(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION release_paid_order(UUID) TO service_role;

-- ---------------------------------------------------------------------------
-- Discard an order whose card payment never completed.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION discard_unpaid_online_order(p_order_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_customer_id UUID := get_customer_id();
    v_order orders%ROWTYPE;
BEGIN
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer authentication required';
    END IF;

    SELECT * INTO v_order FROM orders
    WHERE id = p_order_id AND customer_id = v_customer_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('discarded', FALSE);
    END IF;

    -- Only ever removes an order that was never released and never paid, so a
    -- settled or in-progress order cannot be deleted through this path.
    IF NOT v_order.awaiting_payment OR v_order.status <> 'pending' THEN
        RETURN jsonb_build_object('discarded', FALSE);
    END IF;

    IF EXISTS (
        SELECT 1 FROM payments
        WHERE order_id = p_order_id AND status = 'paid'
    ) THEN
        RETURN jsonb_build_object('discarded', FALSE);
    END IF;

    -- Give the coupon back before the order disappears.
    DELETE FROM coupon_redemptions WHERE order_id = p_order_id;
    DELETE FROM order_financials WHERE order_id = p_order_id;
    DELETE FROM payments WHERE order_id = p_order_id;
    DELETE FROM order_items WHERE order_id = p_order_id;
    DELETE FROM orders WHERE id = p_order_id;

    RETURN jsonb_build_object('discarded', TRUE);
END;
$$;

GRANT EXECUTE ON FUNCTION discard_unpaid_online_order(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- Settlement now also releases a held order.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION settle_order_payment(
    p_provider_payment_id TEXT,
    p_status TEXT,
    p_failure_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_order_id UUID;
    v_paid BOOLEAN := p_status = 'paid';
BEGIN
    IF p_status NOT IN ('pending', 'paid', 'failed', 'refunded') THEN
        RAISE EXCEPTION 'Invalid payment status %', p_status;
    END IF;

    UPDATE payments
    SET status = p_status,
        failure_reason = p_failure_reason,
        paid_at = CASE WHEN v_paid THEN NOW() ELSE paid_at END
    WHERE provider_payment_id = p_provider_payment_id
    RETURNING order_id INTO v_order_id;

    IF v_order_id IS NULL THEN
        RETURN jsonb_build_object('updated', FALSE);
    END IF;

    UPDATE order_financials
    SET payment_status = CASE WHEN v_paid THEN 'paid' ELSE payment_status END
    WHERE order_id = v_order_id;

    -- Guard the notification: a failure here would make the webhook return an
    -- error and Stripe would retry an already-settled payment.
    IF v_paid THEN
        -- The restaurant only learns about the order once the money is in.
        PERFORM release_paid_order(v_order_id);

        PERFORM enqueue_notification(
            'customer', o.customer_id,
            'Payment received',
            'We received your payment for order #' || o.order_number || '.',
            'payment_received', 'order', v_order_id
        )
        FROM orders o
        WHERE o.id = v_order_id AND o.customer_id IS NOT NULL;
    END IF;

    RETURN jsonb_build_object('updated', TRUE, 'order_id', v_order_id);
END;
$$;

REVOKE ALL ON FUNCTION settle_order_payment(TEXT, TEXT, TEXT)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION settle_order_payment(TEXT, TEXT, TEXT) TO service_role;
