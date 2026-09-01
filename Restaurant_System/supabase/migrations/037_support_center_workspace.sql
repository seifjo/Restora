-- ============================================================================
-- Phase 13 — Support Center agent workspace
-- Migration: 037_support_center_workspace.sql
--
-- The three-panel workspace: claim/assign with locking, the full context
-- payload (requester + order + rider + merchant), agent replies that capture
-- first-response SLA, internal notes, tickets, transfer and escalation.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- AGENT: claim an unassigned conversation (capacity + locking enforced)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION claim_support_conversation(p_conversation_id UUID)
RETURNS JSONB AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_conv support_conversations%ROWTYPE;
    v_active INT;
    v_capacity INT;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;

    -- Row lock prevents two agents claiming the same conversation.
    SELECT * INTO v_conv FROM support_conversations
    WHERE id = p_conversation_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Conversation not found';
    END IF;

    IF v_conv.assigned_agent_id IS NOT NULL
       AND v_conv.assigned_agent_id <> v_agent_id THEN
        RAISE EXCEPTION 'This conversation is already handled by another agent';
    END IF;

    IF v_conv.status IN ('resolved', 'closed') THEN
        RAISE EXCEPTION 'This conversation is already closed';
    END IF;

    SELECT max_concurrent_chats INTO v_capacity
    FROM support_agents WHERE id = v_agent_id;

    SELECT COUNT(*) INTO v_active
    FROM support_conversations
    WHERE assigned_agent_id = v_agent_id
      AND status IN ('active', 'pending')
      AND id <> p_conversation_id;

    IF v_active >= v_capacity THEN
        RAISE EXCEPTION 'You have reached your limit of % active chats', v_capacity;
    END IF;

    UPDATE support_conversations SET
        assigned_agent_id = v_agent_id,
        status = 'active',
        assigned_at = COALESCE(assigned_at, NOW())
    WHERE id = p_conversation_id;

    INSERT INTO support_assignments (
        conversation_id, agent_id, assigned_by_agent_id, assign_mode
    ) VALUES (p_conversation_id, v_agent_id, v_agent_id, 'self');

    PERFORM log_support_action(
        'agent', v_agent_id,
        (SELECT display_name FROM support_agents WHERE id = v_agent_id),
        'conversation_claimed', 'conversation', p_conversation_id, '{}'::jsonb
    );

    RETURN jsonb_build_object('conversation_id', p_conversation_id,
                              'assigned_agent_id', v_agent_id);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- SUPERVISOR: assign a conversation to a specific agent
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION assign_support_conversation(
    p_conversation_id UUID,
    p_agent_id UUID
)
RETURNS VOID AS $$
DECLARE
    v_actor UUID := get_support_agent_id();
    v_previous UUID;
BEGIN
    IF NOT is_support_supervisor() AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Only supervisors can assign conversations';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM support_agents WHERE id = p_agent_id AND status = 'active'
    ) THEN
        RAISE EXCEPTION 'Agent not found or inactive';
    END IF;

    SELECT assigned_agent_id INTO v_previous
    FROM support_conversations WHERE id = p_conversation_id FOR UPDATE;

    UPDATE support_conversations SET
        assigned_agent_id = p_agent_id,
        status = CASE WHEN status IN ('new', 'waiting') THEN 'active' ELSE status END,
        assigned_at = COALESCE(assigned_at, NOW())
    WHERE id = p_conversation_id;

    INSERT INTO support_assignments (
        conversation_id, agent_id, assigned_by_agent_id, assign_mode
    ) VALUES (p_conversation_id, p_agent_id, v_actor, 'manual');

    PERFORM enqueue_notification(
        'admin', p_agent_id,
        'Conversation assigned to you',
        'A supervisor assigned you a support conversation.',
        'support_assigned', 'support_conversation', p_conversation_id
    );

    PERFORM log_support_action(
        'agent', v_actor,
        (SELECT display_name FROM support_agents WHERE id = v_actor),
        'conversation_assigned', 'conversation', p_conversation_id,
        jsonb_build_object('from_agent', v_previous, 'to_agent', p_agent_id)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: full workspace payload — requester + order + rider + merchant
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_support_workspace(p_conversation_id UUID)
RETURNS JSONB AS $$
DECLARE
    v_conv support_conversations%ROWTYPE;
    v_requester JSONB := '{}'::jsonb;
    v_order JSONB := 'null'::jsonb;
    v_rider JSONB := 'null'::jsonb;
    v_merchant JSONB := 'null'::jsonb;
    v_history JSONB;
    v_notes JSONB;
    v_messages JSONB;
    v_tickets JSONB;
BEGIN
    IF NOT can_access_support_conversation(p_conversation_id)
       AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT * INTO v_conv FROM support_conversations WHERE id = p_conversation_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Conversation not found';
    END IF;

    -- ---------- requester profile + lifetime statistics ----------
    IF v_conv.requester_type = 'customer' THEN
        SELECT jsonb_build_object(
            'type', 'customer',
            'id', c.id,
            'name', c.display_name,
            'email', c.email,
            'phone', c.phone,
            'avatar_url', c.avatar_url,
            'status', c.status,
            'created_at', c.created_at,
            'stats', jsonb_build_object(
                'total_orders', (
                    SELECT COUNT(*) FROM orders WHERE customer_id = c.id
                ),
                'completed_orders', (
                    SELECT COUNT(*) FROM orders
                    WHERE customer_id = c.id
                      AND status IN ('delivered', 'completed')
                ),
                'cancelled_orders', (
                    SELECT COUNT(*) FROM orders
                    WHERE customer_id = c.id
                      AND status IN ('cancelled', 'rejected', 'refunded')
                ),
                'total_spent', (
                    SELECT COALESCE(SUM(total), 0) FROM orders
                    WHERE customer_id = c.id
                      AND status IN ('delivered', 'completed')
                )
            )
        ) INTO v_requester
        FROM customers c WHERE c.id = v_conv.requester_id;

    ELSIF v_conv.requester_type = 'rider' THEN
        SELECT jsonb_build_object(
            'type', 'rider',
            'id', r.id,
            'name', r.name,
            'phone', r.phone,
            'status', r.status,
            'is_online', r.is_online,
            'created_at', r.created_at,
            'stats', jsonb_build_object(
                'completed_deliveries', (
                    SELECT COUNT(*) FROM orders
                    WHERE rider_id = r.id
                      AND status IN ('delivered', 'completed')
                ),
                'cancelled_deliveries', (
                    SELECT COUNT(*) FROM orders
                    WHERE rider_id = r.id AND status = 'cancelled'
                ),
                'wallet_balance', (
                    SELECT COALESCE(w.balance, 0) FROM wallets w
                    WHERE w.owner_type = 'driver' AND w.owner_id = r.id
                )
            )
        ) INTO v_requester
        FROM riders r WHERE r.id = v_conv.requester_id;

    ELSE
        SELECT jsonb_build_object(
            'type', 'merchant',
            'id', re.id,
            'name', re.name,
            'email', re.email,
            'phone', re.phone,
            'address', re.address,
            'status', re.status,
            'created_at', re.created_at,
            'stats', jsonb_build_object(
                'total_orders', (
                    SELECT COUNT(*) FROM orders WHERE restaurant_id = re.id
                ),
                'active_orders', (
                    SELECT COUNT(*) FROM orders
                    WHERE restaurant_id = re.id
                      AND status IN ('pending', 'confirmed', 'preparing',
                                     'ready', 'out_for_delivery', 'on_the_way')
                ),
                'revenue', (
                    SELECT COALESCE(SUM(total), 0) FROM orders
                    WHERE restaurant_id = re.id
                      AND status IN ('delivered', 'completed')
                )
            )
        ) INTO v_requester
        FROM restaurants re WHERE re.id = v_conv.requester_id;
    END IF;

    -- ---------- order context ----------
    IF v_conv.order_id IS NOT NULL THEN
        SELECT jsonb_build_object(
            'id', o.id,
            'order_number', o.order_number,
            'status', o.status,
            'order_type', o.order_type,
            'created_at', o.created_at,
            'subtotal', o.subtotal,
            'discount_amount', o.discount_amount,
            'delivery_fee', o.delivery_fee,
            'tax_amount', o.tax_amount,
            'total', o.total,
            'delivery_address', o.delivery_address,
            'estimated_delivery_at', o.estimated_delivery_at,
            'restaurant', jsonb_build_object('id', re.id, 'name', re.name,
                                             'phone', re.phone),
            'customer', jsonb_build_object('id', cu.id, 'name', cu.display_name,
                                           'phone', cu.phone),
            'rider', CASE WHEN ri.id IS NULL THEN 'null'::jsonb ELSE
                jsonb_build_object('id', ri.id, 'name', ri.name,
                                   'phone', ri.phone) END,
            'items', (
                SELECT COALESCE(jsonb_agg(jsonb_build_object(
                    'name', oi.product_name,
                    'quantity', oi.quantity,
                    'unit_price', oi.unit_price,
                    'total_price', oi.total_price
                ) ORDER BY oi.created_at), '[]'::jsonb)
                FROM order_items oi
                WHERE oi.order_id = o.id AND oi.status = 'active'
            ),
            'timeline', (
                SELECT COALESCE(jsonb_agg(jsonb_build_object(
                    'status', e.status,
                    'created_at', e.created_at
                ) ORDER BY e.created_at), '[]'::jsonb)
                FROM order_status_events e
                WHERE e.order_id = o.id
            ),
            'payment', (
                SELECT COALESCE(jsonb_agg(jsonb_build_object(
                    'method', p.method,
                    'amount', p.amount,
                    'status', p.status
                )), '[]'::jsonb)
                FROM payments p WHERE p.order_id = o.id
            )
        ) INTO v_order
        FROM orders o
        LEFT JOIN restaurants re ON re.id = o.restaurant_id
        LEFT JOIN customers cu ON cu.id = o.customer_id
        LEFT JOIN riders ri ON ri.id = o.rider_id
        WHERE o.id = v_conv.order_id;
    END IF;

    -- ---------- externally visible messages ----------
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', m.id,
        'sender_kind', m.sender_kind,
        'sender_name', m.sender_name,
        'sender_agent_id', m.sender_agent_id,
        'message_type', m.message_type,
        'body', m.body,
        'attachment_url', m.attachment_url,
        'created_at', m.created_at,
        'read_at', m.read_at
    ) ORDER BY m.created_at ASC), '[]'::jsonb)
    INTO v_messages
    FROM support_messages m WHERE m.conversation_id = p_conversation_id;

    -- ---------- internal notes (agents only) ----------
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', n.id,
        'body', n.body,
        'created_at', n.created_at,
        'agent_name', ag.display_name
    ) ORDER BY n.created_at ASC), '[]'::jsonb)
    INTO v_notes
    FROM support_internal_notes n
    LEFT JOIN support_agents ag ON ag.id = n.agent_id
    WHERE n.conversation_id = p_conversation_id;

    -- ---------- prior support history for this requester ----------
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', t.id,
        'reference', t.reference,
        'subject', t.subject,
        'status', t.status,
        'priority', t.priority,
        'created_at', t.created_at
    ) ORDER BY t.created_at DESC), '[]'::jsonb)
    INTO v_history
    FROM support_tickets t
    WHERE t.requester_type = v_conv.requester_type
      AND t.requester_id = v_conv.requester_id;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', t.id,
        'reference', t.reference,
        'subject', t.subject,
        'status', t.status,
        'priority', t.priority,
        'category', cat.name,
        'created_at', t.created_at
    ) ORDER BY t.created_at DESC), '[]'::jsonb)
    INTO v_tickets
    FROM support_tickets t
    LEFT JOIN support_ticket_categories cat ON cat.id = t.category_id
    WHERE t.conversation_id = p_conversation_id;

    RETURN jsonb_build_object(
        'conversation', jsonb_build_object(
            'id', v_conv.id,
            'reference', v_conv.reference,
            'requester_type', v_conv.requester_type,
            'requester_id', v_conv.requester_id,
            'status', v_conv.status,
            'priority', v_conv.priority,
            'subject', v_conv.subject,
            'queue_id', v_conv.queue_id,
            'assigned_agent_id', v_conv.assigned_agent_id,
            'order_id', v_conv.order_id,
            'created_at', v_conv.created_at,
            'first_response_at', v_conv.first_response_at,
            'sla_first_response_due_at', v_conv.sla_first_response_due_at,
            'sla_resolution_due_at', v_conv.sla_resolution_due_at,
            'sla_first_response_breached', v_conv.sla_first_response_breached,
            'resolved_at', v_conv.resolved_at
        ),
        'requester', COALESCE(v_requester, '{}'::jsonb),
        'order', v_order,
        'rider', v_rider,
        'merchant', v_merchant,
        'messages', v_messages,
        'internal_notes', v_notes,
        'support_history', v_history,
        'tickets', v_tickets
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- ---------------------------------------------------------------------------
-- AGENT: reply (captures first response time for SLA)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION agent_send_support_message(
    p_conversation_id UUID,
    p_body TEXT,
    p_client_nonce TEXT DEFAULT NULL,
    p_message_type TEXT DEFAULT 'text',
    p_attachment_url TEXT DEFAULT NULL
)
RETURNS UUID AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_conv support_conversations%ROWTYPE;
    v_message_id UUID;
    v_trimmed TEXT;
    v_agent_name TEXT;
    v_elapsed INT;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    v_trimmed := trim(COALESCE(p_body, ''));
    IF char_length(v_trimmed) = 0 AND p_attachment_url IS NULL THEN
        RAISE EXCEPTION 'Message cannot be empty';
    END IF;

    SELECT * INTO v_conv FROM support_conversations
    WHERE id = p_conversation_id FOR UPDATE;

    IF v_conv.status = 'closed' THEN
        RAISE EXCEPTION 'This conversation is closed';
    END IF;

    IF p_client_nonce IS NOT NULL THEN
        SELECT id INTO v_message_id FROM support_messages
        WHERE conversation_id = p_conversation_id
          AND client_nonce = p_client_nonce;
        IF v_message_id IS NOT NULL THEN
            RETURN v_message_id;
        END IF;
    END IF;

    SELECT display_name INTO v_agent_name
    FROM support_agents WHERE id = v_agent_id;

    INSERT INTO support_messages (
        conversation_id, sender_kind, sender_agent_id, sender_user_id,
        sender_name, message_type, body, attachment_url, client_nonce
    ) VALUES (
        p_conversation_id, 'agent', v_agent_id, v_agent_id, v_agent_name,
        COALESCE(p_message_type, 'text'), NULLIF(v_trimmed, ''),
        p_attachment_url, p_client_nonce
    ) RETURNING id INTO v_message_id;

    -- First agent reply closes the first-response SLA clock.
    IF v_conv.first_response_at IS NULL THEN
        v_elapsed := GREATEST(
            EXTRACT(EPOCH FROM (NOW() - v_conv.created_at))::INT, 0
        );
        UPDATE support_conversations SET
            first_response_at = NOW(),
            first_response_seconds = v_elapsed,
            sla_first_response_breached = (
                v_conv.sla_first_response_due_at IS NOT NULL
                AND NOW() > v_conv.sla_first_response_due_at
            )
        WHERE id = p_conversation_id;
    END IF;

    UPDATE support_conversations SET
        last_message_at = NOW(),
        unread_for_requester = unread_for_requester + 1,
        unread_for_agent = 0,
        assigned_agent_id = COALESCE(assigned_agent_id, v_agent_id),
        status = CASE WHEN status IN ('new', 'waiting') THEN 'active'
                      ELSE status END
    WHERE id = p_conversation_id;

    -- Notify the requester through the existing notification pipeline.
    IF v_conv.requester_type = 'customer' THEN
        PERFORM enqueue_notification(
            'customer', v_conv.requester_id,
            'Support replied',
            left(COALESCE(v_trimmed, 'Attachment'), 120),
            'support_message', 'support_conversation', p_conversation_id
        );
    ELSIF v_conv.requester_type = 'rider' THEN
        PERFORM enqueue_notification(
            'driver', v_conv.requester_id,
            'Support replied',
            left(COALESCE(v_trimmed, 'Attachment'), 120),
            'support_message', 'support_conversation', p_conversation_id
        );
    END IF;

    RETURN v_message_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: change conversation status (records resolution time)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_support_conversation_status(
    p_conversation_id UUID,
    p_status TEXT
)
RETURNS VOID AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_conv support_conversations%ROWTYPE;
    v_elapsed INT;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF p_status NOT IN ('new', 'waiting', 'active', 'pending', 'resolved', 'closed') THEN
        RAISE EXCEPTION 'Invalid status';
    END IF;

    SELECT * INTO v_conv FROM support_conversations
    WHERE id = p_conversation_id FOR UPDATE;

    IF p_status IN ('resolved', 'closed') AND v_conv.resolved_at IS NULL THEN
        v_elapsed := GREATEST(
            EXTRACT(EPOCH FROM (NOW() - v_conv.created_at))::INT, 0
        );
        UPDATE support_conversations SET
            status = p_status,
            resolved_at = NOW(),
            resolution_seconds = v_elapsed,
            closed_at = CASE WHEN p_status = 'closed' THEN NOW() ELSE closed_at END,
            sla_resolution_breached = (
                v_conv.sla_resolution_due_at IS NOT NULL
                AND NOW() > v_conv.sla_resolution_due_at
            )
        WHERE id = p_conversation_id;

        -- Let the requester know so they can rate the experience.
        IF v_conv.requester_type = 'customer' THEN
            PERFORM enqueue_notification(
                'customer', v_conv.requester_id,
                'Support request resolved',
                'Your support request was resolved. Tap to rate your experience.',
                'support_resolved', 'support_conversation', p_conversation_id
            );
        ELSIF v_conv.requester_type = 'rider' THEN
            PERFORM enqueue_notification(
                'driver', v_conv.requester_id,
                'Support request resolved',
                'Your support request was resolved.',
                'support_resolved', 'support_conversation', p_conversation_id
            );
        END IF;
    ELSE
        UPDATE support_conversations SET
            status = p_status,
            closed_at = CASE WHEN p_status = 'closed' THEN NOW() ELSE closed_at END
        WHERE id = p_conversation_id;
    END IF;

    PERFORM log_support_action(
        'agent', v_agent_id,
        (SELECT display_name FROM support_agents WHERE id = v_agent_id),
        'status_changed', 'conversation', p_conversation_id,
        jsonb_build_object('from', v_conv.status, 'to', p_status)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: internal note
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION add_support_internal_note(
    p_conversation_id UUID,
    p_body TEXT
)
RETURNS UUID AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_note_id UUID;
    v_trimmed TEXT := trim(COALESCE(p_body, ''));
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF char_length(v_trimmed) = 0 THEN
        RAISE EXCEPTION 'Note cannot be empty';
    END IF;

    INSERT INTO support_internal_notes (conversation_id, agent_id, body)
    VALUES (p_conversation_id, v_agent_id, v_trimmed)
    RETURNING id INTO v_note_id;

    PERFORM log_support_action(
        'agent', v_agent_id,
        (SELECT display_name FROM support_agents WHERE id = v_agent_id),
        'internal_note_added', 'conversation', p_conversation_id, '{}'::jsonb
    );

    RETURN v_note_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: create a ticket from a conversation
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION create_support_ticket(
    p_conversation_id UUID,
    p_category_key TEXT,
    p_subject TEXT,
    p_description TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_conv support_conversations%ROWTYPE;
    v_category support_ticket_categories%ROWTYPE;
    v_ticket_id UUID;
    v_reference TEXT;
    v_priority TEXT;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT * INTO v_conv FROM support_conversations WHERE id = p_conversation_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Conversation not found';
    END IF;

    SELECT * INTO v_category FROM support_ticket_categories
    WHERE key = p_category_key AND is_active = TRUE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Category not found';
    END IF;

    v_priority := COALESCE(p_priority, v_category.default_priority);
    IF v_priority NOT IN ('low', 'medium', 'high', 'urgent') THEN
        RAISE EXCEPTION 'Invalid priority';
    END IF;

    INSERT INTO support_tickets (
        conversation_id, category_id, requester_type, requester_id,
        order_id, restaurant_id, subject, description, priority,
        status, assigned_agent_id, opened_by_agent_id
    ) VALUES (
        p_conversation_id, v_category.id, v_conv.requester_type,
        v_conv.requester_id, v_conv.order_id, v_conv.restaurant_id,
        trim(p_subject), NULLIF(trim(COALESCE(p_description, '')), ''),
        v_priority, 'open', v_agent_id, v_agent_id
    ) RETURNING id, reference INTO v_ticket_id, v_reference;

    PERFORM log_support_action(
        'agent', v_agent_id,
        (SELECT display_name FROM support_agents WHERE id = v_agent_id),
        'ticket_created', 'ticket', v_ticket_id,
        jsonb_build_object('conversation_id', p_conversation_id,
                           'category', p_category_key)
    );

    RETURN jsonb_build_object('ticket_id', v_ticket_id, 'reference', v_reference);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION set_support_ticket_status(
    p_ticket_id UUID,
    p_status TEXT,
    p_resolution TEXT DEFAULT NULL
)
RETURNS VOID AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;
    IF p_status NOT IN ('open', 'in_progress', 'pending', 'resolved', 'closed') THEN
        RAISE EXCEPTION 'Invalid status';
    END IF;

    UPDATE support_tickets SET
        status = p_status,
        resolution = COALESCE(NULLIF(trim(COALESCE(p_resolution, '')), ''), resolution),
        resolved_at = CASE WHEN p_status IN ('resolved', 'closed')
                           THEN COALESCE(resolved_at, NOW()) ELSE resolved_at END,
        closed_at = CASE WHEN p_status = 'closed' THEN NOW() ELSE closed_at END
    WHERE id = p_ticket_id
      AND (
          is_support_supervisor()
          OR is_platform_admin()
          OR assigned_agent_id = v_agent_id
      );

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ticket not found or not authorized';
    END IF;

    PERFORM log_support_action(
        'agent', v_agent_id,
        (SELECT display_name FROM support_agents WHERE id = v_agent_id),
        'ticket_status_changed', 'ticket', p_ticket_id,
        jsonb_build_object('to', p_status)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: transfer to another agent and/or queue
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION transfer_support_conversation(
    p_conversation_id UUID,
    p_to_agent_id UUID DEFAULT NULL,
    p_to_queue_id UUID DEFAULT NULL,
    p_reason TEXT DEFAULT NULL
)
RETURNS VOID AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_conv support_conversations%ROWTYPE;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF p_to_agent_id IS NULL AND p_to_queue_id IS NULL THEN
        RAISE EXCEPTION 'Choose an agent or a queue to transfer to';
    END IF;

    SELECT * INTO v_conv FROM support_conversations
    WHERE id = p_conversation_id FOR UPDATE;

    INSERT INTO support_transfers (
        conversation_id, from_agent_id, to_agent_id,
        from_queue_id, to_queue_id, reason
    ) VALUES (
        p_conversation_id, v_conv.assigned_agent_id, p_to_agent_id,
        v_conv.queue_id, p_to_queue_id,
        NULLIF(trim(COALESCE(p_reason, '')), '')
    );

    UPDATE support_conversations SET
        assigned_agent_id = p_to_agent_id,
        queue_id = COALESCE(p_to_queue_id, queue_id),
        -- Unassigned transfers go back to the queue as waiting work.
        status = CASE WHEN p_to_agent_id IS NULL THEN 'waiting' ELSE 'active' END
    WHERE id = p_conversation_id;

    IF p_to_agent_id IS NOT NULL THEN
        INSERT INTO support_assignments (
            conversation_id, agent_id, assigned_by_agent_id, assign_mode
        ) VALUES (p_conversation_id, p_to_agent_id, v_agent_id, 'transfer');

        PERFORM enqueue_notification(
            'admin', p_to_agent_id,
            'Conversation transferred to you',
            COALESCE(NULLIF(trim(COALESCE(p_reason, '')), ''),
                     'A conversation was transferred to you.'),
            'support_transfer', 'support_conversation', p_conversation_id
        );
    END IF;

    PERFORM log_support_action(
        'agent', v_agent_id,
        (SELECT display_name FROM support_agents WHERE id = v_agent_id),
        'conversation_transferred', 'conversation', p_conversation_id,
        jsonb_build_object(
            'from_agent', v_conv.assigned_agent_id,
            'to_agent', p_to_agent_id,
            'from_queue', v_conv.queue_id,
            'to_queue', p_to_queue_id,
            'reason', p_reason
        )
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: escalate (raises priority, routes to escalation queue, notifies)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION escalate_support_conversation(
    p_conversation_id UUID,
    p_reason TEXT,
    p_priority TEXT DEFAULT 'high',
    p_to_agent_id UUID DEFAULT NULL
)
RETURNS VOID AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_conv support_conversations%ROWTYPE;
    v_queue_id UUID;
    v_supervisor RECORD;
    v_trimmed TEXT := trim(COALESCE(p_reason, ''));
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF char_length(v_trimmed) = 0 THEN
        RAISE EXCEPTION 'Escalation reason is required';
    END IF;
    IF p_priority NOT IN ('low', 'medium', 'high', 'urgent') THEN
        RAISE EXCEPTION 'Invalid priority';
    END IF;

    SELECT * INTO v_conv FROM support_conversations
    WHERE id = p_conversation_id FOR UPDATE;

    SELECT id INTO v_queue_id FROM support_queues WHERE key = 'escalation';

    INSERT INTO support_escalations (
        conversation_id, from_agent_id, to_agent_id, reason, priority
    ) VALUES (
        p_conversation_id, v_agent_id, p_to_agent_id, v_trimmed, p_priority
    );

    UPDATE support_conversations SET
        priority = p_priority,
        queue_id = COALESCE(v_queue_id, queue_id),
        assigned_agent_id = COALESCE(p_to_agent_id, assigned_agent_id)
    WHERE id = p_conversation_id;

    -- Recompute SLA against the new, higher priority.
    PERFORM apply_support_sla(p_conversation_id);

    -- Every supervisor and manager hears about an escalation.
    FOR v_supervisor IN
        SELECT id FROM support_agents
        WHERE status = 'active' AND role IN ('supervisor', 'manager', 'admin')
    LOOP
        PERFORM enqueue_notification(
            'admin', v_supervisor.id,
            'Conversation escalated',
            left(v_trimmed, 120),
            'support_escalation', 'support_conversation', p_conversation_id
        );
    END LOOP;

    PERFORM log_support_action(
        'agent', v_agent_id,
        (SELECT display_name FROM support_agents WHERE id = v_agent_id),
        'conversation_escalated', 'conversation', p_conversation_id,
        jsonb_build_object('reason', v_trimmed, 'priority', p_priority)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: mark requester messages as read (clears the inbox badge)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION mark_support_conversation_read(p_conversation_id UUID)
RETURNS VOID AS $$
BEGIN
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    UPDATE support_messages SET read_at = NOW()
    WHERE conversation_id = p_conversation_id
      AND sender_kind = 'requester'
      AND read_at IS NULL;

    UPDATE support_conversations SET unread_for_agent = 0
    WHERE id = p_conversation_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: quick replies + roster + queues for the workspace chrome
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_support_bootstrap()
RETURNS JSONB AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
BEGIN
    IF v_agent_id IS NULL AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    RETURN jsonb_build_object(
        'me', (
            SELECT jsonb_build_object(
                'id', a.id, 'name', a.display_name, 'email', a.email,
                'role', a.role, 'presence', a.presence,
                'max_concurrent_chats', a.max_concurrent_chats,
                'is_supervisor', a.role IN ('supervisor', 'manager', 'admin'),
                'is_manager', a.role IN ('manager', 'admin')
            ) FROM support_agents a WHERE a.id = v_agent_id
        ),
        'queues', (
            SELECT COALESCE(jsonb_agg(jsonb_build_object(
                'id', q.id, 'key', q.key, 'name', q.name,
                'user_scope', q.user_scope,
                'waiting', (
                    SELECT COUNT(*) FROM support_conversations c
                    WHERE c.queue_id = q.id AND c.status IN ('new', 'waiting')
                )
            ) ORDER BY q.sort_order), '[]'::jsonb)
            FROM support_queues q WHERE q.is_active = TRUE
        ),
        'quick_replies', (
            SELECT COALESCE(jsonb_agg(jsonb_build_object(
                'id', r.id, 'title', r.title, 'body', r.body,
                'shortcut', r.shortcut
            ) ORDER BY r.sort_order), '[]'::jsonb)
            FROM support_quick_replies r WHERE r.is_active = TRUE
        ),
        'categories', (
            SELECT COALESCE(jsonb_agg(jsonb_build_object(
                'id', c.id, 'key', c.key, 'name', c.name,
                'default_priority', c.default_priority
            ) ORDER BY c.sort_order), '[]'::jsonb)
            FROM support_ticket_categories c WHERE c.is_active = TRUE
        ),
        'agents', (
            SELECT COALESCE(jsonb_agg(jsonb_build_object(
                'id', a.id, 'name', a.display_name, 'role', a.role,
                'presence', a.presence,
                'active_chats', (
                    SELECT COUNT(*) FROM support_conversations c
                    WHERE c.assigned_agent_id = a.id
                      AND c.status IN ('active', 'pending')
                )
            ) ORDER BY a.display_name), '[]'::jsonb)
            FROM support_agents a WHERE a.status = 'active'
        )
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

GRANT EXECUTE ON FUNCTION claim_support_conversation(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION assign_support_conversation(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION get_support_workspace(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION agent_send_support_message(UUID, TEXT, TEXT, TEXT, TEXT)
    TO authenticated;
GRANT EXECUTE ON FUNCTION set_support_conversation_status(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION add_support_internal_note(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION create_support_ticket(UUID, TEXT, TEXT, TEXT, TEXT)
    TO authenticated;
GRANT EXECUTE ON FUNCTION set_support_ticket_status(UUID, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION transfer_support_conversation(UUID, UUID, UUID, TEXT)
    TO authenticated;
GRANT EXECUTE ON FUNCTION escalate_support_conversation(UUID, TEXT, TEXT, UUID)
    TO authenticated;
GRANT EXECUTE ON FUNCTION mark_support_conversation_read(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION get_support_bootstrap() TO authenticated;
