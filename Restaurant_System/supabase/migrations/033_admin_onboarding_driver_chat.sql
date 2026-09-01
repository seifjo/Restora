-- ============================================================================
-- Phase 12 — Auto-provision restaurants, driver applications, restaurant↔driver chat
-- Migration: 033_admin_onboarding_driver_chat.sql
-- ============================================================================

CREATE OR REPLACE FUNCTION ensure_restaurant_wallet(p_restaurant_id UUID)
RETURNS UUID AS $$
DECLARE
    v_wallet_id UUID;
BEGIN
    SELECT id INTO v_wallet_id
    FROM wallets
    WHERE owner_type = 'restaurant' AND owner_id = p_restaurant_id;

    IF NOT FOUND THEN
        INSERT INTO wallets (owner_type, owner_id)
        VALUES ('restaurant', p_restaurant_id)
        RETURNING id INTO v_wallet_id;
    END IF;

    RETURN v_wallet_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- Dashboard stats — add pending driver applications
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_platform_dashboard_stats()
RETURNS JSONB AS $$
BEGIN
    IF NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    RETURN jsonb_build_object(
        'restaurants', (SELECT COUNT(*) FROM restaurants),
        'orders_today', (
            SELECT COUNT(*) FROM orders
            WHERE created_at >= date_trunc('day', NOW() AT TIME ZONE 'UTC')
        ),
        'orders_total', (SELECT COUNT(*) FROM orders),
        'pending_restaurant_apps', (
            SELECT COUNT(*) FROM restaurant_applications WHERE status = 'pending'
        ),
        'pending_driver_apps', (
            SELECT COUNT(*) FROM driver_applications WHERE status = 'pending'
        ),
        'active_drivers', (
            SELECT COUNT(*) FROM riders WHERE is_online = TRUE AND status = 'ACTIVE'
        ),
        'revenue_today', (
            SELECT COALESCE(SUM(total), 0) FROM orders
            WHERE created_at >= date_trunc('day', NOW() AT TIME ZONE 'UTC')
              AND status NOT IN ('cancelled', 'rejected', 'refunded')
        ),
        'customers', (SELECT COUNT(*) FROM customers WHERE status = 'active')
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- ---------------------------------------------------------------------------
-- Restaurant approval — provision restaurant + branch + owner profile
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION review_restaurant_application(
    p_application_id UUID,
    p_action TEXT,
    p_rejection_reason TEXT DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_app restaurant_applications%ROWTYPE;
    v_restaurant_id UUID;
    v_branch_id UUID;
BEGIN
    IF NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    IF p_action NOT IN ('approve', 'reject') THEN
        RAISE EXCEPTION 'Invalid action';
    END IF;

    SELECT * INTO v_app FROM restaurant_applications
    WHERE id = p_application_id FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Application not found';
    END IF;

    IF v_app.status <> 'pending' THEN
        RAISE EXCEPTION 'Application already reviewed';
    END IF;

    IF p_action = 'reject' THEN
        UPDATE restaurant_applications SET
            status = 'rejected',
            reviewed_by = auth.uid(),
            reviewed_at = NOW(),
            rejection_reason = p_rejection_reason
        WHERE id = p_application_id;

        RETURN jsonb_build_object(
            'application_id', p_application_id,
            'status', 'rejected'
        );
    END IF;

    INSERT INTO restaurants (name, address, phone, email, status)
    VALUES (
        v_app.restaurant_name,
        v_app.address,
        v_app.phone,
        v_app.email,
        'active'
    )
    RETURNING id INTO v_restaurant_id;

    INSERT INTO branches (restaurant_id, name, address, phone, status)
    VALUES (
        v_restaurant_id,
        'Main',
        COALESCE(v_app.address, 'Main branch'),
        v_app.phone,
        'active'
    )
    RETURNING id INTO v_branch_id;

    PERFORM ensure_restaurant_wallet(v_restaurant_id);

    IF v_app.applicant_user_id IS NOT NULL THEN
        INSERT INTO profiles (
            id, restaurant_id, branch_id, email, display_name, phone, role, status
        ) VALUES (
            v_app.applicant_user_id,
            v_restaurant_id,
            v_branch_id,
            v_app.email,
            v_app.owner_name,
            v_app.phone,
            'owner',
            'active'
        )
        ON CONFLICT (id) DO UPDATE SET
            restaurant_id = EXCLUDED.restaurant_id,
            branch_id = EXCLUDED.branch_id,
            email = EXCLUDED.email,
            display_name = EXCLUDED.display_name,
            phone = EXCLUDED.phone,
            role = 'owner',
            status = 'active',
            updated_at = NOW();
    END IF;

    UPDATE restaurant_applications SET
        status = 'approved',
        reviewed_by = auth.uid(),
        reviewed_at = NOW(),
        rejection_reason = NULL,
        approved_restaurant_id = v_restaurant_id
    WHERE id = p_application_id;

    RETURN jsonb_build_object(
        'application_id', p_application_id,
        'status', 'approved',
        'restaurant_id', v_restaurant_id,
        'branch_id', v_branch_id
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- Driver applications
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION list_driver_applications(
    p_status TEXT DEFAULT 'pending',
    p_limit INT DEFAULT 50
)
RETURNS SETOF driver_applications AS $$
BEGIN
    IF NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    RETURN QUERY
    SELECT *
    FROM driver_applications
    WHERE p_status IS NULL OR status = p_status
    ORDER BY created_at DESC
    LIMIT GREATEST(p_limit, 1);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION review_driver_application(
    p_application_id UUID,
    p_action TEXT,
    p_rejection_reason TEXT DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_app driver_applications%ROWTYPE;
    v_rider_id UUID;
BEGIN
    IF NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    IF p_action NOT IN ('approve', 'reject') THEN
        RAISE EXCEPTION 'Invalid action';
    END IF;

    SELECT * INTO v_app FROM driver_applications
    WHERE id = p_application_id FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Application not found';
    END IF;

    IF v_app.status <> 'pending' THEN
        RAISE EXCEPTION 'Application already reviewed';
    END IF;

    IF p_action = 'reject' THEN
        UPDATE driver_applications SET
            status = 'rejected',
            reviewed_by = auth.uid(),
            reviewed_at = NOW(),
            rejection_reason = p_rejection_reason
        WHERE id = p_application_id;

        RETURN jsonb_build_object(
            'application_id', p_application_id,
            'status', 'rejected'
        );
    END IF;

    v_rider_id := v_app.rider_id;

    IF v_rider_id IS NULL THEN
        v_rider_id := uuid_generate_v4();
        INSERT INTO riders (id, name, phone, status, auth_user_id, is_online)
        VALUES (
            v_rider_id,
            v_app.full_name,
            v_app.phone,
            'UNASSIGNED',
            v_app.applicant_user_id,
            FALSE
        );
    ELSE
        UPDATE riders SET
            name = COALESCE(NULLIF(v_app.full_name, ''), name),
            phone = COALESCE(v_app.phone, phone),
            auth_user_id = COALESCE(v_app.applicant_user_id, auth_user_id),
            status = CASE WHEN status = 'DISABLED' THEN 'UNASSIGNED' ELSE status END,
            updated_at = NOW()
        WHERE id = v_rider_id;
    END IF;

    PERFORM ensure_driver_wallet(v_rider_id);

    UPDATE driver_applications SET
        status = 'approved',
        rider_id = v_rider_id,
        reviewed_by = auth.uid(),
        reviewed_at = NOW(),
        rejection_reason = NULL
    WHERE id = p_application_id;

    RETURN jsonb_build_object(
        'application_id', p_application_id,
        'status', 'approved',
        'rider_id', v_rider_id
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION list_driver_applications(TEXT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION review_driver_application(UUID, TEXT, TEXT) TO authenticated;

-- ---------------------------------------------------------------------------
-- Restaurant ↔ driver order chat
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_restaurant_driver_chat(
    p_order_id UUID,
    p_participant_type TEXT,
    p_participant_id UUID,
    p_limit INT DEFAULT 50
)
RETURNS JSONB AS $$
DECLARE
    v_order orders%ROWTYPE;
    v_thread_id UUID;
    v_messages JSONB;
BEGIN
    SELECT * INTO v_order FROM orders WHERE id = p_order_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order not found';
    END IF;

    IF v_order.rider_id IS NULL THEN
        RAISE EXCEPTION 'No driver assigned to this order';
    END IF;

    IF p_participant_type = 'restaurant' THEN
        IF v_order.restaurant_id <> get_user_restaurant_id() THEN
            RAISE EXCEPTION 'Not authorized';
        END IF;
        IF p_participant_id IS DISTINCT FROM auth.uid() THEN
            RAISE EXCEPTION 'Not authorized';
        END IF;
    ELSIF p_participant_type = 'driver' THEN
        IF v_order.rider_id IS DISTINCT FROM p_participant_id THEN
            RAISE EXCEPTION 'Not authorized';
        END IF;
    ELSE
        RAISE EXCEPTION 'Invalid participant type';
    END IF;

    SELECT id INTO v_thread_id
    FROM chat_threads
    WHERE order_id = p_order_id AND thread_type = 'restaurant_driver';

    IF v_thread_id IS NULL THEN
        INSERT INTO chat_threads (order_id, thread_type)
        VALUES (p_order_id, 'restaurant_driver')
        RETURNING id INTO v_thread_id;
    END IF;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', m.id,
                'sender_type', m.sender_type,
                'body', m.body,
                'created_at', m.created_at,
                'is_read', m.is_read
            )
            ORDER BY m.created_at ASC
        ),
        '[]'::jsonb
    )
    INTO v_messages
    FROM (
        SELECT id, sender_type, body, created_at, is_read
        FROM chat_messages
        WHERE thread_id = v_thread_id
        ORDER BY created_at DESC
        LIMIT GREATEST(p_limit, 1)
    ) m;

    RETURN jsonb_build_object(
        'thread_id', v_thread_id,
        'messages', v_messages
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION send_restaurant_driver_chat(
    p_order_id UUID,
    p_participant_type TEXT,
    p_participant_id UUID,
    p_body TEXT
)
RETURNS UUID AS $$
DECLARE
    v_order orders%ROWTYPE;
    v_thread_id UUID;
    v_message_id UUID;
    v_trimmed TEXT;
BEGIN
    v_trimmed := trim(p_body);
    IF char_length(v_trimmed) = 0 THEN
        RAISE EXCEPTION 'Message cannot be empty';
    END IF;

    SELECT * INTO v_order FROM orders WHERE id = p_order_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order not found';
    END IF;

    IF v_order.status IN ('cancelled', 'rejected', 'refunded') THEN
        RAISE EXCEPTION 'Chat is closed for this order';
    END IF;

    IF v_order.rider_id IS NULL THEN
        RAISE EXCEPTION 'No driver assigned to this order';
    END IF;

    IF p_participant_type = 'restaurant' THEN
        IF v_order.restaurant_id <> get_user_restaurant_id() THEN
            RAISE EXCEPTION 'Not authorized';
        END IF;
        IF p_participant_id IS DISTINCT FROM auth.uid() THEN
            RAISE EXCEPTION 'Not authorized';
        END IF;
    ELSIF p_participant_type = 'driver' THEN
        IF v_order.rider_id IS DISTINCT FROM p_participant_id THEN
            RAISE EXCEPTION 'Not authorized';
        END IF;
    ELSE
        RAISE EXCEPTION 'Invalid participant type';
    END IF;

    SELECT id INTO v_thread_id
    FROM chat_threads
    WHERE order_id = p_order_id AND thread_type = 'restaurant_driver';

    IF v_thread_id IS NULL THEN
        INSERT INTO chat_threads (order_id, thread_type)
        VALUES (p_order_id, 'restaurant_driver')
        RETURNING id INTO v_thread_id;
    END IF;

    INSERT INTO chat_messages (
        thread_id, sender_type, sender_id, body
    ) VALUES (
        v_thread_id,
        CASE WHEN p_participant_type = 'driver' THEN 'driver' ELSE 'restaurant_staff' END,
        p_participant_id,
        v_trimmed
    ) RETURNING id INTO v_message_id;

    UPDATE chat_threads SET updated_at = NOW() WHERE id = v_thread_id;

    IF p_participant_type = 'restaurant' AND v_order.rider_id IS NOT NULL THEN
        PERFORM enqueue_notification(
            'driver', v_order.rider_id,
            'Message from restaurant',
            left(v_trimmed, 120),
            'chat_message', 'order', p_order_id
        );
    ELSIF p_participant_type = 'driver' THEN
        PERFORM notify_restaurant_staff(
            v_order.restaurant_id,
            'Message from driver',
            left(v_trimmed, 120),
            'chat_message',
            'order',
            p_order_id
        );
    END IF;

    RETURN v_message_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION get_restaurant_driver_chat(UUID, TEXT, UUID, INT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION send_restaurant_driver_chat(UUID, TEXT, UUID, TEXT) TO anon, authenticated;
