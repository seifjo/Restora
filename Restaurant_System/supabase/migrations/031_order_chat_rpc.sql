-- ============================================================================
-- Phase 10 — Order chat (customer ↔ driver)
-- Migration: 031_order_chat_rpc.sql
-- ============================================================================

-- Realtime for live chat (safe if already added).
DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE chat_messages;
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

CREATE OR REPLACE FUNCTION get_order_chat(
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

    IF p_participant_type = 'customer' THEN
        IF v_order.customer_id IS DISTINCT FROM p_participant_id THEN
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
    WHERE order_id = p_order_id AND thread_type = 'customer_driver';

    IF v_thread_id IS NULL THEN
        INSERT INTO chat_threads (order_id, thread_type)
        VALUES (p_order_id, 'customer_driver')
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

CREATE OR REPLACE FUNCTION send_order_chat(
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

    IF p_participant_type = 'customer' THEN
        IF v_order.customer_id IS DISTINCT FROM p_participant_id THEN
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
    WHERE order_id = p_order_id AND thread_type = 'customer_driver';

    IF v_thread_id IS NULL THEN
        INSERT INTO chat_threads (order_id, thread_type)
        VALUES (p_order_id, 'customer_driver')
        RETURNING id INTO v_thread_id;
    END IF;

    INSERT INTO chat_messages (
        thread_id, sender_type, sender_id, body
    ) VALUES (
        v_thread_id,
        CASE WHEN p_participant_type = 'driver' THEN 'driver' ELSE 'customer' END,
        p_participant_id,
        v_trimmed
    ) RETURNING id INTO v_message_id;

    UPDATE chat_threads SET updated_at = NOW() WHERE id = v_thread_id;

    IF p_participant_type = 'customer' AND v_order.rider_id IS NOT NULL THEN
        PERFORM enqueue_notification(
            'driver', v_order.rider_id,
            'New customer message',
            left(v_trimmed, 120),
            'chat_message', 'order', p_order_id
        );
    ELSIF p_participant_type = 'driver' AND v_order.customer_id IS NOT NULL THEN
        PERFORM enqueue_notification(
            'customer', v_order.customer_id,
            'Message from your driver',
            left(v_trimmed, 120),
            'chat_message', 'order', p_order_id
        );
    END IF;

    RETURN v_message_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION get_order_chat(UUID, TEXT, UUID, INT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION send_order_chat(UUID, TEXT, UUID, TEXT) TO anon, authenticated;
