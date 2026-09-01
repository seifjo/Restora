-- ============================================================================
-- 046: Support console v2 — case taxonomy, agent workspace, message centre
-- ============================================================================
-- Adds the concepts a call-centre case console needs on top of the chat-first
-- schema in 034: a hierarchical FAQ taxonomy, case tiers, per-agent tags and
-- private notes, scheduled callbacks, reminders, an agent-facing message
-- centre, and saved searches.
--
-- Everything here is agent-facing. Requesters (customers, riders, merchants)
-- have no policy granting them access to any table in this file.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- FAQ taxonomy: a tree, walked by the console as
-- Business > Sub-business > Question type > ... > Question
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_faq_nodes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    parent_id UUID REFERENCES support_faq_nodes(id) ON DELETE CASCADE,
    key TEXT NOT NULL UNIQUE CHECK (char_length(key) > 0),
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    -- Depth from the root, 1-based. Denormalised so the console can render a
    -- breadcrumb without recursing for every row in a result table.
    level INT NOT NULL DEFAULT 1 CHECK (level BETWEEN 1 AND 6),
    applies_to TEXT NOT NULL DEFAULT 'any' CHECK (applies_to IN (
        'customer', 'rider', 'merchant', 'any'
    )),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_faq_nodes_parent
    ON support_faq_nodes(parent_id, sort_order);

-- ---------------------------------------------------------------------------
-- Case classification on the conversation itself
-- ---------------------------------------------------------------------------
ALTER TABLE support_conversations
    ADD COLUMN IF NOT EXISTS faq_node_id UUID
        REFERENCES support_faq_nodes(id) ON DELETE SET NULL;

-- Tier 1 is front-line. Escalating raises the tier, which is what the
-- "upgraded but not closed" work bucket keys off.
ALTER TABLE support_conversations
    ADD COLUMN IF NOT EXISTS tier INT NOT NULL DEFAULT 1
        CHECK (tier BETWEEN 1 AND 3);

ALTER TABLE support_conversations
    ADD COLUMN IF NOT EXISTS case_type TEXT;

CREATE INDEX IF NOT EXISTS idx_conversations_faq
    ON support_conversations(faq_node_id);
CREATE INDEX IF NOT EXISTS idx_conversations_tier
    ON support_conversations(tier) WHERE tier > 1;

-- ---------------------------------------------------------------------------
-- Per-agent tags and private notes
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_case_tags (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    agent_id UUID NOT NULL REFERENCES support_agents(id) ON DELETE CASCADE,
    tag TEXT NOT NULL CHECK (char_length(trim(tag)) > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (conversation_id, agent_id, tag)
);

CREATE INDEX IF NOT EXISTS idx_case_tags_agent
    ON support_case_tags(agent_id, tag);

-- One note per agent per case: this is a scratch annotation the agent keeps for
-- themselves, not the shared internal note in support_internal_notes.
CREATE TABLE IF NOT EXISTS support_case_notes (
    conversation_id UUID NOT NULL
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    agent_id UUID NOT NULL REFERENCES support_agents(id) ON DELETE CASCADE,
    note TEXT NOT NULL DEFAULT '',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (conversation_id, agent_id)
);

-- ---------------------------------------------------------------------------
-- Callbacks and reminders
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_callbacks (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    created_by_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    scheduled_for TIMESTAMPTZ NOT NULL,
    phone TEXT,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN (
        'pending', 'completed', 'missed', 'cancelled'
    )),
    result TEXT,
    completed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_callbacks_pending
    ON support_callbacks(agent_id, scheduled_for) WHERE status = 'pending';

CREATE TABLE IF NOT EXISTS support_reminders (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    created_by_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    remind_at TIMESTAMPTZ NOT NULL,
    body TEXT NOT NULL CHECK (char_length(trim(body)) > 0),
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN (
        'pending', 'done', 'cancelled'
    )),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_reminders_pending
    ON support_reminders(agent_id, remind_at) WHERE status = 'pending';

-- ---------------------------------------------------------------------------
-- Agent message centre
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_agent_messages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    agent_id UUID NOT NULL REFERENCES support_agents(id) ON DELETE CASCADE,
    channel TEXT NOT NULL CHECK (channel IN (
        'callback_appointment', 'system', 'sms', 'reminder', 'outbound_result'
    )),
    title TEXT NOT NULL CHECK (char_length(trim(title)) > 0),
    body TEXT,
    conversation_id UUID
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_agent_messages_unread
    ON support_agent_messages(agent_id, channel, created_at DESC)
    WHERE read_at IS NULL;

-- ---------------------------------------------------------------------------
-- Saved searches
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_saved_searches (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    agent_id UUID NOT NULL REFERENCES support_agents(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(trim(name)) > 0),
    filters JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (agent_id, name)
);

-- ============================================================================
-- Row level security
-- ============================================================================
ALTER TABLE support_faq_nodes ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_case_tags ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_case_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_callbacks ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_reminders ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_agent_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_saved_searches ENABLE ROW LEVEL SECURITY;

-- The taxonomy is reference data every agent reads; only managers change it.
DROP POLICY IF EXISTS "Agents read faq nodes" ON support_faq_nodes;
CREATE POLICY "Agents read faq nodes"
    ON support_faq_nodes FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Managers write faq nodes" ON support_faq_nodes;
CREATE POLICY "Managers write faq nodes"
    ON support_faq_nodes FOR ALL
    USING (is_support_manager() OR is_platform_admin())
    WITH CHECK (is_support_manager() OR is_platform_admin());

-- Tags, notes and saved searches belong to the agent who made them. A
-- supervisor can read them for coaching but cannot write in someone's name.
DROP POLICY IF EXISTS "Agents manage own tags" ON support_case_tags;
CREATE POLICY "Agents manage own tags"
    ON support_case_tags FOR ALL
    USING (agent_id = get_support_agent_id())
    WITH CHECK (agent_id = get_support_agent_id());

DROP POLICY IF EXISTS "Supervisors read tags" ON support_case_tags;
CREATE POLICY "Supervisors read tags"
    ON support_case_tags FOR SELECT
    USING (is_support_supervisor() OR is_platform_admin());

DROP POLICY IF EXISTS "Agents manage own case notes" ON support_case_notes;
CREATE POLICY "Agents manage own case notes"
    ON support_case_notes FOR ALL
    USING (agent_id = get_support_agent_id())
    WITH CHECK (agent_id = get_support_agent_id());

DROP POLICY IF EXISTS "Supervisors read case notes" ON support_case_notes;
CREATE POLICY "Supervisors read case notes"
    ON support_case_notes FOR SELECT
    USING (is_support_supervisor() OR is_platform_admin());

DROP POLICY IF EXISTS "Agents manage own saved searches" ON support_saved_searches;
CREATE POLICY "Agents manage own saved searches"
    ON support_saved_searches FOR ALL
    USING (agent_id = get_support_agent_id())
    WITH CHECK (agent_id = get_support_agent_id());

-- Callbacks and reminders are team workload: any agent reads them, supervisors
-- reassign them, and the RPCs below are the supported way to change state.
DROP POLICY IF EXISTS "Agents read callbacks" ON support_callbacks;
CREATE POLICY "Agents read callbacks"
    ON support_callbacks FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Agents read reminders" ON support_reminders;
CREATE POLICY "Agents read reminders"
    ON support_reminders FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Agents read own messages" ON support_agent_messages;
CREATE POLICY "Agents read own messages"
    ON support_agent_messages FOR SELECT
    USING (agent_id = get_support_agent_id() OR is_platform_admin());

DROP POLICY IF EXISTS "Agents update own messages" ON support_agent_messages;
CREATE POLICY "Agents update own messages"
    ON support_agent_messages FOR UPDATE
    USING (agent_id = get_support_agent_id());

-- ============================================================================
-- Seed taxonomy
-- ============================================================================
-- Three levels, matching how the console renders a case: the business line,
-- the area of the order lifecycle, and the specific complaint.
DO $$
DECLARE
    v_root UUID;
    v_sub UUID;
BEGIN
    IF EXISTS (SELECT 1 FROM support_faq_nodes) THEN
        RETURN;
    END IF;

    -- ---------------- Customer ----------------
    INSERT INTO support_faq_nodes (key, name, level, applies_to, sort_order)
    VALUES ('customer_order_issue', 'Order-related issue', 1, 'customer', 10)
    RETURNING id INTO v_root;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES (v_root, 'cust_delivery', 'Order delivery', 2, 'customer', 10)
    RETURNING id INTO v_sub;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES
        (v_sub, 'cust_late', 'Late delivery or not delivered on time', 3,
            'customer', 10),
        (v_sub, 'cust_never_arrived', 'Order never arrived', 3, 'customer', 20),
        (v_sub, 'cust_faster', 'In a hurry to get the order', 3, 'customer', 30),
        (v_sub, 'cust_wrong_address', 'Delivered to the wrong address', 3,
            'customer', 40);

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES (v_root, 'cust_food_quality', 'Food quality issue', 2, 'customer', 20)
    RETURNING id INTO v_sub;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES
        (v_sub, 'cust_bad_taste', 'Poor-tasting food', 3, 'customer', 10),
        (v_sub, 'cust_cold_food', 'Food arrived cold', 3, 'customer', 20),
        (v_sub, 'cust_missing_items', 'Missing items', 3, 'customer', 30),
        (v_sub, 'cust_wrong_items', 'Wrong items delivered', 3, 'customer', 40);

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES (v_root, 'cust_payment', 'Payment and refunds', 2, 'customer', 30)
    RETURNING id INTO v_sub;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES
        (v_sub, 'cust_charged_twice', 'Charged more than once', 3,
            'customer', 10),
        (v_sub, 'cust_refund_missing', 'Refund not received', 3, 'customer', 20),
        (v_sub, 'cust_card_declined', 'Card was declined', 3, 'customer', 30),
        (v_sub, 'cust_voucher', 'Voucher or coupon did not apply', 3,
            'customer', 40);

    -- ---------------- Merchant ----------------
    INSERT INTO support_faq_nodes (key, name, level, applies_to, sort_order)
    VALUES ('merchant_issue', 'Merchant issue', 1, 'merchant', 20)
    RETURNING id INTO v_root;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES (v_root, 'mer_pickup', 'Order pick-up', 2, 'merchant', 10)
    RETURNING id INTO v_sub;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES
        (v_sub, 'mer_courier_slow', 'Courier pick-up is too slow', 3,
            'merchant', 10),
        (v_sub, 'mer_no_courier', 'No courier assigned', 3, 'merchant', 20);

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES (v_root, 'mer_operations', 'Store operations', 2, 'merchant', 20)
    RETURNING id INTO v_sub;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES
        (v_sub, 'mer_menu', 'Menu or price correction', 3, 'merchant', 10),
        (v_sub, 'mer_open_hours', 'Opening hours are wrong', 3, 'merchant', 20),
        (v_sub, 'mer_payout', 'Payout or settlement question', 3,
            'merchant', 30);

    -- ---------------- Rider ----------------
    INSERT INTO support_faq_nodes (key, name, level, applies_to, sort_order)
    VALUES ('rider_issue', 'Courier issue', 1, 'rider', 30)
    RETURNING id INTO v_root;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES (v_root, 'rid_delivery', 'On delivery', 2, 'rider', 10)
    RETURNING id INTO v_sub;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES
        (v_sub, 'rid_cannot_reach', 'Cannot reach the customer', 3, 'rider', 10),
        (v_sub, 'rid_store_closed', 'Store is closed', 3, 'rider', 20),
        (v_sub, 'rid_order_not_ready', 'Order is not ready', 3, 'rider', 30),
        (v_sub, 'rid_accident', 'Accident or vehicle problem', 3, 'rider', 40);

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES (v_root, 'rid_earnings', 'Earnings and wallet', 2, 'rider', 20)
    RETURNING id INTO v_sub;

    INSERT INTO support_faq_nodes
        (parent_id, key, name, level, applies_to, sort_order)
    VALUES
        (v_sub, 'rid_missing_earning', 'Missing delivery earnings', 3,
            'rider', 10),
        (v_sub, 'rid_payout_delay', 'Payout is delayed', 3, 'rider', 20);
END $$;

-- ============================================================================
-- Read helpers
-- ============================================================================
CREATE OR REPLACE FUNCTION get_support_faq_tree()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_rows JSONB;
BEGIN
    IF get_support_agent_id() IS NULL AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT id, parent_id, key, name, level, applies_to, sort_order
        FROM support_faq_nodes
        WHERE is_active
        ORDER BY level, sort_order, name
    ) t;

    RETURN v_rows;
END;
$$;

GRANT EXECUTE ON FUNCTION get_support_faq_tree() TO authenticated;

-- Breadcrumb for one node, root first, as a JSON array of names. Used for the
-- multi-line FAQ cell in every result table.
CREATE OR REPLACE FUNCTION support_faq_path(p_node_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    WITH RECURSIVE up AS (
        SELECT id, parent_id, name, level
        FROM support_faq_nodes WHERE id = p_node_id
        UNION ALL
        SELECT n.id, n.parent_id, n.name, n.level
        FROM support_faq_nodes n
        JOIN up ON up.parent_id = n.id
    )
    SELECT COALESCE(jsonb_agg(name ORDER BY level), '[]'::jsonb) FROM up;
$$;


-- ============================================================================
-- Shared enriched case row
-- ============================================================================
-- Case Search and My Case show the same columns, so both read this. Countdown
-- columns are computed here rather than in the client: an agent's clock may be
-- wrong, and every table sorts on these values.
--
-- CREATE OR REPLACE cannot change the OUT columns of a TABLE function, so any
-- re-run (or a partial apply from an earlier attempt) must drop dependents
-- first. Migration 047 repeats this pattern when it extends the row shape.
DROP FUNCTION IF EXISTS list_support_cases(
    TEXT, UUID, TEXT, TEXT, UUID, UUID, TEXT, INT, TEXT, TEXT, TEXT,
    TIMESTAMPTZ, TIMESTAMPTZ, INT, INT);
DROP FUNCTION IF EXISTS list_my_support_cases(TEXT, TEXT, TEXT, INT, INT);
DROP FUNCTION IF EXISTS get_my_case_counts();
DROP FUNCTION IF EXISTS support_case_rows(UUID);

CREATE FUNCTION support_case_rows(p_agent_id UUID)
RETURNS TABLE (
    id UUID,
    reference TEXT,
    requester_type TEXT,
    requester_id UUID,
    requester_name TEXT,
    requester_phone TEXT,
    status TEXT,
    priority TEXT,
    tier INT,
    case_type TEXT,
    subject TEXT,
    queue_id UUID,
    queue_name TEXT,
    assigned_agent_id UUID,
    owner_name TEXT,
    faq_node_id UUID,
    faq_path JSONB,
    order_id UUID,
    order_reference TEXT,
    order_number INT,
    order_status TEXT,
    restaurant_name TEXT,
    created_at TIMESTAMPTZ,
    last_message_at TIMESTAMPTZ,
    unread_for_agent INT,
    resolved_at TIMESTAMPTZ,
    closed_at TIMESTAMPTZ,
    sla_first_response_due_at TIMESTAMPTZ,
    sla_resolution_due_at TIMESTAMPTZ,
    sla_resolution_breached BOOLEAN,
    visit_minutes_left INT,
    processing_minutes_left INT,
    urgency_minutes INT,
    callback_id UUID,
    callback_at TIMESTAMPTZ,
    callback_minutes_left INT,
    reminder_at TIMESTAMPTZ,
    my_tags JSONB,
    my_note TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $fn$
    SELECT
        c.id,
        c.reference,
        c.requester_type,
        c.requester_id,
        COALESCE(cu.display_name, ri.name, re.name) AS requester_name,
        COALESCE(cu.phone, ri.phone, re.phone) AS requester_phone,
        c.status,
        c.priority,
        c.tier,
        c.case_type,
        c.subject,
        c.queue_id,
        q.name AS queue_name,
        c.assigned_agent_id,
        ag.display_name AS owner_name,
        c.faq_node_id,
        support_faq_path(c.faq_node_id) AS faq_path,
        c.order_id,
        o.order_reference,
        o.order_number,
        o.status AS order_status,
        rest.name AS restaurant_name,
        c.created_at,
        c.last_message_at,
        c.unread_for_agent,
        c.resolved_at,
        c.closed_at,
        c.sla_first_response_due_at,
        c.sla_resolution_due_at,
        c.sla_resolution_breached,
        CASE WHEN c.first_response_at IS NOT NULL
                  OR c.sla_first_response_due_at IS NULL THEN NULL
             ELSE FLOOR(
                 EXTRACT(EPOCH FROM (c.sla_first_response_due_at - NOW())) / 60
             )::INT
        END AS visit_minutes_left,
        CASE WHEN c.status IN ('resolved', 'closed')
                  OR c.sla_resolution_due_at IS NULL THEN NULL
             ELSE FLOOR(
                 EXTRACT(EPOCH FROM (c.sla_resolution_due_at - NOW())) / 60
             )::INT
        END AS processing_minutes_left,
        FLOOR(EXTRACT(EPOCH FROM (NOW() - c.created_at)) / 60)::INT
            AS urgency_minutes,
        cb.id AS callback_id,
        cb.scheduled_for AS callback_at,
        CASE WHEN cb.scheduled_for IS NULL THEN NULL
             ELSE FLOOR(
                 EXTRACT(EPOCH FROM (cb.scheduled_for - NOW())) / 60
             )::INT
        END AS callback_minutes_left,
        rm.remind_at AS reminder_at,
        COALESCE((
            SELECT jsonb_agg(t.tag ORDER BY t.created_at)
            FROM support_case_tags t
            WHERE t.conversation_id = c.id AND t.agent_id = p_agent_id
        ), '[]'::jsonb) AS my_tags,
        (
            SELECT n.note FROM support_case_notes n
            WHERE n.conversation_id = c.id AND n.agent_id = p_agent_id
        ) AS my_note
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
    LEFT JOIN restaurants rest ON rest.id = c.restaurant_id
    -- Only the next pending callback and reminder matter to a work list.
    LEFT JOIN LATERAL (
        SELECT x.id, x.scheduled_for FROM support_callbacks x
        WHERE x.conversation_id = c.id AND x.status = 'pending'
        ORDER BY x.scheduled_for LIMIT 1
    ) cb ON TRUE
    LEFT JOIN LATERAL (
        SELECT x.remind_at FROM support_reminders x
        WHERE x.conversation_id = c.id AND x.status = 'pending'
        ORDER BY x.remind_at LIMIT 1
    ) rm ON TRUE;
$fn$;

-- Internal only. It deliberately returns every case so the RPCs above can
-- apply their own visibility rules, so no client may call it directly.
REVOKE ALL ON FUNCTION support_case_rows(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION support_faq_path(UUID) FROM PUBLIC, anon;

-- ============================================================================
-- Case search
-- ============================================================================
CREATE OR REPLACE FUNCTION list_support_cases(
    p_search TEXT DEFAULT NULL,
    p_faq_node_id UUID DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_requester_type TEXT DEFAULT NULL,
    p_owner_agent_id UUID DEFAULT NULL,
    p_queue_id UUID DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_tier INT DEFAULT NULL,
    p_phone TEXT DEFAULT NULL,
    p_case_reference TEXT DEFAULT NULL,
    p_order_reference TEXT DEFAULT NULL,
    p_from TIMESTAMPTZ DEFAULT NULL,
    p_to TIMESTAMPTZ DEFAULT NULL,
    p_limit INT DEFAULT 40,
    p_offset INT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_search TEXT := NULLIF(trim(COALESCE(p_search, '')), '');
    v_phone TEXT := NULLIF(trim(COALESCE(p_phone, '')), '');
    v_case TEXT := NULLIF(trim(COALESCE(p_case_reference, '')), '');
    v_order TEXT := NULLIF(trim(COALESCE(p_order_reference, '')), '');
    v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 40), 1), 200);
    v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
    v_rows JSONB;
    v_total INT;
BEGIN
    IF v_agent_id IS NULL AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    -- Selecting a parent FAQ node is understood as "this and everything under
    -- it", so choosing a business line returns the whole line.
    DROP TABLE IF EXISTS pg_temp._faq_scope;
    CREATE TEMP TABLE _faq_scope (id UUID) ON COMMIT DROP;
    IF p_faq_node_id IS NOT NULL THEN
        INSERT INTO _faq_scope (id)
        WITH RECURSIVE down AS (
            SELECT n.id FROM support_faq_nodes n WHERE n.id = p_faq_node_id
            UNION ALL
            SELECT n.id FROM support_faq_nodes n
            JOIN down d ON n.parent_id = d.id
        )
        SELECT d.id FROM down d;
    END IF;

    DROP TABLE IF EXISTS pg_temp._case_page;
    CREATE TEMP TABLE _case_page ON COMMIT DROP AS
    SELECT r.*
    FROM support_case_rows(v_agent_id) r
    WHERE (p_status IS NULL OR r.status = p_status)
      AND (p_requester_type IS NULL OR r.requester_type = p_requester_type)
      AND (p_owner_agent_id IS NULL OR r.assigned_agent_id = p_owner_agent_id)
      AND (p_queue_id IS NULL OR r.queue_id = p_queue_id)
      AND (p_priority IS NULL OR r.priority = p_priority)
      AND (p_tier IS NULL OR r.tier = p_tier)
      AND (p_from IS NULL OR r.created_at >= p_from)
      AND (p_to IS NULL OR r.created_at <= p_to)
      AND (v_case IS NULL OR r.reference ILIKE '%' || v_case || '%')
      AND (
          v_order IS NULL
          OR r.order_reference ILIKE '%' || v_order || '%'
          OR r.order_number::TEXT = v_order
      )
      AND (v_phone IS NULL OR r.requester_phone ILIKE '%' || v_phone || '%')
      AND (
          p_faq_node_id IS NULL
          OR r.faq_node_id IN (SELECT s.id FROM _faq_scope s)
      )
      AND (
          is_support_supervisor()
          OR is_platform_admin()
          OR r.assigned_agent_id = v_agent_id
          OR r.assigned_agent_id IS NULL
          OR EXISTS (
              SELECT 1 FROM support_agent_queues aq
              WHERE aq.agent_id = v_agent_id AND aq.queue_id = r.queue_id
          )
      )
      AND (
          v_search IS NULL
          OR r.reference ILIKE '%' || v_search || '%'
          OR r.subject ILIKE '%' || v_search || '%'
          OR r.requester_name ILIKE '%' || v_search || '%'
          OR r.requester_phone ILIKE '%' || v_search || '%'
          OR r.order_reference ILIKE '%' || v_search || '%'
      );

    SELECT COUNT(*) INTO v_total FROM _case_page;

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT * FROM _case_page
        ORDER BY created_at DESC
        LIMIT v_limit OFFSET v_offset
    ) t;

    RETURN jsonb_build_object('total', v_total, 'rows', v_rows);
END;
$$;

GRANT EXECUTE ON FUNCTION list_support_cases(
    TEXT, UUID, TEXT, TEXT, UUID, UUID, TEXT, INT, TEXT, TEXT, TEXT,
    TIMESTAMPTZ, TIMESTAMPTZ, INT, INT) TO authenticated;

-- ============================================================================
-- My Case: the agent's own work, split into buckets
-- ============================================================================
-- Buckets, matching the tabs in the console:
--   unsolved  open cases assigned to me
--   upgraded  escalated above tier 1 and not yet closed
--   timeout   past an SLA deadline
--   callback  has a pending callback appointment
--   reminded  has a pending reminder
--   updated   the requester has replied and I have not read it
--   all       everything ever assigned to me
CREATE OR REPLACE FUNCTION list_my_support_cases(
    p_bucket TEXT DEFAULT 'unsolved',
    p_status TEXT DEFAULT NULL,
    p_tag TEXT DEFAULT NULL,
    p_limit INT DEFAULT 40,
    p_offset INT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_bucket TEXT := COALESCE(NULLIF(trim(p_bucket), ''), 'unsolved');
    v_tag TEXT := NULLIF(trim(COALESCE(p_tag, '')), '');
    v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 40), 1), 200);
    v_offset INT := GREATEST(COALESCE(p_offset, 0), 0);
    v_rows JSONB;
    v_total INT;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    DROP TABLE IF EXISTS pg_temp._my_page;
    CREATE TEMP TABLE _my_page ON COMMIT DROP AS
    SELECT r.*
    FROM support_case_rows(v_agent_id) r
    WHERE r.assigned_agent_id = v_agent_id
      AND (p_status IS NULL OR r.status = p_status)
      AND (v_tag IS NULL OR r.my_tags ? v_tag)
      AND CASE v_bucket
          WHEN 'unsolved' THEN
              r.status IN ('new', 'waiting', 'active', 'pending')
          WHEN 'upgraded' THEN r.tier > 1 AND r.status <> 'closed'
          WHEN 'timeout' THEN
              r.status NOT IN ('resolved', 'closed')
              AND (
                  COALESCE(r.visit_minutes_left, 1) < 0
                  OR COALESCE(r.processing_minutes_left, 1) < 0
                  OR r.sla_resolution_breached
              )
          WHEN 'callback' THEN r.callback_at IS NOT NULL
          WHEN 'reminded' THEN r.reminder_at IS NOT NULL
          WHEN 'updated' THEN r.unread_for_agent > 0
          ELSE TRUE
      END;

    SELECT COUNT(*) INTO v_total FROM _my_page;

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT * FROM _my_page
        ORDER BY
            COALESCE(processing_minutes_left, visit_minutes_left, 999999),
            created_at DESC
        LIMIT v_limit OFFSET v_offset
    ) t;

    RETURN jsonb_build_object('total', v_total, 'rows', v_rows);
END;
$$;

GRANT EXECUTE ON FUNCTION list_my_support_cases(TEXT, TEXT, TEXT, INT, INT)
    TO authenticated;

-- Counts for the bucket tab labels, in one round trip.
CREATE OR REPLACE FUNCTION get_my_case_counts()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_out JSONB;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT jsonb_build_object(
        'unsolved', COUNT(*) FILTER (
            WHERE r.status IN ('new', 'waiting', 'active', 'pending')
        ),
        'upgraded', COUNT(*) FILTER (WHERE r.tier > 1 AND r.status <> 'closed'),
        'timeout', COUNT(*) FILTER (
            WHERE r.status NOT IN ('resolved', 'closed')
              AND (
                  COALESCE(r.visit_minutes_left, 1) < 0
                  OR COALESCE(r.processing_minutes_left, 1) < 0
                  OR r.sla_resolution_breached
              )
        ),
        'callback', COUNT(*) FILTER (WHERE r.callback_at IS NOT NULL),
        'reminded', COUNT(*) FILTER (WHERE r.reminder_at IS NOT NULL),
        'updated', COUNT(*) FILTER (WHERE r.unread_for_agent > 0),
        'all', COUNT(*)
    ) INTO v_out
    FROM support_case_rows(v_agent_id) r
    WHERE r.assigned_agent_id = v_agent_id;

    RETURN v_out;
END;
$$;

GRANT EXECUTE ON FUNCTION get_my_case_counts() TO authenticated;

-- ============================================================================
-- Tags, notes and classification
-- ============================================================================
CREATE OR REPLACE FUNCTION add_case_tag(
    p_conversation_id UUID,
    p_tag TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_tag TEXT := NULLIF(trim(p_tag), '');
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF v_tag IS NULL THEN
        RAISE EXCEPTION 'Tag cannot be empty';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized for this case';
    END IF;

    INSERT INTO support_case_tags (conversation_id, agent_id, tag)
    VALUES (p_conversation_id, v_agent_id, v_tag)
    ON CONFLICT (conversation_id, agent_id, tag) DO NOTHING;
END;
$$;

CREATE OR REPLACE FUNCTION remove_case_tag(
    p_conversation_id UUID,
    p_tag TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    DELETE FROM support_case_tags
    WHERE conversation_id = p_conversation_id
      AND agent_id = v_agent_id
      AND tag = p_tag;
END;
$$;

CREATE OR REPLACE FUNCTION upsert_case_note(
    p_conversation_id UUID,
    p_note TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized for this case';
    END IF;

    INSERT INTO support_case_notes (conversation_id, agent_id, note)
    VALUES (p_conversation_id, v_agent_id, COALESCE(p_note, ''))
    ON CONFLICT (conversation_id, agent_id)
    DO UPDATE SET note = COALESCE(p_note, ''), updated_at = NOW();
END;
$$;

-- Filing a case against a leaf of the taxonomy. The denormalised case_type is
-- what result tables show without walking the tree per row.
CREATE OR REPLACE FUNCTION set_case_faq_node(
    p_conversation_id UUID,
    p_faq_node_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_root TEXT;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized for this case';
    END IF;

    SELECT (support_faq_path(p_faq_node_id) ->> 0) INTO v_root;

    UPDATE support_conversations
    SET faq_node_id = p_faq_node_id,
        case_type = v_root,
        updated_at = NOW()
    WHERE id = p_conversation_id;

    PERFORM log_support_action(
        'agent', v_agent_id, NULL,
        'case_classified', 'conversation', p_conversation_id,
        jsonb_build_object('faq_node_id', p_faq_node_id)
    );
END;
$$;

GRANT EXECUTE ON FUNCTION add_case_tag(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION remove_case_tag(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION upsert_case_note(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION set_case_faq_node(UUID, UUID) TO authenticated;

-- ============================================================================
-- Callbacks and reminders
-- ============================================================================
CREATE OR REPLACE FUNCTION schedule_support_callback(
    p_conversation_id UUID,
    p_scheduled_for TIMESTAMPTZ,
    p_phone TEXT DEFAULT NULL,
    p_agent_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_owner UUID;
    v_id UUID;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized for this case';
    END IF;
    IF p_scheduled_for IS NULL THEN
        RAISE EXCEPTION 'A callback needs a time';
    END IF;

    -- Only a supervisor can put a callback on someone else's list.
    v_owner := COALESCE(p_agent_id, v_agent_id);
    IF v_owner <> v_agent_id
       AND NOT (is_support_supervisor() OR is_platform_admin()) THEN
        RAISE EXCEPTION 'Only a supervisor can assign a callback';
    END IF;

    INSERT INTO support_callbacks (
        conversation_id, agent_id, created_by_agent_id, scheduled_for, phone
    ) VALUES (
        p_conversation_id, v_owner, v_agent_id, p_scheduled_for,
        NULLIF(trim(COALESCE(p_phone, '')), '')
    )
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION complete_support_callback(
    p_callback_id UUID,
    p_status TEXT DEFAULT 'completed',
    p_result TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF p_status NOT IN ('completed', 'missed', 'cancelled') THEN
        RAISE EXCEPTION 'Invalid callback status %', p_status;
    END IF;

    UPDATE support_callbacks
    SET status = p_status,
        result = p_result,
        completed_at = NOW()
    WHERE id = p_callback_id
      AND status = 'pending'
      AND (
          agent_id = v_agent_id
          OR is_support_supervisor()
          OR is_platform_admin()
      );

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Callback not found or already closed';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION create_support_reminder(
    p_conversation_id UUID,
    p_remind_at TIMESTAMPTZ,
    p_body TEXT,
    p_agent_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_owner UUID;
    v_id UUID;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF NOT can_access_support_conversation(p_conversation_id) THEN
        RAISE EXCEPTION 'Not authorized for this case';
    END IF;
    IF NULLIF(trim(COALESCE(p_body, '')), '') IS NULL THEN
        RAISE EXCEPTION 'A reminder needs a note';
    END IF;

    v_owner := COALESCE(p_agent_id, v_agent_id);
    IF v_owner <> v_agent_id
       AND NOT (is_support_supervisor() OR is_platform_admin()) THEN
        RAISE EXCEPTION 'Only a supervisor can assign a reminder';
    END IF;

    INSERT INTO support_reminders (
        conversation_id, agent_id, created_by_agent_id, remind_at, body
    ) VALUES (
        p_conversation_id, v_owner, v_agent_id, p_remind_at, trim(p_body)
    )
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION resolve_support_reminder(p_reminder_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    UPDATE support_reminders
    SET status = 'done'
    WHERE id = p_reminder_id
      AND (
          agent_id = v_agent_id
          OR is_support_supervisor()
          OR is_platform_admin()
      );
END;
$$;

GRANT EXECUTE ON FUNCTION schedule_support_callback(
    UUID, TIMESTAMPTZ, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION complete_support_callback(UUID, TEXT, TEXT)
    TO authenticated;
GRANT EXECUTE ON FUNCTION create_support_reminder(
    UUID, TIMESTAMPTZ, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION resolve_support_reminder(UUID) TO authenticated;

-- ============================================================================
-- Message centre
-- ============================================================================
CREATE OR REPLACE FUNCTION list_agent_messages(
    p_channel TEXT DEFAULT NULL,
    p_case_reference TEXT DEFAULT NULL,
    p_unread_only BOOLEAN DEFAULT FALSE,
    p_limit INT DEFAULT 50
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_ref TEXT := NULLIF(trim(COALESCE(p_case_reference, '')), '');
    v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
    v_rows JSONB;
    v_counts JSONB;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT m.id, m.channel, m.title, m.body, m.conversation_id,
               m.read_at, m.created_at,
               c.reference AS case_reference
        FROM support_agent_messages m
        LEFT JOIN support_conversations c ON c.id = m.conversation_id
        WHERE m.agent_id = v_agent_id
          AND (p_channel IS NULL OR m.channel = p_channel)
          AND (NOT p_unread_only OR m.read_at IS NULL)
          AND (v_ref IS NULL OR c.reference ILIKE '%' || v_ref || '%')
        ORDER BY m.created_at DESC
        LIMIT v_limit
    ) t;

    -- Unread per channel drives the numbers on the sub-tabs.
    SELECT COALESCE(jsonb_object_agg(channel, n), '{}'::jsonb)
    INTO v_counts
    FROM (
        SELECT m.channel, COUNT(*) AS n
        FROM support_agent_messages m
        WHERE m.agent_id = v_agent_id AND m.read_at IS NULL
        GROUP BY m.channel
    ) s;

    RETURN jsonb_build_object('rows', v_rows, 'unread', v_counts);
END;
$$;

CREATE OR REPLACE FUNCTION mark_agent_messages_read(p_ids UUID[])
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    UPDATE support_agent_messages
    SET read_at = NOW()
    WHERE agent_id = v_agent_id
      AND read_at IS NULL
      AND (p_ids IS NULL OR id = ANY(p_ids));
END;
$$;

GRANT EXECUTE ON FUNCTION list_agent_messages(TEXT, TEXT, BOOLEAN, INT)
    TO authenticated;
GRANT EXECUTE ON FUNCTION mark_agent_messages_read(UUID[]) TO authenticated;

-- ============================================================================
-- Saved searches
-- ============================================================================
CREATE OR REPLACE FUNCTION save_support_search(
    p_name TEXT,
    p_filters JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_id UUID;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;
    IF NULLIF(trim(COALESCE(p_name, '')), '') IS NULL THEN
        RAISE EXCEPTION 'Name the search first';
    END IF;

    INSERT INTO support_saved_searches (agent_id, name, filters)
    VALUES (v_agent_id, trim(p_name), COALESCE(p_filters, '{}'::jsonb))
    ON CONFLICT (agent_id, name)
    DO UPDATE SET filters = COALESCE(p_filters, '{}'::jsonb)
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION list_support_searches()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_agent_id UUID := get_support_agent_id();
    v_rows JSONB;
BEGIN
    IF v_agent_id IS NULL THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT id, name, filters, created_at
        FROM support_saved_searches
        WHERE agent_id = v_agent_id
        ORDER BY created_at
    ) t;

    RETURN v_rows;
END;
$$;

CREATE OR REPLACE FUNCTION delete_support_search(p_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    DELETE FROM support_saved_searches
    WHERE id = p_id AND agent_id = get_support_agent_id();
END;
$$;

GRANT EXECUTE ON FUNCTION save_support_search(TEXT, JSONB) TO authenticated;
GRANT EXECUTE ON FUNCTION list_support_searches() TO authenticated;
GRANT EXECUTE ON FUNCTION delete_support_search(UUID) TO authenticated;

-- ============================================================================
-- The message centre fills itself
-- ============================================================================
-- Without these the console would need a poller to notice new work.
CREATE OR REPLACE FUNCTION notify_agent_of_callback()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_ref TEXT;
BEGIN
    IF NEW.agent_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT reference INTO v_ref
    FROM support_conversations WHERE id = NEW.conversation_id;

    INSERT INTO support_agent_messages (
        agent_id, channel, title, body, conversation_id
    ) VALUES (
        NEW.agent_id, 'callback_appointment',
        'Callback scheduled for case ' || COALESCE(v_ref, ''),
        'Due ' || to_char(NEW.scheduled_for, 'YYYY-MM-DD HH24:MI'),
        NEW.conversation_id
    );

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_callback_message ON support_callbacks;
CREATE TRIGGER trg_callback_message
    AFTER INSERT ON support_callbacks
    FOR EACH ROW EXECUTE FUNCTION notify_agent_of_callback();

CREATE OR REPLACE FUNCTION notify_agent_of_reminder()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_ref TEXT;
BEGIN
    IF NEW.agent_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT reference INTO v_ref
    FROM support_conversations WHERE id = NEW.conversation_id;

    INSERT INTO support_agent_messages (
        agent_id, channel, title, body, conversation_id
    ) VALUES (
        NEW.agent_id, 'reminder',
        'Reminder on case ' || COALESCE(v_ref, ''),
        NEW.body,
        NEW.conversation_id
    );

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_reminder_message ON support_reminders;
CREATE TRIGGER trg_reminder_message
    AFTER INSERT ON support_reminders
    FOR EACH ROW EXECUTE FUNCTION notify_agent_of_reminder();

-- An escalation raises the tier, which is what the Upgraded bucket reads, and
-- tells the receiving agent through the message centre.
CREATE OR REPLACE FUNCTION on_support_escalation()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_ref TEXT;
BEGIN
    IF NEW.conversation_id IS NULL THEN
        RETURN NEW;
    END IF;

    UPDATE support_conversations
    SET tier = LEAST(tier + 1, 3), updated_at = NOW()
    WHERE id = NEW.conversation_id
    RETURNING reference INTO v_ref;

    IF NEW.to_agent_id IS NOT NULL THEN
        INSERT INTO support_agent_messages (
            agent_id, channel, title, body, conversation_id
        ) VALUES (
            NEW.to_agent_id, 'system',
            'Case ' || COALESCE(v_ref, '') || ' escalated to you',
            NEW.reason,
            NEW.conversation_id
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_escalation_tier ON support_escalations;
CREATE TRIGGER trg_escalation_tier
    AFTER INSERT ON support_escalations
    FOR EACH ROW EXECUTE FUNCTION on_support_escalation();

