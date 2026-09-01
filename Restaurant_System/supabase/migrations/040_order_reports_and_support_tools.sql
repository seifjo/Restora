-- ===========================================================================
-- 040 — Order reports, support end-of-chat, global search, account summaries
--
--  1. order_reports: riders file a structured report against a delivery; it
--     stays attached to the order and support agents can read and resolve it.
--  2. set_support_conversation_status now writes a visible system message into
--     the thread and notifies merchants too, so closing a chat actually ends
--     it for the customer / rider / merchant.
--  3. support_global_search: one agent-facing search across customers,
--     riders, restaurants, orders, conversations and tickets.
--  4. Rider payout history + work statistics (days worked).
--  5. Customer account summary for the profile screen.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. ORDER REPORTS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS order_reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    -- Who filed it. Riders today; kept generic so merchants/agents can later.
    reporter_type TEXT NOT NULL DEFAULT 'rider' CHECK (reporter_type IN (
        'rider', 'merchant', 'customer', 'agent'
    )),
    reporter_id UUID,
    reporter_name TEXT,
    rider_id UUID REFERENCES riders(id) ON DELETE SET NULL,
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE SET NULL,
    category TEXT NOT NULL CHECK (category IN (
        'customer_unreachable', 'wrong_address', 'customer_refused',
        'restaurant_delay', 'order_not_ready', 'missing_item',
        'damaged_order', 'payment_issue', 'vehicle_problem',
        'accident', 'traffic_delay', 'safety_concern', 'other'
    )),
    severity TEXT NOT NULL DEFAULT 'normal' CHECK (severity IN (
        'low', 'normal', 'high', 'critical'
    )),
    description TEXT NOT NULL CHECK (char_length(trim(description)) > 0),
    photo_url TEXT,
    latitude DECIMAL(10, 7),
    longitude DECIMAL(10, 7),
    -- Snapshot of the delivery state when the report was filed.
    order_status_at_report TEXT,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN (
        'open', 'acknowledged', 'resolved', 'dismissed'
    )),
    resolved_by_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    resolution_note TEXT,
    resolved_at TIMESTAMPTZ,
    -- Set when an agent turns the report into a support conversation.
    support_conversation_id UUID REFERENCES support_conversations(id)
        ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_order_reports_order
    ON order_reports(order_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_order_reports_rider
    ON order_reports(rider_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_order_reports_status
    ON order_reports(status, severity, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_order_reports_restaurant
    ON order_reports(restaurant_id, created_at DESC);

DROP TRIGGER IF EXISTS trg_order_reports_updated_at ON order_reports;
CREATE TRIGGER trg_order_reports_updated_at
    BEFORE UPDATE ON order_reports
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

ALTER TABLE order_reports ENABLE ROW LEVEL SECURITY;

-- Agents and platform admins read every report.
DROP POLICY IF EXISTS "Support reads order reports" ON order_reports;
CREATE POLICY "Support reads order reports"
    ON order_reports FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Support updates order reports" ON order_reports;
CREATE POLICY "Support updates order reports"
    ON order_reports FOR UPDATE
    USING (is_support_agent() OR is_platform_admin());

-- Merchants read reports filed against their own orders.
DROP POLICY IF EXISTS "Merchants read own order reports" ON order_reports;
CREATE POLICY "Merchants read own order reports"
    ON order_reports FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

-- Riders have no auth session, so their access goes through the
-- SECURITY DEFINER RPCs below rather than a policy.

-- ---------------------------------------------------------------------------
-- Rider files a report against a delivery.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION submit_order_report(
    p_order_id UUID,
    p_rider_id UUID,
    p_category TEXT,
    p_description TEXT,
    p_severity TEXT DEFAULT 'normal',
    p_photo_url TEXT DEFAULT NULL,
    p_latitude DECIMAL DEFAULT NULL,
    p_longitude DECIMAL DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_order orders%ROWTYPE;
    v_rider riders%ROWTYPE;
    v_report_id UUID;
    v_trimmed TEXT;
BEGIN
    v_trimmed := trim(COALESCE(p_description, ''));
    IF char_length(v_trimmed) < 3 THEN
        RAISE EXCEPTION 'Please describe the problem';
    END IF;

    SELECT * INTO v_rider FROM riders WHERE id = p_rider_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;
    IF v_rider.status = 'DISABLED' THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT * INTO v_order FROM orders WHERE id = p_order_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order not found';
    END IF;

    -- A rider may only report on a delivery assigned to them.
    IF v_order.rider_id IS DISTINCT FROM p_rider_id THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    INSERT INTO order_reports (
        order_id, reporter_type, reporter_id, reporter_name,
        rider_id, restaurant_id, category, severity, description,
        photo_url, latitude, longitude, order_status_at_report
    ) VALUES (
        p_order_id, 'rider', p_rider_id, v_rider.name,
        p_rider_id, v_order.restaurant_id, p_category,
        COALESCE(p_severity, 'normal'), v_trimmed,
        p_photo_url, p_latitude, p_longitude, v_order.status
    ) RETURNING id INTO v_report_id;

    -- Agents pick reports up from the order context in the Support Center, so
    -- the only push needed here is to the merchant who owns the order.
    -- Keep the merchant in the loop about their own order.
    IF v_order.restaurant_id IS NOT NULL THEN
        PERFORM notify_restaurant_staff(
            v_order.restaurant_id,
            'Rider reported a problem',
            format('Order #%s: %s', v_order.order_number, left(v_trimmed, 90)),
            'order_report', 'order_report', v_report_id
        );
    END IF;

    RETURN jsonb_build_object('report_id', v_report_id);
END;
$$;

-- ---------------------------------------------------------------------------
-- Reports the rider filed, either for one order or across recent deliveries.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_rider_order_reports(
    p_rider_id UUID,
    p_order_id UUID DEFAULT NULL,
    p_limit INT DEFAULT 50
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
    IF NOT EXISTS (SELECT 1 FROM riders WHERE id = p_rider_id) THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', r.id,
                'order_id', r.order_id,
                'order_number', o.order_number,
                'category', r.category,
                'severity', r.severity,
                'description', r.description,
                'photo_url', r.photo_url,
                'status', r.status,
                'resolution_note', r.resolution_note,
                'resolved_at', r.resolved_at,
                'created_at', r.created_at
            ) ORDER BY r.created_at DESC
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM (
        SELECT * FROM order_reports
        WHERE rider_id = p_rider_id
          AND (p_order_id IS NULL OR order_id = p_order_id)
        ORDER BY created_at DESC
        LIMIT GREATEST(p_limit, 1)
    ) r
    LEFT JOIN orders o ON o.id = r.order_id;

    RETURN v_result;
END;
$$;

-- ---------------------------------------------------------------------------
-- Agent view of the reports attached to an order.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_order_reports_for_support(p_order_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_result JSONB;
BEGIN
    IF NOT (is_support_agent() OR is_platform_admin()) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', r.id,
                'order_id', r.order_id,
                'reporter_type', r.reporter_type,
                'reporter_name', r.reporter_name,
                'rider_id', r.rider_id,
                'category', r.category,
                'severity', r.severity,
                'description', r.description,
                'photo_url', r.photo_url,
                'latitude', r.latitude,
                'longitude', r.longitude,
                'order_status_at_report', r.order_status_at_report,
                'status', r.status,
                'resolution_note', r.resolution_note,
                'resolved_at', r.resolved_at,
                'created_at', r.created_at
            ) ORDER BY r.created_at DESC
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM order_reports r
    WHERE r.order_id = p_order_id;

    RETURN v_result;
END;
$$;

-- ---------------------------------------------------------------------------
-- Agent resolves / dismisses / acknowledges a report.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION resolve_order_report(
    p_report_id UUID,
    p_status TEXT,
    p_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_report order_reports%ROWTYPE;
BEGIN
    IF v_agent_id IS NULL AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not a support agent';
    END IF;
    IF p_status NOT IN ('open', 'acknowledged', 'resolved', 'dismissed') THEN
        RAISE EXCEPTION 'Invalid status';
    END IF;

    SELECT * INTO v_report FROM order_reports WHERE id = p_report_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Report not found';
    END IF;

    UPDATE order_reports SET
        status = p_status,
        resolution_note = COALESCE(NULLIF(trim(COALESCE(p_note, '')), ''),
                                   resolution_note),
        resolved_by_agent_id = v_agent_id,
        resolved_at = CASE
            WHEN p_status IN ('resolved', 'dismissed') THEN NOW()
            ELSE NULL
        END
    WHERE id = p_report_id;

    PERFORM log_support_action(
        'agent', v_agent_id,
        (SELECT display_name FROM support_agents WHERE id = v_agent_id),
        'order_report_' || p_status, 'order_report', p_report_id,
        jsonb_build_object('order_id', v_report.order_id)
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. CLOSING A CHAT ACTUALLY ENDS IT FOR THE REQUESTER
--
-- Adds a system message the client can render, and notifies merchants (which
-- the previous version skipped).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_support_conversation_status(
    p_conversation_id UUID,
    p_status TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_agent_name TEXT;
    v_conv support_conversations%ROWTYPE;
    v_elapsed INT;
    v_system_body TEXT;
    v_title TEXT;
    v_body TEXT;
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

    SELECT display_name INTO v_agent_name
    FROM support_agents WHERE id = v_agent_id;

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
    ELSE
        UPDATE support_conversations SET
            status = p_status,
            closed_at = CASE WHEN p_status = 'closed' THEN NOW() ELSE closed_at END,
            resolved_at = CASE
                WHEN p_status = 'closed' AND resolved_at IS NULL THEN NOW()
                ELSE resolved_at
            END
        WHERE id = p_conversation_id;
    END IF;

    -- A visible in-thread marker, so the requester sees the chat end rather
    -- than silently losing the ability to reply.
    IF p_status IN ('resolved', 'closed') THEN
        v_system_body := CASE
            WHEN p_status = 'closed' THEN format(
                'This conversation was closed by %s. Start a new request if '
                'you still need help.',
                COALESCE(v_agent_name, 'support')
            )
            ELSE format(
                'Marked as resolved by %s. You can rate your experience below.',
                COALESCE(v_agent_name, 'support')
            )
        END;

        INSERT INTO support_messages (
            conversation_id, sender_kind, sender_name, message_type, body
        ) VALUES (
            p_conversation_id, 'system', 'Support', 'text', v_system_body
        );

        UPDATE support_conversations SET
            last_message_at = NOW(),
            unread_for_requester = unread_for_requester + 1
        WHERE id = p_conversation_id;

        v_title := CASE
            WHEN p_status = 'closed' THEN 'Support conversation closed'
            ELSE 'Support request resolved'
        END;
        v_body := CASE
            WHEN p_status = 'closed'
                THEN 'Your support conversation was closed.'
            ELSE 'Your support request was resolved. Tap to rate your experience.'
        END;

        IF v_conv.requester_type = 'customer' THEN
            PERFORM enqueue_notification(
                'customer', v_conv.requester_id, v_title, v_body,
                'support_' || p_status, 'support_conversation', p_conversation_id
            );
        ELSIF v_conv.requester_type = 'rider' THEN
            PERFORM enqueue_notification(
                'driver', v_conv.requester_id, v_title, v_body,
                'support_' || p_status, 'support_conversation', p_conversation_id
            );
        ELSIF v_conv.requester_type = 'merchant' THEN
            PERFORM notify_restaurant_staff(
                v_conv.requester_id, v_title, v_body,
                'support_' || p_status, 'support_conversation', p_conversation_id
            );
        END IF;
    END IF;

    PERFORM log_support_action(
        'agent', v_agent_id, v_agent_name,
        'status_changed', 'conversation', p_conversation_id,
        jsonb_build_object('from', v_conv.status, 'to', p_status)
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. GLOBAL SEARCH FOR AGENTS
--
-- One call, several entity types, so an agent can paste a phone number, an
-- email, an order number or a reference and find the right record.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION support_global_search(
    p_query TEXT,
    p_limit INT DEFAULT 10
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_q TEXT;
    v_like TEXT;
    v_num BIGINT;
    v_uuid UUID;
    v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 10), 1), 50);
    v_customers JSONB;
    v_riders JSONB;
    v_restaurants JSONB;
    v_orders JSONB;
    v_conversations JSONB;
    v_tickets JSONB;
BEGIN
    IF NOT (is_support_agent() OR is_platform_admin()) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    v_q := trim(COALESCE(p_query, ''));
    IF char_length(v_q) < 2 THEN
        RAISE EXCEPTION 'Enter at least 2 characters to search';
    END IF;
    v_like := '%' || v_q || '%';

    -- Bare digits are treated as an order number as well as a phone fragment.
    BEGIN
        v_num := v_q::BIGINT;
    EXCEPTION WHEN OTHERS THEN
        v_num := NULL;
    END;

    BEGIN
        v_uuid := v_q::UUID;
    EXCEPTION WHEN OTHERS THEN
        v_uuid := NULL;
    END;

    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_customers FROM (
        SELECT jsonb_build_object(
            'id', c.id,
            'name', c.display_name,
            'email', c.email,
            'phone', c.phone,
            'status', c.status,
            'created_at', c.created_at,
            'order_count', (
                SELECT COUNT(*) FROM orders o WHERE o.customer_id = c.id
            )
        ) AS x
        FROM customers c
        WHERE c.display_name ILIKE v_like
           OR c.email ILIKE v_like
           OR c.phone ILIKE v_like
           OR (v_uuid IS NOT NULL AND c.id = v_uuid)
        ORDER BY c.created_at DESC
        LIMIT v_limit
    ) s;

    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_riders FROM (
        SELECT jsonb_build_object(
            'id', r.id,
            'name', r.name,
            'phone', r.phone,
            'status', r.status,
            'is_online', r.is_online,
            'restaurant_id', r.restaurant_id,
            'delivery_count', (
                SELECT COUNT(*) FROM orders o
                WHERE o.rider_id = r.id AND o.status = 'delivered'
            )
        ) AS x
        FROM riders r
        WHERE r.name ILIKE v_like
           OR r.phone ILIKE v_like
           OR (v_uuid IS NOT NULL AND r.id = v_uuid)
        ORDER BY r.created_at DESC
        LIMIT v_limit
    ) s;

    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_restaurants FROM (
        SELECT jsonb_build_object(
            'id', t.id,
            'name', t.name,
            'phone', t.phone,
            'email', t.email,
            'status', t.status,
            'order_count', (
                SELECT COUNT(*) FROM orders o WHERE o.restaurant_id = t.id
            )
        ) AS x
        FROM restaurants t
        WHERE t.name ILIKE v_like
           OR t.phone ILIKE v_like
           OR t.email ILIKE v_like
           OR (v_uuid IS NOT NULL AND t.id = v_uuid)
        ORDER BY t.created_at DESC
        LIMIT v_limit
    ) s;

    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_orders FROM (
        SELECT jsonb_build_object(
            'id', o.id,
            'order_number', o.order_number,
            'status', o.status,
            'total', o.total,
            'order_type', o.order_type,
            'created_at', o.created_at,
            'restaurant_id', o.restaurant_id,
            'restaurant_name', (
                SELECT name FROM restaurants WHERE id = o.restaurant_id
            ),
            'customer_id', o.customer_id,
            'customer_name', (
                SELECT display_name FROM customers WHERE id = o.customer_id
            ),
            'rider_id', o.rider_id,
            'rider_name', (SELECT name FROM riders WHERE id = o.rider_id)
        ) AS x
        FROM orders o
        WHERE (v_num IS NOT NULL AND o.order_number = v_num)
           OR (v_uuid IS NOT NULL AND o.id = v_uuid)
        ORDER BY o.created_at DESC
        LIMIT v_limit
    ) s;

    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_conversations FROM (
        SELECT jsonb_build_object(
            'id', c.id,
            'reference', c.reference,
            'requester_type', c.requester_type,
            'status', c.status,
            'priority', c.priority,
            'subject', c.subject,
            'created_at', c.created_at
        ) AS x
        FROM support_conversations c
        WHERE c.reference ILIKE v_like
           OR c.subject ILIKE v_like
           OR (v_uuid IS NOT NULL AND c.id = v_uuid)
        ORDER BY c.created_at DESC
        LIMIT v_limit
    ) s;

    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_tickets FROM (
        SELECT jsonb_build_object(
            'id', t.id,
            'reference', t.reference,
            'subject', t.subject,
            'status', t.status,
            'priority', t.priority,
            'conversation_id', t.conversation_id,
            'created_at', t.created_at
        ) AS x
        FROM support_tickets t
        WHERE t.reference ILIKE v_like
           OR t.subject ILIKE v_like
           OR (v_uuid IS NOT NULL AND t.id = v_uuid)
        ORDER BY t.created_at DESC
        LIMIT v_limit
    ) s;

    RETURN jsonb_build_object(
        'query', v_q,
        'customers', v_customers,
        'riders', v_riders,
        'restaurants', v_restaurants,
        'orders', v_orders,
        'conversations', v_conversations,
        'tickets', v_tickets
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- Full support profile for one entity, opened from a search result.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_support_entity_profile(
    p_entity_type TEXT,
    p_entity_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_profile JSONB;
    v_orders JSONB;
    v_conversations JSONB;
BEGIN
    IF NOT (is_support_agent() OR is_platform_admin()) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    IF p_entity_type = 'customer' THEN
        SELECT jsonb_build_object(
            'id', c.id,
            'name', c.display_name,
            'email', c.email,
            'phone', c.phone,
            'status', c.status,
            'created_at', c.created_at,
            'total_orders', (
                SELECT COUNT(*) FROM orders WHERE customer_id = c.id
            ),
            'completed_orders', (
                SELECT COUNT(*) FROM orders
                WHERE customer_id = c.id AND status IN ('delivered', 'completed')
            ),
            'cancelled_orders', (
                SELECT COUNT(*) FROM orders
                WHERE customer_id = c.id AND status IN ('cancelled', 'rejected')
            ),
            'total_spend', (
                SELECT COALESCE(SUM(total), 0) FROM orders
                WHERE customer_id = c.id AND status IN ('delivered', 'completed')
            )
        ) INTO v_profile
        FROM customers c WHERE c.id = p_entity_id;

    ELSIF p_entity_type = 'rider' THEN
        SELECT jsonb_build_object(
            'id', r.id,
            'name', r.name,
            'phone', r.phone,
            'status', r.status,
            'is_online', r.is_online,
            'created_at', r.created_at,
            'restaurant_id', r.restaurant_id,
            'restaurant_name', (
                SELECT name FROM restaurants WHERE id = r.restaurant_id
            ),
            'total_deliveries', (
                SELECT COUNT(*) FROM orders
                WHERE rider_id = r.id AND status = 'delivered'
            ),
            'wallet_balance', (
                SELECT COALESCE(balance, 0) FROM wallets
                WHERE owner_type = 'driver' AND owner_id = r.id
            ),
            'open_reports', (
                SELECT COUNT(*) FROM order_reports
                WHERE rider_id = r.id AND status = 'open'
            )
        ) INTO v_profile
        FROM riders r WHERE r.id = p_entity_id;

    ELSIF p_entity_type = 'merchant' THEN
        SELECT jsonb_build_object(
            'id', t.id,
            'name', t.name,
            'phone', t.phone,
            'email', t.email,
            'status', t.status,
            'created_at', t.created_at,
            'total_orders', (
                SELECT COUNT(*) FROM orders WHERE restaurant_id = t.id
            ),
            'active_orders', (
                SELECT COUNT(*) FROM orders
                WHERE restaurant_id = t.id
                  AND status IN ('confirmed', 'preparing', 'ready',
                                 'out_for_delivery')
            ),
            'revenue', (
                SELECT COALESCE(SUM(total), 0) FROM orders
                WHERE restaurant_id = t.id
                  AND status IN ('delivered', 'completed')
            ),
            'wallet_balance', (
                SELECT COALESCE(balance, 0) FROM wallets
                WHERE owner_type = 'restaurant' AND owner_id = t.id
            )
        ) INTO v_profile
        FROM restaurants t WHERE t.id = p_entity_id;

    ELSE
        RAISE EXCEPTION 'Invalid entity type';
    END IF;

    IF v_profile IS NULL THEN
        RAISE EXCEPTION 'Not found';
    END IF;

    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_orders FROM (
        SELECT jsonb_build_object(
            'id', o.id,
            'order_number', o.order_number,
            'status', o.status,
            'total', o.total,
            'created_at', o.created_at
        ) AS x
        FROM orders o
        WHERE (p_entity_type = 'customer' AND o.customer_id = p_entity_id)
           OR (p_entity_type = 'rider' AND o.rider_id = p_entity_id)
           OR (p_entity_type = 'merchant' AND o.restaurant_id = p_entity_id)
        ORDER BY o.created_at DESC
        LIMIT 10
    ) s;

    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_conversations FROM (
        SELECT jsonb_build_object(
            'id', c.id,
            'reference', c.reference,
            'status', c.status,
            'subject', c.subject,
            'created_at', c.created_at
        ) AS x
        FROM support_conversations c
        WHERE c.requester_type = p_entity_type
          AND c.requester_id = p_entity_id
        ORDER BY c.created_at DESC
        LIMIT 10
    ) s;

    RETURN jsonb_build_object(
        'entity_type', p_entity_type,
        'profile', v_profile,
        'recent_orders', v_orders,
        'support_history', v_conversations
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. RIDER PAYOUT HISTORY + WORK STATISTICS
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_rider_payout_history(
    p_rider_id UUID,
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
    IF NOT EXISTS (SELECT 1 FROM riders WHERE id = p_rider_id) THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', p.id,
                'amount', p.amount,
                'status', p.status,
                'payment_method', p.payment_method,
                'rider_notes', p.rider_notes,
                'admin_notes', p.admin_notes,
                'created_at', p.created_at,
                'processed_at', p.processed_at
            ) ORDER BY p.created_at DESC
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM (
        SELECT * FROM payout_requests
        WHERE rider_id = p_rider_id
        ORDER BY created_at DESC
        LIMIT GREATEST(p_limit, 1)
    ) p;

    RETURN v_result;
END;
$$;

-- Days worked, per-day breakdown and streaks for the rider profile.
CREATE OR REPLACE FUNCTION get_rider_work_stats(
    p_rider_id UUID,
    p_days INT DEFAULT 30
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_rider riders%ROWTYPE;
    v_window INT := LEAST(GREATEST(COALESCE(p_days, 30), 1), 365);
    v_from TIMESTAMPTZ;
    v_days JSONB;
    v_days_worked INT := 0;
    v_deliveries INT := 0;
    v_earnings DECIMAL(14, 2) := 0;
    v_best_day DATE;
    v_best_count INT := 0;
    v_first_delivery TIMESTAMPTZ;
BEGIN
    SELECT * INTO v_rider FROM riders WHERE id = p_rider_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;

    v_from := NOW() - make_interval(days => v_window);

    -- Earnings live on order_financials, not on orders.
    WITH daily AS (
        SELECT
            (COALESCE(o.delivered_at, o.updated_at))::DATE AS day,
            COUNT(*) AS deliveries,
            COALESCE(SUM(f.driver_earnings), 0) AS earnings
        FROM orders o
        LEFT JOIN order_financials f ON f.order_id = o.id
        WHERE o.rider_id = p_rider_id
          AND o.status = 'delivered'
          AND COALESCE(o.delivered_at, o.updated_at) >= v_from
        GROUP BY 1
    )
    SELECT
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'day', d.day,
                    'deliveries', d.deliveries,
                    'earnings', d.earnings
                ) ORDER BY d.day DESC
            ),
            '[]'::jsonb
        ),
        COUNT(*),
        COALESCE(SUM(d.deliveries), 0),
        COALESCE(SUM(d.earnings), 0)
    INTO v_days, v_days_worked, v_deliveries, v_earnings
    FROM daily d;

    SELECT (COALESCE(o.delivered_at, o.updated_at))::DATE, COUNT(*)
    INTO v_best_day, v_best_count
    FROM orders o
    WHERE o.rider_id = p_rider_id AND o.status = 'delivered'
    GROUP BY 1
    ORDER BY 2 DESC, 1 DESC
    LIMIT 1;

    SELECT MIN(COALESCE(o.delivered_at, o.created_at)) INTO v_first_delivery
    FROM orders o
    WHERE o.rider_id = p_rider_id AND o.status = 'delivered';

    RETURN jsonb_build_object(
        'window_days', v_window,
        'days_worked', COALESCE(v_days_worked, 0),
        'deliveries', COALESCE(v_deliveries, 0),
        'earnings', COALESCE(v_earnings, 0),
        'avg_per_day', CASE
            WHEN COALESCE(v_days_worked, 0) = 0 THEN 0
            ELSE ROUND(v_deliveries::DECIMAL / v_days_worked, 2)
        END,
        'best_day', v_best_day,
        'best_day_deliveries', COALESCE(v_best_count, 0),
        'first_delivery_at', v_first_delivery,
        'member_since', v_rider.created_at,
        'open_reports', (
            SELECT COUNT(*) FROM order_reports
            WHERE rider_id = p_rider_id AND status = 'open'
        ),
        'daily', v_days
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. CUSTOMER ACCOUNT SUMMARY
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_customer_account_summary(p_customer_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_customer customers%ROWTYPE;
    v_favourite JSONB;
BEGIN
    -- Customers may only read their own summary; agents and admins any.
    IF NOT (is_platform_admin() OR is_support_agent())
       AND get_customer_id() IS DISTINCT FROM p_customer_id THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT * INTO v_customer FROM customers WHERE id = p_customer_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Customer not found';
    END IF;

    SELECT jsonb_build_object(
        'restaurant_id', o.restaurant_id,
        'restaurant_name', (
            SELECT name FROM restaurants WHERE id = o.restaurant_id
        ),
        'order_count', COUNT(*)
    ) INTO v_favourite
    FROM orders o
    WHERE o.customer_id = p_customer_id
      AND o.status IN ('delivered', 'completed')
    GROUP BY o.restaurant_id
    ORDER BY COUNT(*) DESC
    LIMIT 1;

    RETURN jsonb_build_object(
        'id', v_customer.id,
        'name', v_customer.display_name,
        'email', v_customer.email,
        'phone', v_customer.phone,
        'status', v_customer.status,
        'member_since', v_customer.created_at,
        'total_orders', (
            SELECT COUNT(*) FROM orders WHERE customer_id = p_customer_id
        ),
        'completed_orders', (
            SELECT COUNT(*) FROM orders
            WHERE customer_id = p_customer_id
              AND status IN ('delivered', 'completed')
        ),
        'cancelled_orders', (
            SELECT COUNT(*) FROM orders
            WHERE customer_id = p_customer_id
              AND status IN ('cancelled', 'rejected')
        ),
        'active_orders', (
            SELECT COUNT(*) FROM orders
            WHERE customer_id = p_customer_id
              AND status IN ('pending', 'confirmed', 'preparing', 'ready',
                             'out_for_delivery')
        ),
        'total_spend', (
            SELECT COALESCE(SUM(total), 0) FROM orders
            WHERE customer_id = p_customer_id
              AND status IN ('delivered', 'completed')
        ),
        'address_count', (
            SELECT COUNT(*) FROM customer_addresses
            WHERE customer_id = p_customer_id
        ),
        'support_conversations', (
            SELECT COUNT(*) FROM support_conversations
            WHERE requester_type = 'customer' AND requester_id = p_customer_id
        ),
        'favourite_restaurant', v_favourite
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- GRANTS
-- ---------------------------------------------------------------------------
-- Rider app runs anonymously, like the existing rider RPCs.
GRANT EXECUTE ON FUNCTION submit_order_report(
    UUID, UUID, TEXT, TEXT, TEXT, TEXT, DECIMAL, DECIMAL
) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_rider_order_reports(UUID, UUID, INT)
    TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_rider_payout_history(UUID, INT)
    TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_rider_work_stats(UUID, INT)
    TO anon, authenticated;

-- Agent / admin only.
GRANT EXECUTE ON FUNCTION get_order_reports_for_support(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION resolve_order_report(UUID, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION support_global_search(TEXT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION get_support_entity_profile(TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION get_customer_account_summary(UUID) TO authenticated;
