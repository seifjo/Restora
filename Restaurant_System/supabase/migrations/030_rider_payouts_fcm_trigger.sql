-- ============================================================================
-- Phase 9 — Rider wallet payouts + automatic FCM push trigger
-- Migration: 030_rider_payouts_fcm_trigger.sql
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

-- ---------------------------------------------------------------------------
-- PAYOUT REQUESTS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS payout_requests (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    rider_id UUID NOT NULL REFERENCES riders(id) ON DELETE CASCADE,
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE SET NULL,
    wallet_id UUID NOT NULL REFERENCES wallets(id) ON DELETE RESTRICT,
    amount DECIMAL(12, 2) NOT NULL CHECK (amount > 0),
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'approved', 'paid', 'rejected')),
    payment_method TEXT NOT NULL DEFAULT 'bank_transfer',
    payment_details JSONB NOT NULL DEFAULT '{}',
    rider_notes TEXT,
    admin_notes TEXT,
    processed_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    processed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_payout_requests_rider
    ON payout_requests(rider_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_payout_requests_restaurant
    ON payout_requests(restaurant_id, status, created_at DESC)
    WHERE restaurant_id IS NOT NULL;

DROP TRIGGER IF EXISTS trg_payout_requests_updated_at ON payout_requests;
CREATE TRIGGER trg_payout_requests_updated_at
    BEFORE UPDATE ON payout_requests
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

ALTER TABLE payout_requests ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Restaurant owners view rider payout requests"
    ON payout_requests FOR SELECT
    USING (
        restaurant_id = get_user_restaurant_id()
        OR is_platform_admin()
    );

CREATE POLICY "Platform admins manage payout requests"
    ON payout_requests FOR ALL
    USING (is_platform_admin());

-- ---------------------------------------------------------------------------
-- RIDER WALLET RPCs (Delivra uses anon + rider id)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_rider_wallet_summary(p_rider_id UUID)
RETURNS JSONB AS $$
DECLARE
    v_wallet_id UUID;
    v_balance DECIMAL(14, 2) := 0;
    v_pending DECIMAL(14, 2) := 0;
BEGIN
    v_wallet_id := ensure_driver_wallet(p_rider_id);

    SELECT balance INTO v_balance FROM wallets WHERE id = v_wallet_id;

    SELECT COALESCE(SUM(amount), 0) INTO v_pending
    FROM payout_requests
    WHERE rider_id = p_rider_id AND status = 'pending';

    RETURN jsonb_build_object(
        'wallet_id', v_wallet_id,
        'balance', COALESCE(v_balance, 0),
        'pending_payout', COALESCE(v_pending, 0),
        'available', GREATEST(COALESCE(v_balance, 0) - COALESCE(v_pending, 0), 0)
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION get_rider_wallet_transactions(
    p_rider_id UUID,
    p_limit INT DEFAULT 30
)
RETURNS TABLE (
    id UUID,
    transaction_type TEXT,
    amount DECIMAL,
    balance_after DECIMAL,
    description TEXT,
    reference_type TEXT,
    reference_id UUID,
    created_at TIMESTAMPTZ
) AS $$
DECLARE
    v_wallet_id UUID;
BEGIN
    v_wallet_id := ensure_driver_wallet(p_rider_id);

    RETURN QUERY
    SELECT
        wt.id,
        wt.transaction_type,
        wt.amount,
        wt.balance_after,
        wt.description,
        wt.reference_type,
        wt.reference_id,
        wt.created_at
    FROM wallet_transactions wt
    WHERE wt.wallet_id = v_wallet_id
    ORDER BY wt.created_at DESC
    LIMIT GREATEST(p_limit, 1);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION request_rider_payout(
    p_rider_id UUID,
    p_amount DECIMAL,
    p_payment_method TEXT DEFAULT 'bank_transfer',
    p_payment_details JSONB DEFAULT '{}',
    p_rider_notes TEXT DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_wallet_id UUID;
    v_balance DECIMAL(14, 2);
    v_pending DECIMAL(14, 2);
    v_available DECIMAL(14, 2);
    v_restaurant_id UUID;
    v_request_id UUID;
BEGIN
    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'Payout amount must be greater than zero';
    END IF;

    v_wallet_id := ensure_driver_wallet(p_rider_id);

    SELECT balance INTO v_balance FROM wallets WHERE id = v_wallet_id FOR UPDATE;

    SELECT COALESCE(SUM(amount), 0) INTO v_pending
    FROM payout_requests
    WHERE rider_id = p_rider_id AND status = 'pending';

    v_available := COALESCE(v_balance, 0) - v_pending;

    IF p_amount > v_available THEN
        RAISE EXCEPTION 'Insufficient available balance (available: %)', v_available;
    END IF;

    SELECT restaurant_id INTO v_restaurant_id FROM riders WHERE id = p_rider_id;

    INSERT INTO payout_requests (
        rider_id, restaurant_id, wallet_id, amount,
        payment_method, payment_details, rider_notes
    ) VALUES (
        p_rider_id, v_restaurant_id, v_wallet_id, p_amount,
        COALESCE(NULLIF(trim(p_payment_method), ''), 'bank_transfer'),
        COALESCE(p_payment_details, '{}'::jsonb),
        p_rider_notes
    ) RETURNING id INTO v_request_id;

    RETURN jsonb_build_object(
        'request_id', v_request_id,
        'amount', p_amount,
        'status', 'pending'
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION get_restaurant_payout_requests(
    p_restaurant_id UUID,
    p_status TEXT DEFAULT NULL
)
RETURNS TABLE (
    id UUID,
    rider_id UUID,
    rider_name TEXT,
    amount DECIMAL,
    status TEXT,
    payment_method TEXT,
    payment_details JSONB,
    rider_notes TEXT,
    admin_notes TEXT,
    created_at TIMESTAMPTZ,
    processed_at TIMESTAMPTZ
) AS $$
BEGIN
    IF p_restaurant_id <> get_user_restaurant_id() AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    RETURN QUERY
    SELECT
        pr.id,
        pr.rider_id,
        r.name AS rider_name,
        pr.amount,
        pr.status,
        pr.payment_method,
        pr.payment_details,
        pr.rider_notes,
        pr.admin_notes,
        pr.created_at,
        pr.processed_at
    FROM payout_requests pr
    JOIN riders r ON r.id = pr.rider_id
    WHERE pr.restaurant_id = p_restaurant_id
      AND (p_status IS NULL OR pr.status = p_status)
    ORDER BY pr.created_at DESC;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION process_payout_request(
    p_request_id UUID,
    p_new_status TEXT,
    p_admin_notes TEXT DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_req payout_requests%ROWTYPE;
BEGIN
    IF p_new_status NOT IN ('approved', 'paid', 'rejected') THEN
        RAISE EXCEPTION 'Invalid status: %', p_new_status;
    END IF;

    SELECT * INTO v_req FROM payout_requests WHERE id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Payout request not found';
    END IF;

    IF v_req.restaurant_id <> get_user_restaurant_id() AND NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    IF v_req.status NOT IN ('pending', 'approved') THEN
        RAISE EXCEPTION 'Request already processed';
    END IF;

    IF p_new_status = 'paid' THEN
        PERFORM apply_wallet_transaction(
            v_req.wallet_id,
            'payout',
            v_req.amount,
            'payout',
            v_req.id,
            format('Payout to rider %s', v_req.rider_id),
            'payout-' || v_req.id::text,
            auth.uid()
        );
    END IF;

    UPDATE payout_requests SET
        status = p_new_status,
        admin_notes = COALESCE(p_admin_notes, admin_notes),
        processed_by = auth.uid(),
        processed_at = NOW()
    WHERE id = p_request_id;

    RETURN jsonb_build_object(
        'request_id', p_request_id,
        'status', p_new_status
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- FCM push trigger (best-effort via pg_net)
-- Requires: CREATE EXTENSION IF NOT EXISTS pg_net;
-- Set secret once in SQL:
--   INSERT INTO vault.secrets (name, secret)
--   VALUES ('service_role_key', '<your-service-role-key>');
-- Or configure Database Webhook in Supabase Dashboard (recommended).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION dispatch_push_notification()
RETURNS TRIGGER AS $$
DECLARE
    v_url TEXT;
    v_auth TEXT;
    v_body JSONB;
BEGIN
    -- Project URL — update if you migrate Supabase projects.
    v_url := 'https://fbuksylxoilwrnmupngw.supabase.co/functions/v1/send-push-notification';

    BEGIN
        SELECT decrypted_secret INTO v_auth
        FROM vault.decrypted_secrets
        WHERE name = 'service_role_key'
        LIMIT 1;
    EXCEPTION WHEN OTHERS THEN
        v_auth := NULL;
    END;

    IF v_auth IS NULL THEN
        RETURN NEW;
    END IF;

    v_body := jsonb_build_object(
        'type', 'INSERT',
        'table', 'notifications',
        'record', jsonb_build_object(
            'id', NEW.id,
            'recipient_type', NEW.recipient_type,
            'recipient_id', NEW.recipient_id,
            'title', NEW.title,
            'body', NEW.body,
            'notification_type', NEW.notification_type
        )
    );

    BEGIN
        PERFORM net.http_post(
            url := v_url,
            headers := jsonb_build_object(
                'Content-Type', 'application/json',
                'Authorization', 'Bearer ' || v_auth
            ),
            body := v_body
        );
    EXCEPTION WHEN OTHERS THEN
        NULL;
    END;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_notifications_push ON notifications;
CREATE TRIGGER trg_notifications_push
    AFTER INSERT ON notifications
    FOR EACH ROW EXECUTE FUNCTION dispatch_push_notification();

GRANT EXECUTE ON FUNCTION get_rider_wallet_summary(UUID) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_rider_wallet_transactions(UUID, INT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION request_rider_payout(UUID, DECIMAL, TEXT, JSONB, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_restaurant_payout_requests(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION process_payout_request(UUID, TEXT, TEXT) TO authenticated;
