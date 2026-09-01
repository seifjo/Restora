-- ============================================================================
-- Phase 3 — Checkout & restaurant order operations (backend RPCs)
-- Migration: 022_checkout_backend.sql
-- ============================================================================

-- Customer-app payments may not have shift/cashier
ALTER TABLE payments ALTER COLUMN shift_id DROP NOT NULL;
ALTER TABLE payments ALTER COLUMN cashier_id DROP NOT NULL;

CREATE OR REPLACE FUNCTION next_order_number(p_restaurant_id UUID)
RETURNS INTEGER AS $$
DECLARE
    v_next INTEGER;
BEGIN
    SELECT COALESCE(MAX(order_number), 0) + 1 INTO v_next
    FROM orders WHERE restaurant_id = p_restaurant_id;
    RETURN v_next;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION enqueue_notification(
    p_recipient_type TEXT,
    p_recipient_id UUID,
    p_title TEXT,
    p_body TEXT,
    p_notification_type TEXT,
    p_reference_type TEXT DEFAULT NULL,
    p_reference_id UUID DEFAULT NULL,
    p_data JSONB DEFAULT '{}'
)
RETURNS UUID AS $$
DECLARE
    v_id UUID;
BEGIN
    INSERT INTO notifications (
        recipient_type, recipient_id, title, body,
        notification_type, reference_type, reference_id, data
    ) VALUES (
        p_recipient_type, p_recipient_id, p_title, p_body,
        p_notification_type, p_reference_type, p_reference_id, p_data
    ) RETURNING id INTO v_id;
    RETURN v_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION notify_restaurant_staff(
    p_restaurant_id UUID,
    p_title TEXT,
    p_body TEXT,
    p_notification_type TEXT,
    p_reference_type TEXT DEFAULT NULL,
    p_reference_id UUID DEFAULT NULL
)
RETURNS VOID AS $$
BEGIN
    INSERT INTO notifications (
        recipient_type, recipient_id, title, body,
        notification_type, reference_type, reference_id
    )
    SELECT 'staff', p.id, p_title, p_body,
           p_notification_type, p_reference_type, p_reference_id
    FROM profiles p
    WHERE p.restaurant_id = p_restaurant_id
      AND p.status = 'active'
      AND p.role IN ('owner', 'manager', 'cashier', 'kitchen');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- CREATE CUSTOMER ORDER
-- p_items: [{ "product_id": "uuid", "quantity": 1, "modifier_total": 0,
--             "modifiers": [], "notes": null }]
-- ---------------------------------------------------------------------------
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
    p_idempotency_key TEXT DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_customer_id UUID;
    v_restaurant restaurants%ROWTYPE;
    v_order_id UUID;
    v_order_number INTEGER;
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

    INSERT INTO orders (
        id, restaurant_id, order_number, order_type, customer_id,
        customer_address_id, customer_name, customer_phone,
        delivery_address, delivery_latitude, delivery_longitude,
        delivery_instructions, delivery_fee, coupon_id, coupon_code,
        coupon_discount, notes, subtotal, tax_amount, total,
        status, order_source, scheduled_for, is_scheduled,
        idempotency_key, sync_status
    ) VALUES (
        v_order_id, p_restaurant_id, v_order_number, p_order_type, v_customer_id,
        p_address_id, v_cust.display_name, v_cust.phone,
        COALESCE(p_delivery_address, v_addr.address_line),
        COALESCE(p_delivery_latitude, v_addr.latitude),
        COALESCE(p_delivery_longitude, v_addr.longitude),
        COALESCE(p_delivery_instructions, v_addr.delivery_instructions),
        v_delivery_fee, v_coupon_id, p_coupon_code, v_coupon_discount,
        p_notes, v_subtotal, v_tax, v_total,
        'pending', 'customer_app', p_scheduled_for, p_scheduled_for IS NOT NULL,
        p_idempotency_key, 'synced'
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

    RETURN jsonb_build_object(
        'order_id', v_order_id,
        'order_number', v_order_number,
        'total', v_total,
        'status', 'pending'
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- RESTAURANT ACCEPT / REJECT (staff via Restora)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION restaurant_accept_order(
    p_order_id UUID,
    p_preparation_minutes INTEGER DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_order orders%ROWTYPE;
BEGIN
    SELECT * INTO v_order FROM orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order not found';
    END IF;

    IF v_order.restaurant_id <> get_user_restaurant_id() THEN
        RAISE EXCEPTION 'Not authorized for this order';
    END IF;

    IF v_order.status <> 'pending' THEN
        RAISE EXCEPTION 'Order is not pending (current: %)', v_order.status;
    END IF;

    UPDATE orders SET
        status = 'confirmed',
        preparation_time_minutes = p_preparation_minutes,
        updated_at = NOW()
    WHERE id = p_order_id;

    IF v_order.customer_id IS NOT NULL THEN
        PERFORM enqueue_notification(
            'customer', v_order.customer_id,
            'Order accepted',
            'Your order #' || v_order.order_number || ' was accepted.',
            'order_accepted', 'order', p_order_id
        );
    END IF;

    RETURN jsonb_build_object('order_id', p_order_id, 'status', 'confirmed');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION restaurant_reject_order(
    p_order_id UUID,
    p_reason TEXT DEFAULT 'Rejected by restaurant'
)
RETURNS JSONB AS $$
DECLARE
    v_order orders%ROWTYPE;
BEGIN
    SELECT * INTO v_order FROM orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order not found';
    END IF;

    IF v_order.restaurant_id <> get_user_restaurant_id() THEN
        RAISE EXCEPTION 'Not authorized for this order';
    END IF;

    IF v_order.status NOT IN ('pending', 'confirmed') THEN
        RAISE EXCEPTION 'Cannot reject order in status %', v_order.status;
    END IF;

    UPDATE orders SET
        status = 'rejected',
        rejection_reason = p_reason,
        rejected_at = NOW(),
        updated_at = NOW()
    WHERE id = p_order_id;

    IF v_order.customer_id IS NOT NULL THEN
        PERFORM enqueue_notification(
            'customer', v_order.customer_id,
            'Order rejected',
            'Your order #' || v_order.order_number || ' was rejected.',
            'order_rejected', 'order', p_order_id
        );
    END IF;

    RETURN jsonb_build_object('order_id', p_order_id, 'status', 'rejected');
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- STAFF status update with actor logging
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION staff_update_order_status(
    p_order_id UUID,
    p_new_status TEXT,
    p_note TEXT DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_order orders%ROWTYPE;
    v_role TEXT;
BEGIN
    SELECT * INTO v_order FROM orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order not found';
    END IF;

    IF v_order.restaurant_id <> get_user_restaurant_id() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    v_role := get_user_role();
    IF v_role NOT IN ('owner', 'manager', 'cashier', 'kitchen') THEN
        RAISE EXCEPTION 'Insufficient permissions';
    END IF;

    UPDATE orders SET status = p_new_status, updated_at = NOW()
    WHERE id = p_order_id;

    IF v_order.customer_id IS NOT NULL THEN
        PERFORM enqueue_notification(
            'customer', v_order.customer_id,
            'Order update',
            'Order #' || v_order.order_number || ' is now ' || p_new_status || '.',
            'order_status', 'order', p_order_id
        );
    END IF;

    IF p_new_status IN ('delivered', 'completed') THEN
        PERFORM calculate_order_financials(p_order_id);
    END IF;

    RETURN jsonb_build_object('order_id', p_order_id, 'status', p_new_status);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- Rider location upsert (Delivra + future auth)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION upsert_rider_location(
    p_rider_id UUID,
    p_latitude DECIMAL,
    p_longitude DECIMAL,
    p_accuracy_meters DECIMAL DEFAULT NULL,
    p_heading DECIMAL DEFAULT NULL,
    p_speed_mps DECIMAL DEFAULT NULL,
    p_active_order_id UUID DEFAULT NULL
)
RETURNS VOID AS $$
BEGIN
    INSERT INTO rider_locations (
        rider_id, latitude, longitude, accuracy_meters,
        heading, speed_mps, is_on_active_delivery, active_order_id, updated_at
    ) VALUES (
        p_rider_id, p_latitude, p_longitude, p_accuracy_meters,
        p_heading, p_speed_mps, p_active_order_id IS NOT NULL, p_active_order_id, NOW()
    )
    ON CONFLICT (rider_id) DO UPDATE SET
        latitude = EXCLUDED.latitude,
        longitude = EXCLUDED.longitude,
        accuracy_meters = EXCLUDED.accuracy_meters,
        heading = EXCLUDED.heading,
        speed_mps = EXCLUDED.speed_mps,
        is_on_active_delivery = EXCLUDED.is_on_active_delivery,
        active_order_id = EXCLUDED.active_order_id,
        updated_at = NOW();

    INSERT INTO rider_location_history (
        rider_id, order_id, latitude, longitude, accuracy_meters
    ) VALUES (
        p_rider_id, p_active_order_id, p_latitude, p_longitude, p_accuracy_meters
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION create_customer_order TO authenticated;
GRANT EXECUTE ON FUNCTION restaurant_accept_order TO authenticated;
GRANT EXECUTE ON FUNCTION restaurant_reject_order TO authenticated;
GRANT EXECUTE ON FUNCTION staff_update_order_status TO authenticated;
GRANT EXECUTE ON FUNCTION upsert_rider_location TO authenticated, anon;
GRANT EXECUTE ON FUNCTION notify_restaurant_staff TO authenticated;
