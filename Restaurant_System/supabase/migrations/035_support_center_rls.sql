-- ============================================================================
-- Phase 13 — Support Center authorization
-- Migration: 035_support_center_rls.sql
--
-- Support helper functions + row level security.
--
-- Design notes:
--  * Agents are authenticated Supabase users present in support_agents.
--    They read through RLS so Supabase Realtime can stream the inbox to them.
--  * Customers and merchants are authenticated and read only their own rows.
--  * Riders sign in anonymously (no auth.uid()), so they have NO direct table
--    access at all — every rider path goes through a SECURITY DEFINER RPC,
--    matching the existing get_order_chat / send_order_chat pattern.
--  * support_internal_notes has no policy for any external requester, so
--    internal notes cannot leak even if an application bug asks for them.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- HELPER FUNCTIONS
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_support_agent_id()
RETURNS UUID AS $$
    SELECT id FROM support_agents
    WHERE id = auth.uid() AND status = 'active';
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION is_support_agent()
RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1 FROM support_agents
        WHERE id = auth.uid() AND status = 'active'
    );
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION get_support_agent_role()
RETURNS TEXT AS $$
    SELECT role FROM support_agents
    WHERE id = auth.uid() AND status = 'active';
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- Supervisor and above: may see and act on every conversation.
CREATE OR REPLACE FUNCTION is_support_supervisor()
RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1 FROM support_agents
        WHERE id = auth.uid()
          AND status = 'active'
          AND role IN ('supervisor', 'manager', 'admin')
    );
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- Manager and above: may configure queues, SLA, categories, quick replies.
CREATE OR REPLACE FUNCTION is_support_manager()
RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1 FROM support_agents
        WHERE id = auth.uid()
          AND status = 'active'
          AND role IN ('manager', 'admin')
    );
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- True when the caller may work on this conversation: supervisors see all,
-- agents see what is assigned to them, unassigned work in their queues, and
-- anything in a queue they belong to.
CREATE OR REPLACE FUNCTION can_access_support_conversation(p_conversation_id UUID)
RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1
        FROM support_conversations c
        WHERE c.id = p_conversation_id
          AND (
              is_support_supervisor()
              OR c.assigned_agent_id = get_support_agent_id()
              OR (
                  is_support_agent()
                  AND EXISTS (
                      SELECT 1 FROM support_agent_queues aq
                      WHERE aq.agent_id = get_support_agent_id()
                        AND aq.queue_id = c.queue_id
                  )
              )
          )
    );
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- True when the calling authenticated user is the requester on this
-- conversation. Riders always return false here (they have no auth session).
CREATE OR REPLACE FUNCTION is_support_requester(p_conversation_id UUID)
RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1
        FROM support_conversations c
        WHERE c.id = p_conversation_id
          AND (
              (c.requester_type = 'customer' AND c.requester_id = get_customer_id())
              OR (c.requester_type = 'merchant'
                  AND c.requester_id = get_user_restaurant_id())
          )
    );
$$ LANGUAGE sql SECURITY DEFINER STABLE;

GRANT EXECUTE ON FUNCTION get_support_agent_id() TO authenticated;
GRANT EXECUTE ON FUNCTION is_support_agent() TO authenticated;
GRANT EXECUTE ON FUNCTION get_support_agent_role() TO authenticated;
GRANT EXECUTE ON FUNCTION is_support_supervisor() TO authenticated;
GRANT EXECUTE ON FUNCTION is_support_manager() TO authenticated;
GRANT EXECUTE ON FUNCTION can_access_support_conversation(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION is_support_requester(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- ENABLE RLS
-- ---------------------------------------------------------------------------
ALTER TABLE support_teams ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_agents ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_queues ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_agent_queues ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_internal_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_ticket_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_escalations ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_quick_replies ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_sla_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_refund_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_ratings ENABLE ROW LEVEL SECURITY;
ALTER TABLE support_audit_logs ENABLE ROW LEVEL SECURITY;

-- ---------------------------------------------------------------------------
-- TEAMS / AGENTS
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Support staff view teams" ON support_teams;
CREATE POLICY "Support staff view teams"
    ON support_teams FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Support managers manage teams" ON support_teams;
CREATE POLICY "Support managers manage teams"
    ON support_teams FOR ALL
    USING (is_support_manager() OR is_platform_admin())
    WITH CHECK (is_support_manager() OR is_platform_admin());

-- Agents can see the roster (needed to transfer work and show presence).
DROP POLICY IF EXISTS "Support staff view agents" ON support_agents;
CREATE POLICY "Support staff view agents"
    ON support_agents FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

-- An agent may only change their own row (presence, last_seen).
DROP POLICY IF EXISTS "Agents update own record" ON support_agents;
CREATE POLICY "Agents update own record"
    ON support_agents FOR UPDATE
    USING (id = auth.uid())
    WITH CHECK (id = auth.uid());

DROP POLICY IF EXISTS "Support managers manage agents" ON support_agents;
CREATE POLICY "Support managers manage agents"
    ON support_agents FOR ALL
    USING (is_support_manager() OR is_platform_admin())
    WITH CHECK (is_support_manager() OR is_platform_admin());

-- ---------------------------------------------------------------------------
-- QUEUES
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Support staff view queues" ON support_queues;
CREATE POLICY "Support staff view queues"
    ON support_queues FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Support managers manage queues" ON support_queues;
CREATE POLICY "Support managers manage queues"
    ON support_queues FOR ALL
    USING (is_support_manager() OR is_platform_admin())
    WITH CHECK (is_support_manager() OR is_platform_admin());

DROP POLICY IF EXISTS "Support staff view queue membership" ON support_agent_queues;
CREATE POLICY "Support staff view queue membership"
    ON support_agent_queues FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Support managers manage queue membership" ON support_agent_queues;
CREATE POLICY "Support managers manage queue membership"
    ON support_agent_queues FOR ALL
    USING (is_support_manager() OR is_platform_admin())
    WITH CHECK (is_support_manager() OR is_platform_admin());

-- ---------------------------------------------------------------------------
-- CONVERSATIONS
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Agents view permitted conversations" ON support_conversations;
CREATE POLICY "Agents view permitted conversations"
    ON support_conversations FOR SELECT
    USING (
        is_platform_admin()
        OR is_support_supervisor()
        OR (
            is_support_agent()
            AND (
                assigned_agent_id = get_support_agent_id()
                OR assigned_agent_id IS NULL
                OR EXISTS (
                    SELECT 1 FROM support_agent_queues aq
                    WHERE aq.agent_id = get_support_agent_id()
                      AND aq.queue_id = support_conversations.queue_id
                )
            )
        )
    );

-- Customers and merchants see only their own conversations.
DROP POLICY IF EXISTS "Requesters view own conversations" ON support_conversations;
CREATE POLICY "Requesters view own conversations"
    ON support_conversations FOR SELECT
    USING (
        (requester_type = 'customer' AND requester_id = get_customer_id())
        OR (requester_type = 'merchant' AND requester_id = get_user_restaurant_id())
    );

DROP POLICY IF EXISTS "Agents update permitted conversations" ON support_conversations;
CREATE POLICY "Agents update permitted conversations"
    ON support_conversations FOR UPDATE
    USING (
        is_platform_admin()
        OR is_support_supervisor()
        OR (is_support_agent() AND can_access_support_conversation(id))
    )
    WITH CHECK (
        is_platform_admin()
        OR is_support_supervisor()
        OR is_support_agent()
    );

-- ---------------------------------------------------------------------------
-- MESSAGES
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Participants view support messages" ON support_messages;
CREATE POLICY "Participants view support messages"
    ON support_messages FOR SELECT
    USING (
        is_platform_admin()
        OR can_access_support_conversation(conversation_id)
        OR is_support_requester(conversation_id)
    );

-- Direct inserts are limited to agents; requester sends go through RPCs so the
-- conversation counters and SLA timers stay correct.
DROP POLICY IF EXISTS "Agents send support messages" ON support_messages;
CREATE POLICY "Agents send support messages"
    ON support_messages FOR INSERT
    WITH CHECK (
        sender_kind = 'agent'
        AND sender_agent_id = get_support_agent_id()
        AND can_access_support_conversation(conversation_id)
    );

DROP POLICY IF EXISTS "Participants mark support messages read" ON support_messages;
CREATE POLICY "Participants mark support messages read"
    ON support_messages FOR UPDATE
    USING (
        can_access_support_conversation(conversation_id)
        OR is_support_requester(conversation_id)
    );

-- ---------------------------------------------------------------------------
-- INTERNAL NOTES — agents only, no requester policy of any kind
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Agents view internal notes" ON support_internal_notes;
CREATE POLICY "Agents view internal notes"
    ON support_internal_notes FOR SELECT
    USING (
        is_platform_admin()
        OR (
            is_support_agent()
            AND (
                conversation_id IS NULL
                OR can_access_support_conversation(conversation_id)
            )
        )
    );

DROP POLICY IF EXISTS "Agents write internal notes" ON support_internal_notes;
CREATE POLICY "Agents write internal notes"
    ON support_internal_notes FOR INSERT
    WITH CHECK (
        agent_id = get_support_agent_id()
        AND (
            conversation_id IS NULL
            OR can_access_support_conversation(conversation_id)
        )
    );

-- ---------------------------------------------------------------------------
-- TICKET CATEGORIES / TICKETS
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Anyone authenticated reads ticket categories" ON support_ticket_categories;
CREATE POLICY "Anyone authenticated reads ticket categories"
    ON support_ticket_categories FOR SELECT
    USING (is_active OR is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Support managers manage ticket categories" ON support_ticket_categories;
CREATE POLICY "Support managers manage ticket categories"
    ON support_ticket_categories FOR ALL
    USING (is_support_manager() OR is_platform_admin())
    WITH CHECK (is_support_manager() OR is_platform_admin());

DROP POLICY IF EXISTS "Agents view tickets" ON support_tickets;
CREATE POLICY "Agents view tickets"
    ON support_tickets FOR SELECT
    USING (
        is_platform_admin()
        OR is_support_supervisor()
        OR (
            is_support_agent()
            AND (
                assigned_agent_id = get_support_agent_id()
                OR assigned_agent_id IS NULL
                OR (conversation_id IS NOT NULL
                    AND can_access_support_conversation(conversation_id))
            )
        )
    );

DROP POLICY IF EXISTS "Requesters view own tickets" ON support_tickets;
CREATE POLICY "Requesters view own tickets"
    ON support_tickets FOR SELECT
    USING (
        (requester_type = 'customer' AND requester_id = get_customer_id())
        OR (requester_type = 'merchant' AND requester_id = get_user_restaurant_id())
    );

DROP POLICY IF EXISTS "Agents manage tickets" ON support_tickets;
CREATE POLICY "Agents manage tickets"
    ON support_tickets FOR INSERT
    WITH CHECK (is_support_agent());

DROP POLICY IF EXISTS "Agents update tickets" ON support_tickets;
CREATE POLICY "Agents update tickets"
    ON support_tickets FOR UPDATE
    USING (
        is_platform_admin()
        OR is_support_supervisor()
        OR (is_support_agent() AND assigned_agent_id = get_support_agent_id())
    );

-- ---------------------------------------------------------------------------
-- ASSIGNMENT / TRANSFER / ESCALATION AUDIT (agent-visible, RPC-written)
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Agents view assignments" ON support_assignments;
CREATE POLICY "Agents view assignments"
    ON support_assignments FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Agents view transfers" ON support_transfers;
CREATE POLICY "Agents view transfers"
    ON support_transfers FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Agents view escalations" ON support_escalations;
CREATE POLICY "Agents view escalations"
    ON support_escalations FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

-- ---------------------------------------------------------------------------
-- QUICK REPLIES / SLA
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Agents view quick replies" ON support_quick_replies;
CREATE POLICY "Agents view quick replies"
    ON support_quick_replies FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Supervisors manage quick replies" ON support_quick_replies;
CREATE POLICY "Supervisors manage quick replies"
    ON support_quick_replies FOR ALL
    USING (is_support_supervisor() OR is_platform_admin())
    WITH CHECK (is_support_supervisor() OR is_platform_admin());

DROP POLICY IF EXISTS "Agents view sla rules" ON support_sla_rules;
CREATE POLICY "Agents view sla rules"
    ON support_sla_rules FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Support managers manage sla rules" ON support_sla_rules;
CREATE POLICY "Support managers manage sla rules"
    ON support_sla_rules FOR ALL
    USING (is_support_manager() OR is_platform_admin())
    WITH CHECK (is_support_manager() OR is_platform_admin());

-- ---------------------------------------------------------------------------
-- REFUND REQUESTS — creation by agents, approval restricted to supervisors
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Agents view refund requests" ON support_refund_requests;
CREATE POLICY "Agents view refund requests"
    ON support_refund_requests FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Customers view own refund requests" ON support_refund_requests;
CREATE POLICY "Customers view own refund requests"
    ON support_refund_requests FOR SELECT
    USING (customer_id = get_customer_id());

DROP POLICY IF EXISTS "Supervisors review refund requests" ON support_refund_requests;
CREATE POLICY "Supervisors review refund requests"
    ON support_refund_requests FOR UPDATE
    USING (is_support_supervisor() OR is_platform_admin())
    WITH CHECK (is_support_supervisor() OR is_platform_admin());

-- ---------------------------------------------------------------------------
-- RATINGS
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Agents view ratings" ON support_ratings;
CREATE POLICY "Agents view ratings"
    ON support_ratings FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

DROP POLICY IF EXISTS "Requesters view own ratings" ON support_ratings;
CREATE POLICY "Requesters view own ratings"
    ON support_ratings FOR SELECT
    USING (is_support_requester(conversation_id));

-- ---------------------------------------------------------------------------
-- AUDIT LOG — read-only to supervisors, written by SECURITY DEFINER RPCs
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Supervisors read audit log" ON support_audit_logs;
CREATE POLICY "Supervisors read audit log"
    ON support_audit_logs FOR SELECT
    USING (is_support_supervisor() OR is_platform_admin());
