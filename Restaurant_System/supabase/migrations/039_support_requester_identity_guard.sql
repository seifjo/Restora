-- ===========================================================================
-- 039 — Bind requester-facing support RPCs to the calling identity
--
-- The requester RPCs in 036 are SECURITY DEFINER and granted to `anon`, so
-- they bypass RLS. They only verified that the (requester_type, requester_id)
-- pair matched the conversation — never that the *caller* is that requester.
-- A client holding the publishable key could therefore read or post into
-- another customer's or merchant's support thread.
--
-- This migration adds assert_support_caller() and wires it into every
-- requester entry point.
--
-- Note on riders: the rider app authenticates with a Rider ID rather than a
-- Supabase Auth session, so auth.uid() is null for riders and the database
-- cannot cryptographically bind a rider caller. That matches the pre-existing
-- order_chat model. Rider calls are therefore validated only against an
-- active rider row. Closing that gap requires giving riders real auth
-- sessions, which is a separate change to the rider app.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Verify the caller is allowed to act as (requester_type, requester_id).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION assert_support_caller(
    p_requester_type TEXT,
    p_requester_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
BEGIN
    IF p_requester_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    -- Platform admins and support agents legitimately act on any requester.
    IF is_platform_admin() OR is_support_agent() THEN
        RETURN;
    END IF;

    IF p_requester_type = 'customer' THEN
        IF get_customer_id() IS DISTINCT FROM p_requester_id THEN
            RAISE EXCEPTION 'Not authorized';
        END IF;

    ELSIF p_requester_type = 'merchant' THEN
        IF get_user_restaurant_id() IS DISTINCT FROM p_requester_id THEN
            RAISE EXCEPTION 'Not authorized';
        END IF;

    ELSIF p_requester_type = 'rider' THEN
        -- If the rider does have an auth session, hold them to it.
        IF auth.uid() IS NOT NULL THEN
            IF NOT EXISTS (
                SELECT 1 FROM riders
                WHERE id = p_requester_id
                  AND auth_user_id = auth.uid()
            ) THEN
                RAISE EXCEPTION 'Not authorized';
            END IF;
        ELSE
            IF NOT EXISTS (
                SELECT 1 FROM riders
                WHERE id = p_requester_id
                  AND COALESCE(status, '') <> 'DISABLED'
            ) THEN
                RAISE EXCEPTION 'Not authorized';
            END IF;
        END IF;

    ELSE
        RAISE EXCEPTION 'Invalid requester type';
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- Ownership check now also binds the caller.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION assert_support_requester(
    p_conversation_id UUID,
    p_requester_type TEXT,
    p_requester_id UUID
)
RETURNS support_conversations
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_conv support_conversations%ROWTYPE;
BEGIN
    PERFORM assert_support_caller(p_requester_type, p_requester_id);

    SELECT * INTO v_conv FROM support_conversations WHERE id = p_conversation_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Conversation not found';
    END IF;

    IF v_conv.requester_type IS DISTINCT FROM p_requester_type
       OR v_conv.requester_id IS DISTINCT FROM p_requester_id THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    RETURN v_conv;
END;
$$;

-- ---------------------------------------------------------------------------
-- Opening a conversation must be done as yourself.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION open_support_conversation(
    p_requester_type TEXT,
    p_requester_id UUID,
    p_subject TEXT DEFAULT NULL,
    p_order_id UUID DEFAULT NULL,
    p_queue_key TEXT DEFAULT NULL,
    p_category_key TEXT DEFAULT NULL,
    p_first_message TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_conv_id UUID;
    v_queue_id UUID;
    v_priority TEXT := 'medium';
    v_order orders%ROWTYPE;
    v_customer_id UUID;
    v_rider_id UUID;
    v_restaurant_id UUID;
    v_requester_user_id UUID;
    v_reference TEXT;
    v_trimmed TEXT;
BEGIN
    IF p_requester_type NOT IN ('customer', 'rider', 'merchant') THEN
        RAISE EXCEPTION 'Invalid requester type';
    END IF;

    PERFORM assert_support_caller(p_requester_type, p_requester_id);

    -- Confirm the requester exists, and capture context ids.
    IF p_requester_type = 'customer' THEN
        SELECT id INTO v_customer_id FROM customers WHERE id = p_requester_id;
        IF v_customer_id IS NULL THEN
            RAISE EXCEPTION 'Customer not found';
        END IF;
        v_requester_user_id := v_customer_id;
    ELSIF p_requester_type = 'rider' THEN
        SELECT id, auth_user_id INTO v_rider_id, v_requester_user_id
        FROM riders WHERE id = p_requester_id;
        IF v_rider_id IS NULL THEN
            RAISE EXCEPTION 'Rider not found';
        END IF;
    ELSE
        SELECT id INTO v_restaurant_id FROM restaurants WHERE id = p_requester_id;
        IF v_restaurant_id IS NULL THEN
            RAISE EXCEPTION 'Restaurant not found';
        END IF;
    END IF;

    -- Attach order context and derive the other participants from it.
    IF p_order_id IS NOT NULL THEN
        SELECT * INTO v_order FROM orders WHERE id = p_order_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Order not found';
        END IF;

        IF p_requester_type = 'customer'
           AND v_order.customer_id IS DISTINCT FROM p_requester_id THEN
            RAISE EXCEPTION 'Not authorized';
        ELSIF p_requester_type = 'rider'
           AND v_order.rider_id IS DISTINCT FROM p_requester_id THEN
            RAISE EXCEPTION 'Not authorized';
        ELSIF p_requester_type = 'merchant'
           AND v_order.restaurant_id IS DISTINCT FROM p_requester_id THEN
            RAISE EXCEPTION 'Not authorized';
        END IF;

        v_customer_id := COALESCE(v_customer_id, v_order.customer_id);
        v_rider_id := COALESCE(v_rider_id, v_order.rider_id);
        v_restaurant_id := COALESCE(v_restaurant_id, v_order.restaurant_id);
    END IF;

    IF p_category_key IS NOT NULL THEN
        SELECT default_priority INTO v_priority
        FROM support_ticket_categories
        WHERE key = p_category_key AND is_active = TRUE;
        v_priority := COALESCE(v_priority, 'medium');
    END IF;

    -- Reuse an already-open conversation for the same requester + order so a
    -- customer tapping Help twice does not create duplicate work.
    SELECT id INTO v_conv_id
    FROM support_conversations
    WHERE requester_type = p_requester_type
      AND requester_id = p_requester_id
      AND status NOT IN ('resolved', 'closed')
      AND p_order_id IS NOT DISTINCT FROM order_id
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_conv_id IS NULL THEN
        v_queue_id := resolve_support_queue(p_requester_type, p_queue_key);

        INSERT INTO support_conversations (
            requester_type, requester_id, requester_user_id, queue_id,
            status, priority, subject, order_id, restaurant_id,
            customer_id, rider_id, last_message_at, metadata
        ) VALUES (
            p_requester_type, p_requester_id, v_requester_user_id, v_queue_id,
            'new', v_priority, NULLIF(trim(COALESCE(p_subject, '')), ''),
            p_order_id, v_restaurant_id, v_customer_id, v_rider_id, NOW(),
            CASE WHEN p_category_key IS NULL THEN '{}'::jsonb
                 ELSE jsonb_build_object('category_key', p_category_key) END
        ) RETURNING id INTO v_conv_id;

        PERFORM apply_support_sla(v_conv_id);
        PERFORM log_support_action(
            p_requester_type, p_requester_id, NULL,
            'conversation_opened', 'conversation', v_conv_id,
            jsonb_build_object('order_id', p_order_id, 'queue_id', v_queue_id)
        );
    END IF;

    v_trimmed := trim(COALESCE(p_first_message, ''));
    IF char_length(v_trimmed) > 0 THEN
        INSERT INTO support_messages (
            conversation_id, sender_kind, sender_user_id, body
        ) VALUES (
            v_conv_id, 'requester', v_requester_user_id, v_trimmed
        );

        UPDATE support_conversations SET
            last_message_at = NOW(),
            last_requester_message_at = NOW(),
            unread_for_agent = unread_for_agent + 1,
            status = CASE WHEN status = 'new' THEN 'waiting' ELSE status END
        WHERE id = v_conv_id;
    END IF;

    SELECT reference INTO v_reference
    FROM support_conversations WHERE id = v_conv_id;

    RETURN jsonb_build_object(
        'conversation_id', v_conv_id,
        'reference', v_reference
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- Listing your own conversations must be done as yourself. Rewritten in
-- plpgsql so the caller check can run before the query.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION list_my_support_conversations(
    p_requester_type TEXT,
    p_requester_id UUID,
    p_limit INT DEFAULT 30
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_result JSONB;
BEGIN
    PERFORM assert_support_caller(p_requester_type, p_requester_id);

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', c.id,
                'reference', c.reference,
                'status', c.status,
                'priority', c.priority,
                'subject', c.subject,
                'order_id', c.order_id,
                'last_message_at', c.last_message_at,
                'created_at', c.created_at,
                'unread', c.unread_for_requester,
                'last_message', (
                    SELECT m.body FROM support_messages m
                    WHERE m.conversation_id = c.id
                    ORDER BY m.created_at DESC LIMIT 1
                )
            ) ORDER BY c.last_message_at DESC NULLS LAST
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM (
        SELECT * FROM support_conversations
        WHERE requester_type = p_requester_type
          AND requester_id = p_requester_id
        ORDER BY last_message_at DESC NULLS LAST
        LIMIT GREATEST(p_limit, 1)
    ) c;

    RETURN v_result;
END;
$$;

-- ---------------------------------------------------------------------------
-- Re-grant execute; CREATE OR REPLACE keeps grants, but the signatures above
-- are restated here so a fresh apply is self-contained.
-- ---------------------------------------------------------------------------
GRANT EXECUTE ON FUNCTION assert_support_caller(TEXT, UUID) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION open_support_conversation(TEXT, UUID, TEXT, UUID, TEXT, TEXT, TEXT)
    TO anon, authenticated;
GRANT EXECUTE ON FUNCTION list_my_support_conversations(TEXT, UUID, INT)
    TO anon, authenticated;
