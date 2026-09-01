-- ============================================================================
-- Phase 13 — Support Center RPCs
-- Migration: 036_support_center_rpcs.sql
--
-- All client interaction with the support domain goes through these functions
-- so conversation counters, SLA timers and the audit log always stay correct.
--
-- Riders have no auth session, so requester-facing functions take an explicit
-- (p_requester_type, p_requester_id) pair, are SECURITY DEFINER, and verify
-- ownership internally — the same contract as get_order_chat / send_order_chat.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- AGENT INVITES
--
-- Platform admins invite an agent by email. When that person signs up through
-- Supabase Auth the trigger below promotes the invite into a support_agents
-- row. This avoids ever putting a service-role key in a client app.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_agent_invites (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    email TEXT NOT NULL UNIQUE CHECK (char_length(trim(email)) > 0),
    display_name TEXT NOT NULL CHECK (char_length(display_name) > 0),
    role TEXT NOT NULL DEFAULT 'agent' CHECK (role IN (
        'agent', 'senior_agent', 'supervisor', 'manager', 'admin'
    )),
    team_id UUID REFERENCES support_teams(id) ON DELETE SET NULL,
    max_concurrent_chats INTEGER NOT NULL DEFAULT 5
        CHECK (max_concurrent_chats > 0),
    queue_keys JSONB NOT NULL DEFAULT '[]',
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'accepted', 'revoked')),
    invited_by UUID REFERENCES platform_admins(id) ON DELETE SET NULL,
    accepted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_agent_invites_status
    ON support_agent_invites(status, created_at DESC);

DROP TRIGGER IF EXISTS trg_support_agent_invites_updated_at ON support_agent_invites;
CREATE TRIGGER trg_support_agent_invites_updated_at
    BEFORE UPDATE ON support_agent_invites
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

ALTER TABLE support_agent_invites ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Platform admins manage agent invites" ON support_agent_invites;
CREATE POLICY "Platform admins manage agent invites"
    ON support_agent_invites FOR ALL
    USING (is_platform_admin() OR is_support_manager())
    WITH CHECK (is_platform_admin() OR is_support_manager());

-- Promote a pending invite once the invited email signs up.
CREATE OR REPLACE FUNCTION accept_support_agent_invite()
RETURNS TRIGGER AS $$
DECLARE
    v_invite support_agent_invites%ROWTYPE;
    v_queue_key TEXT;
BEGIN
    IF NEW.email IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT * INTO v_invite
    FROM support_agent_invites
    WHERE lower(email) = lower(NEW.email) AND status = 'pending';

    IF NOT FOUND THEN
        RETURN NEW;
    END IF;

    INSERT INTO support_agents (
        id, email, display_name, role, team_id, max_concurrent_chats, status
    ) VALUES (
        NEW.id,
        NEW.email,
        v_invite.display_name,
        v_invite.role,
        v_invite.team_id,
        v_invite.max_concurrent_chats,
        'active'
    )
    ON CONFLICT (id) DO NOTHING;

    FOR v_queue_key IN
        SELECT jsonb_array_elements_text(v_invite.queue_keys)
    LOOP
        INSERT INTO support_agent_queues (agent_id, queue_id)
        SELECT NEW.id, q.id FROM support_queues q WHERE q.key = v_queue_key
        ON CONFLICT DO NOTHING;
    END LOOP;

    UPDATE support_agent_invites
    SET status = 'accepted', accepted_at = NOW()
    WHERE id = v_invite.id;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_accept_support_agent_invite ON auth.users;
CREATE TRIGGER trg_accept_support_agent_invite
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION accept_support_agent_invite();

-- ---------------------------------------------------------------------------
-- INTERNAL HELPERS
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION log_support_action(
    p_actor_type TEXT,
    p_actor_id UUID,
    p_actor_name TEXT,
    p_action TEXT,
    p_entity_type TEXT,
    p_entity_id UUID,
    p_metadata JSONB DEFAULT '{}'
)
RETURNS VOID AS $$
BEGIN
    INSERT INTO support_audit_logs (
        actor_type, actor_id, actor_name, action,
        entity_type, entity_id, metadata
    ) VALUES (
        p_actor_type, p_actor_id, p_actor_name, p_action,
        p_entity_type, p_entity_id, COALESCE(p_metadata, '{}'::jsonb)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Stamp SLA deadlines on a conversation from the active rules.
CREATE OR REPLACE FUNCTION apply_support_sla(p_conversation_id UUID)
RETURNS VOID AS $$
DECLARE
    v_priority TEXT;
    v_created TIMESTAMPTZ;
    v_rule support_sla_rules%ROWTYPE;
BEGIN
    SELECT priority, created_at INTO v_priority, v_created
    FROM support_conversations WHERE id = p_conversation_id;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    SELECT * INTO v_rule FROM support_sla_rules
    WHERE priority = v_priority AND is_active = TRUE;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    UPDATE support_conversations SET
        sla_first_response_due_at =
            v_created + make_interval(secs => v_rule.first_response_seconds),
        sla_resolution_due_at =
            v_created + make_interval(secs => v_rule.resolution_seconds)
    WHERE id = p_conversation_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Verify that (requester_type, requester_id) really owns the conversation.
CREATE OR REPLACE FUNCTION assert_support_requester(
    p_conversation_id UUID,
    p_requester_type TEXT,
    p_requester_id UUID
)
RETURNS support_conversations AS $$
DECLARE
    v_conv support_conversations%ROWTYPE;
BEGIN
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
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- Resolve the queue a new conversation should land in.
CREATE OR REPLACE FUNCTION resolve_support_queue(
    p_requester_type TEXT,
    p_queue_key TEXT DEFAULT NULL
)
RETURNS UUID AS $$
DECLARE
    v_queue_id UUID;
BEGIN
    IF p_queue_key IS NOT NULL THEN
        SELECT id INTO v_queue_id FROM support_queues
        WHERE key = p_queue_key AND is_active = TRUE;
        IF v_queue_id IS NOT NULL THEN
            RETURN v_queue_id;
        END IF;
    END IF;

    SELECT id INTO v_queue_id FROM support_queues
    WHERE is_active = TRUE
      AND key = CASE p_requester_type
                    WHEN 'customer' THEN 'customer_support'
                    WHEN 'rider' THEN 'rider_support'
                    WHEN 'merchant' THEN 'merchant_support'
                END;

    RETURN v_queue_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- ---------------------------------------------------------------------------
-- OPEN / REUSE A CONVERSATION  (customer, rider, merchant)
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
RETURNS JSONB AS $$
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
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- REQUESTER: read thread
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_support_thread(
    p_conversation_id UUID,
    p_requester_type TEXT,
    p_requester_id UUID,
    p_limit INT DEFAULT 50
)
RETURNS JSONB AS $$
DECLARE
    v_conv support_conversations%ROWTYPE;
    v_messages JSONB;
BEGIN
    v_conv := assert_support_requester(
        p_conversation_id, p_requester_type, p_requester_id
    );

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', m.id,
                'sender_kind', m.sender_kind,
                'sender_name', m.sender_name,
                'message_type', m.message_type,
                'body', m.body,
                'attachment_url', m.attachment_url,
                'created_at', m.created_at,
                'read_at', m.read_at
            ) ORDER BY m.created_at ASC
        ),
        '[]'::jsonb
    ) INTO v_messages
    FROM (
        SELECT id, sender_kind, sender_name, message_type, body,
               attachment_url, created_at, read_at
        FROM support_messages
        WHERE conversation_id = p_conversation_id
        ORDER BY created_at DESC
        LIMIT GREATEST(p_limit, 1)
    ) m;

    RETURN jsonb_build_object(
        'conversation', jsonb_build_object(
            'id', v_conv.id,
            'reference', v_conv.reference,
            'status', v_conv.status,
            'priority', v_conv.priority,
            'subject', v_conv.subject,
            'order_id', v_conv.order_id,
            'created_at', v_conv.created_at,
            'resolved_at', v_conv.resolved_at,
            'agent_name', (
                SELECT display_name FROM support_agents
                WHERE id = v_conv.assigned_agent_id
            ),
            'can_rate', v_conv.status IN ('resolved', 'closed')
                AND NOT EXISTS (
                    SELECT 1 FROM support_ratings r
                    WHERE r.conversation_id = v_conv.id
                )
        ),
        'messages', v_messages
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- ---------------------------------------------------------------------------
-- REQUESTER: send message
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

    -- Idempotent retry: return the existing message instead of duplicating.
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

    IF v_conv.assigned_agent_id IS NOT NULL THEN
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
-- REQUESTER: list own conversations / tickets
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION list_my_support_conversations(
    p_requester_type TEXT,
    p_requester_id UUID,
    p_limit INT DEFAULT 30
)
RETURNS JSONB AS $$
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
    )
    FROM support_conversations c
    WHERE c.requester_type = p_requester_type
      AND c.requester_id = p_requester_id
    LIMIT GREATEST(p_limit, 1);
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- ---------------------------------------------------------------------------
-- REQUESTER: rate the support experience
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION rate_support_conversation(
    p_conversation_id UUID,
    p_requester_type TEXT,
    p_requester_id UUID,
    p_rating INT,
    p_comment TEXT DEFAULT NULL
)
RETURNS VOID AS $$
DECLARE
    v_conv support_conversations%ROWTYPE;
BEGIN
    v_conv := assert_support_requester(
        p_conversation_id, p_requester_type, p_requester_id
    );

    IF p_rating < 1 OR p_rating > 5 THEN
        RAISE EXCEPTION 'Rating must be between 1 and 5';
    END IF;

    IF v_conv.status NOT IN ('resolved', 'closed') THEN
        RAISE EXCEPTION 'You can rate support once the issue is resolved';
    END IF;

    INSERT INTO support_ratings (conversation_id, agent_id, rating, comment)
    VALUES (
        p_conversation_id, v_conv.assigned_agent_id, p_rating,
        NULLIF(trim(COALESCE(p_comment, '')), '')
    )
    ON CONFLICT (conversation_id) DO UPDATE
        SET rating = EXCLUDED.rating, comment = EXCLUDED.comment;

    PERFORM log_support_action(
        p_requester_type, p_requester_id, NULL,
        'support_rated', 'conversation', p_conversation_id,
        jsonb_build_object('rating', p_rating)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: presence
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
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- AGENT: dashboard statistics
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_support_dashboard_stats()
RETURNS JSONB AS $$
DECLARE
    v_result JSONB;
BEGIN
    IF NOT is_support_agent() AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT jsonb_build_object(
        'waiting', (
            SELECT COUNT(*) FROM support_conversations
            WHERE status IN ('new', 'waiting')
        ),
        'active', (
            SELECT COUNT(*) FROM support_conversations WHERE status = 'active'
        ),
        'pending_tickets', (
            SELECT COUNT(*) FROM support_tickets
            WHERE status IN ('open', 'in_progress', 'pending')
        ),
        'resolved_today', (
            SELECT COUNT(*) FROM support_conversations
            WHERE status IN ('resolved', 'closed')
              AND resolved_at >= date_trunc('day', NOW())
        ),
        'avg_first_response_seconds', (
            SELECT COALESCE(ROUND(AVG(first_response_seconds)), 0)
            FROM support_conversations
            WHERE first_response_seconds IS NOT NULL
              AND created_at >= NOW() - INTERVAL '7 days'
        ),
        'avg_resolution_seconds', (
            SELECT COALESCE(ROUND(AVG(resolution_seconds)), 0)
            FROM support_conversations
            WHERE resolution_seconds IS NOT NULL
              AND created_at >= NOW() - INTERVAL '7 days'
        ),
        'online_agents', (
            SELECT COUNT(*) FROM support_agents
            WHERE status = 'active' AND presence IN ('online', 'busy')
        ),
        'sla_breaches', (
            SELECT COUNT(*) FROM support_conversations
            WHERE (sla_first_response_breached OR sla_resolution_breached)
              AND status NOT IN ('resolved', 'closed')
        ),
        'satisfaction', (
            SELECT COALESCE(ROUND(AVG(rating)::numeric, 2), 0)
            FROM support_ratings
            WHERE created_at >= NOW() - INTERVAL '30 days'
        )
    ) INTO v_result;

    RETURN v_result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- ---------------------------------------------------------------------------
-- AGENT: inbox listing with filters + search
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION list_support_inbox(
    p_status TEXT DEFAULT NULL,
    p_queue_id UUID DEFAULT NULL,
    p_requester_type TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_assigned_to_me BOOLEAN DEFAULT FALSE,
    p_search TEXT DEFAULT NULL,
    p_limit INT DEFAULT 50,
    p_offset INT DEFAULT 0
)
RETURNS JSONB AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_search TEXT := NULLIF(trim(COALESCE(p_search, '')), '');
    v_result JSONB;
BEGIN
    IF v_agent_id IS NULL AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT COALESCE(
        jsonb_agg(row_to_json(t)::jsonb ORDER BY t.last_message_at DESC NULLS LAST),
        '[]'::jsonb
    ) INTO v_result
    FROM (
        SELECT
            c.id,
            c.reference,
            c.requester_type,
            c.requester_id,
            c.status,
            c.priority,
            c.subject,
            c.order_id,
            c.queue_id,
            c.assigned_agent_id,
            c.last_message_at,
            c.created_at,
            c.unread_for_agent,
            c.sla_first_response_due_at,
            c.sla_first_response_breached,
            c.first_response_at,
            q.name AS queue_name,
            ag.display_name AS agent_name,
            COALESCE(
                cu.display_name,
                ri.name,
                re.name
            ) AS requester_name,
            COALESCE(cu.phone, ri.phone, re.phone) AS requester_phone,
            o.order_number,
            o.status AS order_status,
            (
                SELECT m.body FROM support_messages m
                WHERE m.conversation_id = c.id
                ORDER BY m.created_at DESC LIMIT 1
            ) AS last_message
        FROM support_conversations c
        LEFT JOIN support_queues q ON q.id = c.queue_id
        LEFT JOIN support_agents ag ON ag.id = c.assigned_agent_id
        LEFT JOIN customers cu
            ON c.requester_type = 'customer' AND cu.id = c.requester_id
        LEFT JOIN riders ri
            ON c.requester_type = 'rider' AND ri.id = c.requester_id
        LEFT JOIN restaurants re
            ON c.requester_type = 'merchant' AND re.id = c.requester_id
        LEFT JOIN orders o ON o.id = c.order_id
        WHERE (p_status IS NULL OR c.status = p_status)
          AND (p_queue_id IS NULL OR c.queue_id = p_queue_id)
          AND (p_requester_type IS NULL OR c.requester_type = p_requester_type)
          AND (p_priority IS NULL OR c.priority = p_priority)
          AND (NOT p_assigned_to_me OR c.assigned_agent_id = v_agent_id)
          -- Non-supervisors only see their own work plus their queues' work.
          AND (
              is_support_supervisor()
              OR is_platform_admin()
              OR c.assigned_agent_id = v_agent_id
              OR c.assigned_agent_id IS NULL
              OR EXISTS (
                  SELECT 1 FROM support_agent_queues aq
                  WHERE aq.agent_id = v_agent_id AND aq.queue_id = c.queue_id
              )
          )
          AND (
              v_search IS NULL
              OR c.reference ILIKE '%' || v_search || '%'
              OR cu.display_name ILIKE '%' || v_search || '%'
              OR cu.email ILIKE '%' || v_search || '%'
              OR cu.phone ILIKE '%' || v_search || '%'
              OR ri.name ILIKE '%' || v_search || '%'
              OR ri.phone ILIKE '%' || v_search || '%'
              OR re.name ILIKE '%' || v_search || '%'
              OR o.order_number::TEXT = v_search
              OR c.id::TEXT = v_search
          )
        ORDER BY c.last_message_at DESC NULLS LAST
        LIMIT GREATEST(p_limit, 1)
        OFFSET GREATEST(p_offset, 0)
    ) t;

    RETURN v_result;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

GRANT EXECUTE ON FUNCTION open_support_conversation(TEXT, UUID, TEXT, UUID, TEXT, TEXT, TEXT)
    TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_support_thread(UUID, TEXT, UUID, INT)
    TO anon, authenticated;
GRANT EXECUTE ON FUNCTION send_support_message(UUID, TEXT, UUID, TEXT, TEXT, TEXT, TEXT, DECIMAL, DECIMAL)
    TO anon, authenticated;
GRANT EXECUTE ON FUNCTION list_my_support_conversations(TEXT, UUID, INT)
    TO anon, authenticated;
GRANT EXECUTE ON FUNCTION rate_support_conversation(UUID, TEXT, UUID, INT, TEXT)
    TO anon, authenticated;
GRANT EXECUTE ON FUNCTION set_support_agent_presence(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION get_support_dashboard_stats() TO authenticated;
GRANT EXECUTE ON FUNCTION list_support_inbox(TEXT, UUID, TEXT, TEXT, BOOLEAN, TEXT, INT, INT)
    TO authenticated;
