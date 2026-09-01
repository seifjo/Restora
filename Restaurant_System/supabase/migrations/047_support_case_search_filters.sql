-- ============================================================================
-- 047: Wider case search
-- ============================================================================
-- Adds the filters agents actually reach for that 046 did not cover: merchant,
-- assignment state, SLA breach, callback presence, own tags, unclassified
-- cases, requester email, unread, and a last-updated window.
--
-- Requires 046. Both functions are dropped rather than replaced because their
-- signatures change.
-- Drop every overload we have ever shipped so re-runs and partial applies
-- do not hit "already exists" or "cannot change return type".
DROP FUNCTION IF EXISTS list_support_cases(
    TEXT, UUID, TEXT, TEXT, UUID, UUID, TEXT, INT, TEXT, TEXT, TEXT,
    TIMESTAMPTZ, TIMESTAMPTZ, UUID, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN,
    BOOLEAN, BOOLEAN, TIMESTAMPTZ, TIMESTAMPTZ, TEXT, INT, INT);

DROP FUNCTION IF EXISTS list_support_cases(
    TEXT, UUID, TEXT, TEXT, UUID, UUID, TEXT, INT, TEXT, TEXT, TEXT,
    TIMESTAMPTZ, TIMESTAMPTZ, INT, INT);

DROP FUNCTION IF EXISTS list_my_support_cases(TEXT, TEXT, TEXT, INT, INT);
DROP FUNCTION IF EXISTS get_my_case_counts();
DROP FUNCTION IF EXISTS support_case_rows(UUID);

-- ---------------------------------------------------------------------------
-- Shared enriched case row, now carrying merchant, email and updated_at
-- ---------------------------------------------------------------------------
CREATE FUNCTION support_case_rows(p_agent_id UUID)
RETURNS TABLE (
    id UUID,
    reference TEXT,
    requester_type TEXT,
    requester_id UUID,
    requester_name TEXT,
    requester_phone TEXT,
    requester_email TEXT,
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
    restaurant_id UUID,
    restaurant_name TEXT,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    last_message_at TIMESTAMPTZ,
    unread_for_agent INT,
    resolved_at TIMESTAMPTZ,
    closed_at TIMESTAMPTZ,
    sla_first_response_due_at TIMESTAMPTZ,
    sla_resolution_due_at TIMESTAMPTZ,
    sla_resolution_breached BOOLEAN,
    sla_first_response_breached BOOLEAN,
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
        -- Riders have no email column, so this is a customer/merchant filter.
        COALESCE(cu.email, re.email) AS requester_email,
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
        c.restaurant_id,
        rest.name AS restaurant_name,
        c.created_at,
        c.updated_at,
        c.last_message_at,
        c.unread_for_agent,
        c.resolved_at,
        c.closed_at,
        c.sla_first_response_due_at,
        c.sla_resolution_due_at,
        c.sla_resolution_breached,
        c.sla_first_response_breached,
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

REVOKE ALL ON FUNCTION support_case_rows(UUID) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Case search
-- ---------------------------------------------------------------------------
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
    p_restaurant_id UUID DEFAULT NULL,
    p_assignment TEXT DEFAULT NULL,
    p_email TEXT DEFAULT NULL,
    p_tag TEXT DEFAULT NULL,
    p_breached_only BOOLEAN DEFAULT FALSE,
    p_callback_only BOOLEAN DEFAULT FALSE,
    p_unread_only BOOLEAN DEFAULT FALSE,
    p_unclassified_only BOOLEAN DEFAULT FALSE,
    p_updated_from TIMESTAMPTZ DEFAULT NULL,
    p_updated_to TIMESTAMPTZ DEFAULT NULL,
    p_sort TEXT DEFAULT 'created_desc',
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
    v_email TEXT := NULLIF(trim(COALESCE(p_email, '')), '');
    v_tag TEXT := NULLIF(trim(COALESCE(p_tag, '')), '');
    v_assignment TEXT := NULLIF(trim(COALESCE(p_assignment, '')), '');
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
      AND (p_restaurant_id IS NULL OR r.restaurant_id = p_restaurant_id)
      AND (p_from IS NULL OR r.created_at >= p_from)
      AND (p_to IS NULL OR r.created_at <= p_to)
      AND (p_updated_from IS NULL OR r.updated_at >= p_updated_from)
      AND (p_updated_to IS NULL OR r.updated_at <= p_updated_to)
      AND (v_case IS NULL OR r.reference ILIKE '%' || v_case || '%')
      AND (
          v_order IS NULL
          OR r.order_reference ILIKE '%' || v_order || '%'
          OR r.order_number::TEXT = v_order
      )
      AND (v_phone IS NULL OR r.requester_phone ILIKE '%' || v_phone || '%')
      AND (v_email IS NULL OR r.requester_email ILIKE '%' || v_email || '%')
      AND (v_tag IS NULL OR r.my_tags ? v_tag)
      AND (NOT COALESCE(p_unread_only, FALSE) OR r.unread_for_agent > 0)
      AND (
          NOT COALESCE(p_callback_only, FALSE) OR r.callback_at IS NOT NULL
      )
      AND (
          NOT COALESCE(p_unclassified_only, FALSE) OR r.faq_node_id IS NULL
      )
      AND (
          NOT COALESCE(p_breached_only, FALSE)
          OR r.sla_resolution_breached
          OR r.sla_first_response_breached
          OR COALESCE(r.visit_minutes_left, 1) < 0
          OR COALESCE(r.processing_minutes_left, 1) < 0
      )
      AND (
          v_assignment IS NULL
          OR (v_assignment = 'unassigned' AND r.assigned_agent_id IS NULL)
          OR (v_assignment = 'assigned' AND r.assigned_agent_id IS NOT NULL)
          OR (v_assignment = 'mine' AND r.assigned_agent_id = v_agent_id)
      )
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
          OR r.requester_email ILIKE '%' || v_search || '%'
          OR r.order_reference ILIKE '%' || v_search || '%'
          OR r.restaurant_name ILIKE '%' || v_search || '%'
      );

    SELECT COUNT(*) INTO v_total FROM _case_page;

    -- Sorting happens here rather than in the client because the client only
    -- ever holds one page of the result.
    SELECT COALESCE(jsonb_agg(row_to_json(t)::jsonb), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT * FROM _case_page
        ORDER BY
            CASE WHEN p_sort = 'created_asc' THEN created_at END ASC,
            CASE WHEN p_sort = 'updated_desc' THEN updated_at END DESC,
            CASE WHEN p_sort = 'urgency_desc' THEN urgency_minutes END DESC,
            CASE WHEN p_sort = 'callback_asc' THEN callback_minutes_left END
                ASC NULLS LAST,
            CASE
                WHEN p_sort IS NULL OR p_sort NOT IN (
                    'created_asc', 'updated_desc', 'urgency_desc',
                    'callback_asc'
                ) THEN created_at
            END DESC
        LIMIT v_limit OFFSET v_offset
    ) t;

    RETURN jsonb_build_object('total', v_total, 'rows', v_rows);
END;
$$;

GRANT EXECUTE ON FUNCTION list_support_cases(
    TEXT, UUID, TEXT, TEXT, UUID, UUID, TEXT, INT, TEXT, TEXT, TEXT,
    TIMESTAMPTZ, TIMESTAMPTZ, UUID, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN,
    BOOLEAN, BOOLEAN, TIMESTAMPTZ, TIMESTAMPTZ, TEXT, INT, INT
) TO authenticated;

-- ---------------------------------------------------------------------------
-- Merchants that actually appear in cases, for the merchant filter
-- ---------------------------------------------------------------------------
-- Listing every restaurant would be a long dropdown of mostly irrelevant
-- names, so this returns only those a case has been filed against.
CREATE OR REPLACE FUNCTION list_support_case_restaurants()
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
        SELECT DISTINCT r.id, r.name
        FROM support_conversations c
        JOIN restaurants r ON r.id = c.restaurant_id
        ORDER BY r.name
    ) t;

    RETURN v_rows;
END;
$$;

GRANT EXECUTE ON FUNCTION list_support_case_restaurants() TO authenticated;

-- ---------------------------------------------------------------------------
-- Quick replies keep their updated_at honest
-- ---------------------------------------------------------------------------
-- Supervisors edit these straight through RLS, so the timestamp cannot be left
-- to the client.
CREATE OR REPLACE FUNCTION touch_quick_reply()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_quick_reply_touch ON support_quick_replies;
CREATE TRIGGER trg_quick_reply_touch
    BEFORE UPDATE ON support_quick_replies
    FOR EACH ROW EXECUTE FUNCTION touch_quick_reply();
