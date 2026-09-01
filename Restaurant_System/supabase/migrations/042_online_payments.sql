-- ============================================================================
-- 042: Online card payments (Stripe) and saved payment methods
-- ============================================================================
-- Adds:
--   1. payments extensions  -- provider + provider reference, so an online
--                              charge can be reconciled with Stripe
--   2. customer_payment_methods -- saved cards, stored as Stripe references
--                              only (never raw card data)
--   3. Customer RPCs        -- list / default / remove a saved card, and read
--                              the payment state of an order
--   4. Service RPCs         -- used by the Stripe webhook (service role) to
--                              confirm a charge and sync saved cards
--
-- Reuses existing tables: payments, orders, order_financials, customers.
--
-- Design notes:
--   * The amount charged is never supplied by the client. The edge function
--     reads it from the pending payments row created by create_customer_order.
--   * A charge is only ever marked paid by the Stripe webhook, so a
--     compromised client cannot mark an order as paid.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 1. PAYMENTS: PROVIDER REFERENCES
-- ---------------------------------------------------------------------------
ALTER TABLE payments ADD COLUMN IF NOT EXISTS provider TEXT;
ALTER TABLE payments ADD COLUMN IF NOT EXISTS provider_payment_id TEXT;
ALTER TABLE payments ADD COLUMN IF NOT EXISTS currency TEXT NOT NULL DEFAULT 'usd';
ALTER TABLE payments ADD COLUMN IF NOT EXISTS failure_reason TEXT;
ALTER TABLE payments ADD COLUMN IF NOT EXISTS paid_at TIMESTAMPTZ;

-- The webhook may deliver the same event more than once, so the provider
-- reference has to be unique for the upsert to be idempotent.
CREATE UNIQUE INDEX IF NOT EXISTS uq_payments_provider_payment
    ON payments(provider_payment_id)
    WHERE provider_payment_id IS NOT NULL;

-- ---------------------------------------------------------------------------
-- 2. SAVED PAYMENT METHODS
-- ---------------------------------------------------------------------------
-- Only Stripe references and display metadata are stored. There is
-- deliberately no column that could hold a card number or CVC.
CREATE TABLE IF NOT EXISTS customer_payment_methods (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    customer_id UUID NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
    provider TEXT NOT NULL DEFAULT 'stripe',
    provider_customer_id TEXT NOT NULL,
    provider_payment_method_id TEXT NOT NULL,
    brand TEXT,
    last4 TEXT,
    exp_month INT,
    exp_year INT,
    funding TEXT,
    country TEXT,
    label TEXT,
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_customer_payment_methods_provider_pm
    ON customer_payment_methods(provider_payment_method_id);

CREATE INDEX IF NOT EXISTS idx_customer_payment_methods_customer
    ON customer_payment_methods(customer_id, created_at DESC);

-- At most one default card per customer.
CREATE UNIQUE INDEX IF NOT EXISTS uq_customer_payment_methods_default
    ON customer_payment_methods(customer_id)
    WHERE is_default;

ALTER TABLE customer_payment_methods ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS customer_payment_methods_own ON customer_payment_methods;
CREATE POLICY customer_payment_methods_own ON customer_payment_methods
    FOR ALL
    USING (customer_id = get_customer_id())
    WITH CHECK (customer_id = get_customer_id());

-- Agents need to see that a card exists to resolve billing questions. The
-- columns hold no sensitive data beyond the brand and last four digits.
DROP POLICY IF EXISTS customer_payment_methods_support_read ON customer_payment_methods;
CREATE POLICY customer_payment_methods_support_read ON customer_payment_methods
    FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

GRANT SELECT, UPDATE, DELETE ON customer_payment_methods TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. CUSTOMER-FACING RPCS
-- ---------------------------------------------------------------------------

-- Saved cards for the signed-in customer, default first.
CREATE OR REPLACE FUNCTION list_my_payment_methods()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_customer_id UUID := get_customer_id();
    v_rows JSONB;
BEGIN
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Sign in to view your cards';
    END IF;

    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'is_default') DESC,
                                       (x->>'created_at') DESC), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT jsonb_build_object(
            'id', pm.id,
            'brand', pm.brand,
            'last4', pm.last4,
            'exp_month', pm.exp_month,
            'exp_year', pm.exp_year,
            'funding', pm.funding,
            'country', pm.country,
            'label', pm.label,
            'is_default', pm.is_default,
            'created_at', pm.created_at,
            'is_expired', (
                pm.exp_year IS NOT NULL AND pm.exp_month IS NOT NULL
                AND make_date(pm.exp_year, pm.exp_month, 1)
                    + INTERVAL '1 month' <= NOW()
            )
        ) AS x
        FROM customer_payment_methods pm
        WHERE pm.customer_id = v_customer_id
    ) s;

    RETURN jsonb_build_object('payment_methods', v_rows);
END;
$$;

-- Promote one card to default.
CREATE OR REPLACE FUNCTION set_default_payment_method(p_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_customer_id UUID := get_customer_id();
BEGIN
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Sign in to manage your cards';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM customer_payment_methods
        WHERE id = p_id AND customer_id = v_customer_id
    ) THEN
        RAISE EXCEPTION 'Card not found';
    END IF;

    -- Demote before promoting: a single combined UPDATE can trip the partial
    -- unique index depending on the order rows are visited in.
    UPDATE customer_payment_methods
    SET is_default = FALSE
    WHERE customer_id = v_customer_id AND is_default;

    UPDATE customer_payment_methods
    SET is_default = TRUE
    WHERE id = p_id;

    RETURN jsonb_build_object('id', p_id, 'is_default', TRUE);
END;
$$;

-- Forget a card. The Stripe payment method is detached by the edge function;
-- this only removes the local reference.
CREATE OR REPLACE FUNCTION delete_my_payment_method(p_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_customer_id UUID := get_customer_id();
    v_pm TEXT;
    v_was_default BOOLEAN;
BEGIN
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Sign in to manage your cards';
    END IF;

    SELECT provider_payment_method_id, is_default
    INTO v_pm, v_was_default
    FROM customer_payment_methods
    WHERE id = p_id AND customer_id = v_customer_id;

    IF v_pm IS NULL THEN
        RAISE EXCEPTION 'Card not found';
    END IF;

    DELETE FROM customer_payment_methods WHERE id = p_id;

    -- Keep exactly one default so checkout always has a preselected card.
    IF v_was_default THEN
        UPDATE customer_payment_methods
        SET is_default = TRUE
        WHERE id = (
            SELECT id FROM customer_payment_methods
            WHERE customer_id = v_customer_id
            ORDER BY created_at DESC
            LIMIT 1
        );
    END IF;

    RETURN jsonb_build_object('deleted', TRUE,
                              'provider_payment_method_id', v_pm);
END;
$$;

-- Payment state of one of the caller's own orders, so the app can show
-- "paid" / "awaiting payment" and offer a retry.
CREATE OR REPLACE FUNCTION get_my_order_payment(p_order_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_customer_id UUID := get_customer_id();
    v_row RECORD;
BEGIN
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Sign in to view this order';
    END IF;

    SELECT p.id, p.method, p.amount, p.currency, p.status,
           p.provider, p.provider_payment_id, p.paid_at, p.failure_reason,
           o.order_number
    INTO v_row
    FROM payments p
    JOIN orders o ON o.id = p.order_id
    WHERE p.order_id = p_order_id
      AND o.customer_id = v_customer_id
    ORDER BY p.created_at DESC
    LIMIT 1;

    IF v_row IS NULL THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    RETURN jsonb_build_object(
        'found', TRUE,
        'payment_id', v_row.id,
        'order_number', v_row.order_number,
        'method', v_row.method,
        'amount', v_row.amount,
        'currency', v_row.currency,
        'status', v_row.status,
        'provider', v_row.provider,
        'provider_payment_id', v_row.provider_payment_id,
        'paid_at', v_row.paid_at,
        'failure_reason', v_row.failure_reason,
        -- Only online charges need settling in the app. `method` alone cannot
        -- tell us that, because 'card' also covers paying the rider by card on
        -- delivery; the provider is set only when an online intent was created.
        'requires_payment', v_row.provider IS NOT NULL AND v_row.status <> 'paid'
    );
END;
$$;

GRANT EXECUTE ON FUNCTION list_my_payment_methods TO authenticated;
GRANT EXECUTE ON FUNCTION set_default_payment_method TO authenticated;
GRANT EXECUTE ON FUNCTION delete_my_payment_method TO authenticated;
GRANT EXECUTE ON FUNCTION get_my_order_payment TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. SERVICE-ROLE RPCS (Stripe webhook / edge functions)
-- ---------------------------------------------------------------------------
-- These are intentionally NOT granted to `authenticated`: only the edge
-- functions, which run with the service role, may settle a payment.

-- Attach a provider reference to the pending payment row of an order and
-- return the exact amount to charge. The amount always comes from the
-- database, never from the caller.
CREATE OR REPLACE FUNCTION attach_order_payment_intent(
    p_order_id UUID,
    p_provider TEXT,
    p_provider_payment_id TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_payment_id UUID;
    v_amount DECIMAL(12, 2);
    v_currency TEXT;
BEGIN
    SELECT id, amount, currency
    INTO v_payment_id, v_amount, v_currency
    FROM payments
    WHERE order_id = p_order_id
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_payment_id IS NULL THEN
        RAISE EXCEPTION 'No payment row for order %', p_order_id;
    END IF;

    UPDATE payments
    SET provider = p_provider,
        provider_payment_id = p_provider_payment_id
    WHERE id = v_payment_id;

    RETURN jsonb_build_object(
        'payment_id', v_payment_id,
        'amount', v_amount,
        'currency', v_currency
    );
END;
$$;

-- Settle a charge. Called only from the Stripe webhook, which is the single
-- source of truth for whether money actually moved.
CREATE OR REPLACE FUNCTION settle_order_payment(
    p_provider_payment_id TEXT,
    p_status TEXT,
    p_failure_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_order_id UUID;
    v_paid BOOLEAN := p_status = 'paid';
BEGIN
    IF p_status NOT IN ('pending', 'paid', 'failed', 'refunded') THEN
        RAISE EXCEPTION 'Invalid payment status %', p_status;
    END IF;

    UPDATE payments
    SET status = p_status,
        failure_reason = p_failure_reason,
        paid_at = CASE WHEN v_paid THEN NOW() ELSE paid_at END
    WHERE provider_payment_id = p_provider_payment_id
    RETURNING order_id INTO v_order_id;

    IF v_order_id IS NULL THEN
        RETURN jsonb_build_object('updated', FALSE);
    END IF;

    -- Mirror onto order_financials when a row already exists, so merchant and
    -- admin reporting agree with the payment record.
    UPDATE order_financials
    SET payment_status = CASE WHEN v_paid THEN 'paid' ELSE payment_status END
    WHERE order_id = v_order_id;

    -- Guard the notification: a failure here would make the webhook return an
    -- error and Stripe would retry an already-settled payment.
    IF v_paid THEN
        PERFORM enqueue_notification(
            'customer', o.customer_id,
            'Payment received',
            'We received your payment for order #' || o.order_number || '.',
            'payment_received', 'order', v_order_id
        )
        FROM orders o
        WHERE o.id = v_order_id AND o.customer_id IS NOT NULL;
    END IF;

    RETURN jsonb_build_object('updated', TRUE, 'order_id', v_order_id);
END;
$$;

-- Record (or refresh) a saved card after Stripe confirms it was attached.
CREATE OR REPLACE FUNCTION upsert_customer_payment_method(
    p_customer_id UUID,
    p_provider_customer_id TEXT,
    p_provider_payment_method_id TEXT,
    p_brand TEXT DEFAULT NULL,
    p_last4 TEXT DEFAULT NULL,
    p_exp_month INT DEFAULT NULL,
    p_exp_year INT DEFAULT NULL,
    p_funding TEXT DEFAULT NULL,
    p_country TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_id UUID;
    v_first BOOLEAN;
BEGIN
    SELECT NOT EXISTS (
        SELECT 1 FROM customer_payment_methods WHERE customer_id = p_customer_id
    ) INTO v_first;

    INSERT INTO customer_payment_methods (
        customer_id, provider, provider_customer_id,
        provider_payment_method_id, brand, last4,
        exp_month, exp_year, funding, country, is_default
    ) VALUES (
        p_customer_id, 'stripe', p_provider_customer_id,
        p_provider_payment_method_id, p_brand, p_last4,
        p_exp_month, p_exp_year, p_funding, p_country, v_first
    )
    ON CONFLICT (provider_payment_method_id) DO UPDATE SET
        brand = EXCLUDED.brand,
        last4 = EXCLUDED.last4,
        exp_month = EXCLUDED.exp_month,
        exp_year = EXCLUDED.exp_year,
        funding = EXCLUDED.funding,
        country = EXCLUDED.country
    RETURNING id INTO v_id;

    RETURN jsonb_build_object('id', v_id, 'is_default', v_first);
END;
$$;

-- Postgres grants EXECUTE to PUBLIC on new functions, and `authenticated`
-- inherits that. Revoking from PUBLIC is what actually locks these down;
-- revoking only from `authenticated` would leave the PUBLIC grant in place.
REVOKE ALL ON FUNCTION attach_order_payment_intent(UUID, TEXT, TEXT)
    FROM PUBLIC, authenticated, anon;
REVOKE ALL ON FUNCTION settle_order_payment(TEXT, TEXT, TEXT)
    FROM PUBLIC, authenticated, anon;
REVOKE ALL ON FUNCTION upsert_customer_payment_method(
    UUID, TEXT, TEXT, TEXT, TEXT, INT, INT, TEXT, TEXT)
    FROM PUBLIC, authenticated, anon;

GRANT EXECUTE ON FUNCTION attach_order_payment_intent(UUID, TEXT, TEXT)
    TO service_role;
GRANT EXECUTE ON FUNCTION settle_order_payment(TEXT, TEXT, TEXT)
    TO service_role;
GRANT EXECUTE ON FUNCTION upsert_customer_payment_method(
    UUID, TEXT, TEXT, TEXT, TEXT, INT, INT, TEXT, TEXT) TO service_role;
