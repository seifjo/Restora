-- ============================================================================
-- Phase 2 — Chat & notifications
-- Migration: 018_chat_notifications.sql
-- ============================================================================

-- ---------------------------------------------------------------------------
-- CHAT THREADS (order-scoped conversations)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chat_threads (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    thread_type TEXT NOT NULL CHECK (thread_type IN (
        'customer_driver', 'customer_restaurant', 'restaurant_driver'
    )),
    is_closed BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (order_id, thread_type)
);

CREATE INDEX IF NOT EXISTS idx_chat_threads_order ON chat_threads(order_id);

-- ---------------------------------------------------------------------------
-- CHAT MESSAGES
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chat_messages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    thread_id UUID NOT NULL REFERENCES chat_threads(id) ON DELETE CASCADE,
    sender_type TEXT NOT NULL CHECK (sender_type IN (
        'customer', 'restaurant_staff', 'driver', 'admin', 'system'
    )),
    sender_id UUID,
    message_type TEXT NOT NULL DEFAULT 'text'
        CHECK (message_type IN ('text', 'image', 'file', 'location')),
    body TEXT,
    attachment_url TEXT,
    location_latitude DECIMAL(10, 7),
    location_longitude DECIMAL(10, 7),
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_chat_messages_thread
    ON chat_messages(thread_id, created_at ASC);

CREATE INDEX IF NOT EXISTS idx_chat_messages_unread
    ON chat_messages(thread_id) WHERE is_read = FALSE;

-- ---------------------------------------------------------------------------
-- NOTIFICATION TOKENS (FCM/APNs device registration)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS notification_tokens (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_type TEXT NOT NULL CHECK (user_type IN ('customer', 'staff', 'driver', 'admin')),
    user_id UUID NOT NULL,
    token TEXT NOT NULL CHECK (char_length(token) > 0),
    platform TEXT NOT NULL CHECK (platform IN ('ios', 'android', 'web', 'desktop')),
    device_label TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    last_used_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (user_type, user_id, token)
);

CREATE INDEX IF NOT EXISTS idx_notification_tokens_user
    ON notification_tokens(user_type, user_id) WHERE is_active = TRUE;

-- ---------------------------------------------------------------------------
-- NOTIFICATIONS (in-app + push payload log)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS notifications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    recipient_type TEXT NOT NULL CHECK (recipient_type IN (
        'customer', 'staff', 'driver', 'admin'
    )),
    recipient_id UUID NOT NULL,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    notification_type TEXT NOT NULL,
    reference_type TEXT,
    reference_id UUID,
    data JSONB NOT NULL DEFAULT '{}',
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    read_at TIMESTAMPTZ,
    push_sent_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_notifications_recipient
    ON notifications(recipient_type, recipient_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_notifications_unread
    ON notifications(recipient_type, recipient_id)
    WHERE is_read = FALSE;

DROP TRIGGER IF EXISTS trg_chat_threads_updated_at ON chat_threads;
CREATE TRIGGER trg_chat_threads_updated_at
    BEFORE UPDATE ON chat_threads
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_notification_tokens_updated_at ON notification_tokens;
CREATE TRIGGER trg_notification_tokens_updated_at
    BEFORE UPDATE ON notification_tokens
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
