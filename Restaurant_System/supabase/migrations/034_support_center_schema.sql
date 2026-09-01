-- ============================================================================
-- Phase 13 — Support Center (call-center CRM) schema
-- Migration: 034_support_center_schema.sql
--
-- Adds the support/contact-center domain. Reuses existing identity tables
-- (customers, riders, restaurants, profiles, platform_admins, orders) and the
-- existing notifications pipeline. Creates NO duplicate user data.
--
-- Internal notes live in their own table (support_internal_notes) rather than
-- as a flag on support_messages, so requester-facing reads physically cannot
-- return them.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- SUPPORT TEAMS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_teams (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    description TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (name)
);

-- ---------------------------------------------------------------------------
-- SUPPORT AGENTS (support staff — separate from restaurant staff/profiles)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_agents (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT NOT NULL,
    display_name TEXT NOT NULL CHECK (char_length(display_name) > 0),
    phone TEXT,
    avatar_url TEXT,
    team_id UUID REFERENCES support_teams(id) ON DELETE SET NULL,
    role TEXT NOT NULL DEFAULT 'agent' CHECK (role IN (
        'agent', 'senior_agent', 'supervisor', 'manager', 'admin'
    )),
    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'suspended', 'disabled')),
    presence TEXT NOT NULL DEFAULT 'offline'
        CHECK (presence IN ('online', 'away', 'busy', 'offline')),
    max_concurrent_chats INTEGER NOT NULL DEFAULT 5
        CHECK (max_concurrent_chats > 0),
    skills JSONB NOT NULL DEFAULT '[]',
    last_seen_at TIMESTAMPTZ,
    last_login_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (email)
);

CREATE INDEX IF NOT EXISTS idx_support_agents_status
    ON support_agents(status);
CREATE INDEX IF NOT EXISTS idx_support_agents_presence
    ON support_agents(presence) WHERE status = 'active';
CREATE INDEX IF NOT EXISTS idx_support_agents_team
    ON support_agents(team_id) WHERE team_id IS NOT NULL;

-- ---------------------------------------------------------------------------
-- SUPPORT QUEUES
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_queues (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    key TEXT NOT NULL UNIQUE CHECK (char_length(key) > 0),
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    description TEXT,
    -- Which requester types may be routed into this queue.
    user_scope TEXT NOT NULL DEFAULT 'any' CHECK (user_scope IN (
        'customer', 'rider', 'merchant', 'any'
    )),
    assign_strategy TEXT NOT NULL DEFAULT 'least_active' CHECK (assign_strategy IN (
        'manual', 'round_robin', 'least_active'
    )),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_queues_active
    ON support_queues(is_active, sort_order);

-- ---------------------------------------------------------------------------
-- AGENT ↔ QUEUE MEMBERSHIP (queue / skill based routing)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_agent_queues (
    agent_id UUID NOT NULL REFERENCES support_agents(id) ON DELETE CASCADE,
    queue_id UUID NOT NULL REFERENCES support_queues(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (agent_id, queue_id)
);

CREATE INDEX IF NOT EXISTS idx_support_agent_queues_queue
    ON support_agent_queues(queue_id);

-- ---------------------------------------------------------------------------
-- CONVERSATION REFERENCE SEQUENCE (human-friendly codes)
-- ---------------------------------------------------------------------------
CREATE SEQUENCE IF NOT EXISTS support_conversation_ref_seq START 1000;
CREATE SEQUENCE IF NOT EXISTS support_ticket_ref_seq START 1000;

-- ---------------------------------------------------------------------------
-- SUPPORT CONVERSATIONS
--
-- requester_id points at customers.id | riders.id | restaurants.id depending
-- on requester_type. requester_user_id is the auth user when one exists
-- (riders sign in anonymously, so it stays NULL for them).
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_conversations (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    reference TEXT NOT NULL UNIQUE
        DEFAULT 'CNV-' || nextval('support_conversation_ref_seq')::TEXT,
    requester_type TEXT NOT NULL CHECK (requester_type IN (
        'customer', 'rider', 'merchant'
    )),
    requester_id UUID NOT NULL,
    requester_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    queue_id UUID REFERENCES support_queues(id) ON DELETE SET NULL,
    assigned_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    status TEXT NOT NULL DEFAULT 'new' CHECK (status IN (
        'new', 'waiting', 'active', 'pending', 'resolved', 'closed'
    )),
    priority TEXT NOT NULL DEFAULT 'medium' CHECK (priority IN (
        'low', 'medium', 'high', 'urgent'
    )),
    subject TEXT,
    -- Context captured at open time so agents never have to go hunting.
    order_id UUID REFERENCES orders(id) ON DELETE SET NULL,
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE SET NULL,
    customer_id UUID REFERENCES customers(id) ON DELETE SET NULL,
    rider_id UUID REFERENCES riders(id) ON DELETE SET NULL,
    -- SLA / lifecycle tracking
    first_response_at TIMESTAMPTZ,
    first_response_seconds INTEGER,
    resolution_seconds INTEGER,
    sla_first_response_due_at TIMESTAMPTZ,
    sla_resolution_due_at TIMESTAMPTZ,
    sla_first_response_breached BOOLEAN NOT NULL DEFAULT FALSE,
    sla_resolution_breached BOOLEAN NOT NULL DEFAULT FALSE,
    last_message_at TIMESTAMPTZ,
    last_requester_message_at TIMESTAMPTZ,
    unread_for_agent INTEGER NOT NULL DEFAULT 0,
    unread_for_requester INTEGER NOT NULL DEFAULT 0,
    assigned_at TIMESTAMPTZ,
    resolved_at TIMESTAMPTZ,
    closed_at TIMESTAMPTZ,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_conversations_status
    ON support_conversations(status, priority, last_message_at DESC);
CREATE INDEX IF NOT EXISTS idx_support_conversations_agent
    ON support_conversations(assigned_agent_id, status)
    WHERE assigned_agent_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_support_conversations_queue
    ON support_conversations(queue_id, status);
CREATE INDEX IF NOT EXISTS idx_support_conversations_requester
    ON support_conversations(requester_type, requester_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_support_conversations_order
    ON support_conversations(order_id) WHERE order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_support_conversations_open
    ON support_conversations(last_message_at DESC)
    WHERE status IN ('new', 'waiting', 'active', 'pending');

-- ---------------------------------------------------------------------------
-- SUPPORT MESSAGES (externally visible timeline — never internal notes)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_messages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    sender_kind TEXT NOT NULL CHECK (sender_kind IN (
        'requester', 'agent', 'system'
    )),
    sender_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    sender_user_id UUID,
    sender_name TEXT,
    message_type TEXT NOT NULL DEFAULT 'text' CHECK (message_type IN (
        'text', 'image', 'file', 'location', 'system_event'
    )),
    body TEXT,
    attachment_url TEXT,
    attachment_name TEXT,
    attachment_size_bytes INTEGER,
    location_latitude DECIMAL(10, 7),
    location_longitude DECIMAL(10, 7),
    -- Client-generated id so a retried send cannot duplicate a message.
    client_nonce TEXT,
    delivered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_messages_conversation
    ON support_messages(conversation_id, created_at ASC);
CREATE UNIQUE INDEX IF NOT EXISTS uq_support_messages_nonce
    ON support_messages(conversation_id, client_nonce)
    WHERE client_nonce IS NOT NULL;

-- ---------------------------------------------------------------------------
-- INTERNAL NOTES (agent-only; physically separate from support_messages)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_internal_notes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    ticket_id UUID,
    agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    body TEXT NOT NULL CHECK (char_length(trim(body)) > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_internal_notes_conversation
    ON support_internal_notes(conversation_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- TICKET CATEGORIES
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_ticket_categories (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    key TEXT NOT NULL UNIQUE CHECK (char_length(key) > 0),
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    applies_to TEXT NOT NULL DEFAULT 'any' CHECK (applies_to IN (
        'customer', 'rider', 'merchant', 'any'
    )),
    default_priority TEXT NOT NULL DEFAULT 'medium' CHECK (default_priority IN (
        'low', 'medium', 'high', 'urgent'
    )),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- SUPPORT TICKETS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_tickets (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    reference TEXT NOT NULL UNIQUE
        DEFAULT 'TKT-' || nextval('support_ticket_ref_seq')::TEXT,
    conversation_id UUID
        REFERENCES support_conversations(id) ON DELETE SET NULL,
    category_id UUID
        REFERENCES support_ticket_categories(id) ON DELETE SET NULL,
    requester_type TEXT NOT NULL CHECK (requester_type IN (
        'customer', 'rider', 'merchant'
    )),
    requester_id UUID NOT NULL,
    order_id UUID REFERENCES orders(id) ON DELETE SET NULL,
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE SET NULL,
    subject TEXT NOT NULL CHECK (char_length(subject) > 0),
    description TEXT,
    priority TEXT NOT NULL DEFAULT 'medium' CHECK (priority IN (
        'low', 'medium', 'high', 'urgent'
    )),
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN (
        'open', 'in_progress', 'pending', 'resolved', 'closed'
    )),
    assigned_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    opened_by_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    resolution TEXT,
    resolved_at TIMESTAMPTZ,
    closed_at TIMESTAMPTZ,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_tickets_status
    ON support_tickets(status, priority, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_support_tickets_requester
    ON support_tickets(requester_type, requester_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_support_tickets_agent
    ON support_tickets(assigned_agent_id, status)
    WHERE assigned_agent_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_support_tickets_conversation
    ON support_tickets(conversation_id) WHERE conversation_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_support_tickets_order
    ON support_tickets(order_id) WHERE order_id IS NOT NULL;

ALTER TABLE support_internal_notes
    DROP CONSTRAINT IF EXISTS support_internal_notes_ticket_id_fkey;
ALTER TABLE support_internal_notes
    ADD CONSTRAINT support_internal_notes_ticket_id_fkey
    FOREIGN KEY (ticket_id) REFERENCES support_tickets(id) ON DELETE CASCADE;

-- ---------------------------------------------------------------------------
-- ASSIGNMENTS / TRANSFERS / ESCALATIONS (audit trail)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_assignments (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    assigned_by_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    assign_mode TEXT NOT NULL DEFAULT 'manual' CHECK (assign_mode IN (
        'manual', 'auto', 'self', 'transfer', 'escalation'
    )),
    released_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_assignments_conversation
    ON support_assignments(conversation_id, created_at DESC);

CREATE TABLE IF NOT EXISTS support_transfers (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    from_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    to_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    from_queue_id UUID REFERENCES support_queues(id) ON DELETE SET NULL,
    to_queue_id UUID REFERENCES support_queues(id) ON DELETE SET NULL,
    reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_transfers_conversation
    ON support_transfers(conversation_id, created_at DESC);

CREATE TABLE IF NOT EXISTS support_escalations (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    ticket_id UUID REFERENCES support_tickets(id) ON DELETE CASCADE,
    from_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    to_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    reason TEXT NOT NULL CHECK (char_length(trim(reason)) > 0),
    priority TEXT NOT NULL DEFAULT 'high' CHECK (priority IN (
        'low', 'medium', 'high', 'urgent'
    )),
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_escalations_conversation
    ON support_escalations(conversation_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- QUICK REPLIES (canned responses)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_quick_replies (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    title TEXT NOT NULL CHECK (char_length(title) > 0),
    body TEXT NOT NULL CHECK (char_length(body) > 0),
    queue_id UUID REFERENCES support_queues(id) ON DELETE CASCADE,
    shortcut TEXT UNIQUE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_by_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_quick_replies_active
    ON support_quick_replies(is_active, sort_order);

-- ---------------------------------------------------------------------------
-- SLA RULES (configurable by support manager)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_sla_rules (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    priority TEXT NOT NULL UNIQUE CHECK (priority IN (
        'low', 'medium', 'high', 'urgent'
    )),
    first_response_seconds INTEGER NOT NULL CHECK (first_response_seconds > 0),
    resolution_seconds INTEGER NOT NULL CHECK (resolution_seconds > 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ---------------------------------------------------------------------------
-- REFUND REQUESTS (support-initiated, approved by permitted roles)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_refund_requests (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID
        REFERENCES support_conversations(id) ON DELETE SET NULL,
    ticket_id UUID REFERENCES support_tickets(id) ON DELETE SET NULL,
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    customer_id UUID REFERENCES customers(id) ON DELETE SET NULL,
    amount DECIMAL(12, 2) NOT NULL CHECK (amount > 0),
    reason TEXT NOT NULL CHECK (char_length(trim(reason)) > 0),
    payment_method TEXT,
    status TEXT NOT NULL DEFAULT 'requested' CHECK (status IN (
        'requested', 'approved', 'rejected', 'processing', 'completed', 'failed'
    )),
    requested_by_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    reviewed_by_agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    review_note TEXT,
    reviewed_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    provider_reference TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_refund_requests_status
    ON support_refund_requests(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_support_refund_requests_order
    ON support_refund_requests(order_id);

-- ---------------------------------------------------------------------------
-- RATINGS (customer satisfaction)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_ratings (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL UNIQUE
        REFERENCES support_conversations(id) ON DELETE CASCADE,
    agent_id UUID REFERENCES support_agents(id) ON DELETE SET NULL,
    rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comment TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_ratings_agent
    ON support_ratings(agent_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- AUDIT LOG
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS support_audit_logs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    actor_type TEXT NOT NULL DEFAULT 'agent' CHECK (actor_type IN (
        'agent', 'customer', 'rider', 'merchant', 'system'
    )),
    actor_id UUID,
    actor_name TEXT,
    action TEXT NOT NULL CHECK (char_length(action) > 0),
    entity_type TEXT,
    entity_id UUID,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_audit_logs_entity
    ON support_audit_logs(entity_type, entity_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_support_audit_logs_actor
    ON support_audit_logs(actor_type, actor_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- updated_at TRIGGERS
-- ---------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_support_teams_updated_at ON support_teams;
CREATE TRIGGER trg_support_teams_updated_at
    BEFORE UPDATE ON support_teams
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_support_agents_updated_at ON support_agents;
CREATE TRIGGER trg_support_agents_updated_at
    BEFORE UPDATE ON support_agents
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_support_queues_updated_at ON support_queues;
CREATE TRIGGER trg_support_queues_updated_at
    BEFORE UPDATE ON support_queues
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_support_conversations_updated_at ON support_conversations;
CREATE TRIGGER trg_support_conversations_updated_at
    BEFORE UPDATE ON support_conversations
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_support_ticket_categories_updated_at ON support_ticket_categories;
CREATE TRIGGER trg_support_ticket_categories_updated_at
    BEFORE UPDATE ON support_ticket_categories
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_support_tickets_updated_at ON support_tickets;
CREATE TRIGGER trg_support_tickets_updated_at
    BEFORE UPDATE ON support_tickets
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_support_quick_replies_updated_at ON support_quick_replies;
CREATE TRIGGER trg_support_quick_replies_updated_at
    BEFORE UPDATE ON support_quick_replies
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_support_sla_rules_updated_at ON support_sla_rules;
CREATE TRIGGER trg_support_sla_rules_updated_at
    BEFORE UPDATE ON support_sla_rules
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_support_refund_requests_updated_at ON support_refund_requests;
CREATE TRIGGER trg_support_refund_requests_updated_at
    BEFORE UPDATE ON support_refund_requests
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ---------------------------------------------------------------------------
-- REALTIME (live inbox + live chat)
-- ---------------------------------------------------------------------------
DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE support_messages;
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE support_conversations;
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- ---------------------------------------------------------------------------
-- SEED: queues, ticket categories, SLA defaults
-- ---------------------------------------------------------------------------
INSERT INTO support_queues (key, name, description, user_scope, sort_order) VALUES
    ('customer_support', 'Customer Support', 'General customer enquiries', 'customer', 10),
    ('rider_support', 'Rider Support', 'Delivery rider enquiries', 'rider', 20),
    ('merchant_support', 'Merchant Support', 'Restaurant and merchant enquiries', 'merchant', 30),
    ('technical_support', 'Technical Support', 'App and technical faults', 'any', 40),
    ('payment_support', 'Payment Support', 'Payments, wallets and refunds', 'any', 50),
    ('escalation', 'Escalation Queue', 'High priority and unresolved cases', 'any', 60)
ON CONFLICT (key) DO NOTHING;

INSERT INTO support_ticket_categories (key, name, applies_to, default_priority, sort_order) VALUES
    ('order_issue', 'Order Issue', 'any', 'medium', 10),
    ('late_delivery', 'Late Delivery', 'any', 'high', 20),
    ('missing_item', 'Missing Item', 'customer', 'high', 30),
    ('wrong_item', 'Wrong Item', 'customer', 'high', 40),
    ('cancel_order', 'Cancel Order', 'any', 'high', 50),
    ('refund', 'Refund', 'any', 'high', 60),
    ('payment', 'Payment', 'any', 'high', 70),
    ('wallet', 'Wallet', 'any', 'medium', 80),
    ('coupon', 'Coupon', 'customer', 'low', 90),
    ('restaurant_issue', 'Restaurant Issue', 'any', 'medium', 100),
    ('rider_issue', 'Rider Issue', 'any', 'medium', 110),
    ('account_issue', 'Account Issue', 'any', 'medium', 120),
    ('technical_issue', 'Technical Issue', 'any', 'medium', 130),
    ('app_issue', 'App Issue', 'any', 'low', 140),
    ('delivery_issue', 'Delivery Issue', 'any', 'medium', 150),
    ('other', 'Other', 'any', 'low', 900)
ON CONFLICT (key) DO NOTHING;

INSERT INTO support_sla_rules (priority, first_response_seconds, resolution_seconds) VALUES
    ('urgent', 60, 1800),
    ('high', 120, 3600),
    ('medium', 300, 14400),
    ('low', 900, 86400)
ON CONFLICT (priority) DO NOTHING;

INSERT INTO support_quick_replies (title, body, shortcut, sort_order) VALUES
    ('Order delayed', 'I am sorry for the delay. I am checking with the restaurant and the rider right now and will update you shortly.', '/delayed', 10),
    ('Refund requested', 'I have raised a refund request for this order. Refunds usually reach your original payment method within 5-7 business days.', '/refund', 20),
    ('Restaurant contacted', 'I have contacted the restaurant about your order and I am waiting for their confirmation.', '/restaurant', 30),
    ('Driver contacted', 'I have contacted your delivery rider and I am waiting for their update.', '/driver', 40),
    ('Please wait', 'Thank you for your patience. I am still looking into this and will be right back with you.', '/wait', 50),
    ('Issue resolved', 'I am glad we could resolve this for you. Is there anything else I can help you with today?', '/resolved', 60)
ON CONFLICT (shortcut) DO NOTHING;
