-- ============================================================================
-- 049_support_auto_assign.sql
--
-- Route new and waiting chats to the online agent with the fewest active
-- chats (fewest-chats-first). If nobody is online, the conversation stays
-- unassigned and the customer keeps seeing the waiting state.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Pick the best online agent for a queue.
-- Only agents marked online (not busy/away) who belong to the queue and still
-- have spare capacity are considered. Tie-break: fewer open chats, then the
-- agent who has waited longest since their last assignment.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION pick_support_agent_for_queue(p_queue_id UUID)
RETURNS UUID AS $$
    SELECT a.id
      FROM support_agents a
      LEFT JOIN support_agent_queues aq
        ON aq.agent_id = a.id AND aq.queue_id = p_queue_id
     WHERE a.status = 'active'
       AND a.presence = 'online'
       AND (
            p_queue_id IS NULL
            OR aq.agent_id IS NOT NULL
            OR NOT EXISTS (
                SELECT 1 FROM support_agent_queues z WHERE z.queue_id = p_queue_id
            )
       )
       AND (
            SELECT COUNT(*)
              FROM support_conversations sc
             WHERE sc.assigned_agent_id = a.id
               AND sc.status IN ('new', 'waiting', 'active', 'pending')
       ) < a.max_concurrent_chats
     ORDER BY
        (
            SELECT COUNT(*)
              FROM support_conversations sc
             WHERE sc.assigned_agent_id = a.id
               AND sc.status IN ('new', 'waiting', 'active', 'pending')
        ),
        (
            SELECT MAX(sa.created_at)
              FROM support_assignments sa
             WHERE sa.agent_id = a.id
        ) NULLS FIRST,
        a.display_name
     LIMIT 1;
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- ---------------------------------------------------------------------------
-- Assign a waiting conversation to the best online agent, if any.
-- Returns the agent id when assigned, otherwise NULL.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION auto_assign_support_conversation(p_conversation_id UUID)
RETURNS UUID AS $$
DECLARE
    v_conv support_conversations%ROWTYPE;
    v_agent_id UUID;
    v_agent_name TEXT;
BEGIN
    SELECT * INTO v_conv
      FROM support_conversations
     WHERE id = p_conversation_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF v_conv.assigned_agent_id IS NOT NULL
       OR v_conv.status IN ('resolved', 'closed') THEN
        RETURN v_conv.assigned_agent_id;
    END IF;

    v_agent_id := pick_support_agent_for_queue(v_conv.queue_id);
    IF v_agent_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT display_name INTO v_agent_name
      FROM support_agents WHERE id = v_agent_id;

    UPDATE support_conversations SET
        assigned_agent_id = v_agent_id,
        status = 'active',
        assigned_at = COALESCE(assigned_at, NOW()),
        updated_at = NOW()
     WHERE id = p_conversation_id;

    INSERT INTO support_assignments (
        conversation_id, agent_id, assigned_by_agent_id, assign_mode
    ) VALUES (p_conversation_id, v_agent_id, NULL, 'auto');

    PERFORM enqueue_notification(
        'admin', v_agent_id,
        'New support chat',
        COALESCE(
            NULLIF(trim(COALESCE(v_conv.subject, '')), ''),
            'A customer is waiting for help'
        ),
        'support_assigned', 'support_conversation', p_conversation_id
    );

    PERFORM log_support_action(
        'system', NULL, NULL,
        'conversation_auto_assigned', 'conversation', p_conversation_id,
        jsonb_build_object('agent_id', v_agent_id, 'agent_name', v_agent_name)
    );

    INSERT INTO support_messages (
        conversation_id, sender_kind, message_type, body
    ) VALUES (
        p_conversation_id,
        'system',
        'system_event',
        COALESCE(v_agent_name, 'An agent') || ' is now helping you.'
    );

    RETURN v_agent_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- Try to assign every unassigned waiting conversation (oldest first).
-- Called when an agent comes online.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION drain_unassigned_support_conversations()
RETURNS INTEGER AS $$
DECLARE
    v_conv_id UUID;
    v_assigned INT := 0;
BEGIN
    FOR v_conv_id IN
        SELECT id
          FROM support_conversations
         WHERE assigned_agent_id IS NULL
           AND status IN ('new', 'waiting')
         ORDER BY
            CASE priority
                WHEN 'urgent' THEN 0
                WHEN 'high' THEN 1
                WHEN 'medium' THEN 2
                ELSE 3
            END,
            created_at
    LOOP
        IF auto_assign_support_conversation(v_conv_id) IS NOT NULL THEN
            v_assigned := v_assigned + 1;
        END IF;
    END LOOP;

    RETURN v_assigned;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- Tell the customer once that nobody is online yet.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION notify_support_waiting(p_conversation_id UUID)
RETURNS VOID AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM support_messages
         WHERE conversation_id = p_conversation_id
           AND sender_kind = 'system'
           AND body LIKE 'All our agents are busy%'
    ) THEN
        RETURN;
    END IF;

    INSERT INTO support_messages (
        conversation_id, sender_kind, message_type, body
    ) VALUES (
        p_conversation_id,
        'system',
        'system_event',
        'All our agents are busy right now. You are in the queue — we will '
        || 'connect you as soon as someone is available.'
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- open_support_conversation — auto-route after create / first message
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
    v_agent_id UUID;
BEGIN
    IF p_requester_type NOT IN ('customer', 'rider', 'merchant') THEN
        RAISE EXCEPTION 'Invalid requester type';
    END IF;

    PERFORM assert_support_caller(p_requester_type, p_requester_id);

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

    v_agent_id := auto_assign_support_conversation(v_conv_id);
    IF v_agent_id IS NULL THEN
        PERFORM notify_support_waiting(v_conv_id);
    END IF;

    SELECT reference INTO v_reference
    FROM support_conversations WHERE id = v_conv_id;

    RETURN jsonb_build_object(
        'conversation_id', v_conv_id,
        'reference', v_reference,
        'assigned_agent_id', v_agent_id,
        'waiting', v_agent_id IS NULL
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- send_support_message — retry routing when still unassigned
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION send_support_message(
    p_conversation_id UUID,
    p_requester_type TEXT,
    p_requester_id UUID,
    p_body TEXT,
    p_client_nonce TEXT DEFAULT NULL,
    p_message_type TEXT DEFAULT 'text',
    p_attachment_url TEXT DEFAULT NULL,
    p_latitude DECIMAL DEFAULT NULL,
    p_longitude DECIMAL DEFAULT NULL
)
RETURNS UUID AS $$
DECLARE
    v_conv support_conversations%ROWTYPE;
    v_message_id UUID;
    v_trimmed TEXT;
    v_agent_id UUID;
BEGIN
    v_conv := assert_support_requester(
        p_conversation_id, p_requester_type, p_requester_id
    );

    IF v_conv.status = 'closed' THEN
        RAISE EXCEPTION 'This conversation is closed';
    END IF;

    v_trimmed := trim(COALESCE(p_body, ''));
    IF char_length(v_trimmed) = 0 AND p_attachment_url IS NULL
       AND p_latitude IS NULL THEN
        RAISE EXCEPTION 'Message cannot be empty';
    END IF;

    IF p_client_nonce IS NOT NULL THEN
        SELECT id INTO v_message_id FROM support_messages
        WHERE conversation_id = p_conversation_id
          AND client_nonce = p_client_nonce;
        IF v_message_id IS NOT NULL THEN
            RETURN v_message_id;
        END IF;
    END IF;

    INSERT INTO support_messages (
        conversation_id, sender_kind, sender_user_id, message_type, body,
        attachment_url, location_latitude, location_longitude, client_nonce
    ) VALUES (
        p_conversation_id, 'requester', v_conv.requester_user_id,
        COALESCE(p_message_type, 'text'), NULLIF(v_trimmed, ''),
        p_attachment_url, p_latitude, p_longitude, p_client_nonce
    ) RETURNING id INTO v_message_id;

    UPDATE support_conversations SET
        last_message_at = NOW(),
        last_requester_message_at = NOW(),
        unread_for_agent = unread_for_agent + 1,
        status = CASE
            WHEN status IN ('resolved', 'new') THEN 'waiting'
            ELSE status
        END
    WHERE id = p_conversation_id;

    IF v_conv.assigned_agent_id IS NULL THEN
        v_agent_id := auto_assign_support_conversation(p_conversation_id);
        IF v_agent_id IS NULL THEN
            PERFORM notify_support_waiting(p_conversation_id);
        END IF;
    ELSE
        PERFORM enqueue_notification(
            'admin', v_conv.assigned_agent_id,
            'New support message',
            left(COALESCE(v_trimmed, 'Attachment'), 120),
            'support_message', 'support_conversation', p_conversation_id
        );
    END IF;

    RETURN v_message_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- When an agent goes online, pull waiting chats from the queue.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_support_agent_presence(p_presence TEXT)
RETURNS VOID AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;
    IF p_presence NOT IN ('online', 'away', 'busy', 'offline') THEN
        RAISE EXCEPTION 'Invalid presence';
    END IF;

    UPDATE support_agents
    SET presence = p_presence, last_seen_at = NOW()
    WHERE id = v_agent_id;

    IF p_presence = 'online' THEN
        PERFORM drain_unassigned_support_conversations();
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION pick_support_agent_for_queue(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION auto_assign_support_conversation(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION drain_unassigned_support_conversations() TO authenticated;
GRANT EXECUTE ON FUNCTION notify_support_waiting(UUID) TO authenticated;
