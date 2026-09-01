-- ============================================================================
-- Phase 2 — Wallets, order financials, commission settings
-- Migration: 016_wallets_financials.sql
--
-- All monetary calculations must be persisted here — never UI-only.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- COMMISSION / FEE SETTINGS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS commission_settings (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    scope_type TEXT NOT NULL CHECK (scope_type IN ('platform_default', 'restaurant')),
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE CASCADE,
    restaurant_commission_rate DECIMAL(5, 2) NOT NULL DEFAULT 0.00
        CHECK (restaurant_commission_rate >= 0 AND restaurant_commission_rate <= 100),
    driver_commission_rate DECIMAL(5, 2) NOT NULL DEFAULT 0.00
        CHECK (driver_commission_rate >= 0 AND driver_commission_rate <= 100),
    platform_fee_rate DECIMAL(5, 2) NOT NULL DEFAULT 0.00
        CHECK (platform_fee_rate >= 0 AND platform_fee_rate <= 100),
    default_delivery_fee DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'USD',
    effective_from TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT commission_settings_scope_check CHECK (
        (scope_type = 'platform_default' AND restaurant_id IS NULL)
        OR (scope_type = 'restaurant' AND restaurant_id IS NOT NULL)
    )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_commission_platform_default
    ON commission_settings(scope_type)
    WHERE scope_type = 'platform_default' AND is_active = TRUE;

CREATE INDEX IF NOT EXISTS idx_commission_restaurant
    ON commission_settings(restaurant_id) WHERE restaurant_id IS NOT NULL;

-- Seed platform default if none exists
INSERT INTO commission_settings (
    scope_type, restaurant_commission_rate, driver_commission_rate,
    platform_fee_rate, default_delivery_fee
)
SELECT 'platform_default', 10.00, 80.00, 5.00, 0.00
WHERE NOT EXISTS (
    SELECT 1 FROM commission_settings WHERE scope_type = 'platform_default'
);

-- ---------------------------------------------------------------------------
-- WALLETS (customer, restaurant, driver, platform)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS wallets (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    owner_type TEXT NOT NULL CHECK (owner_type IN ('customer', 'restaurant', 'driver', 'platform')),
    owner_id UUID NOT NULL,
    balance DECIMAL(14, 2) NOT NULL DEFAULT 0.00 CHECK (balance >= 0),
    currency TEXT NOT NULL DEFAULT 'USD',
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'frozen', 'closed')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (owner_type, owner_id)
);

CREATE INDEX IF NOT EXISTS idx_wallets_owner ON wallets(owner_type, owner_id);

-- Platform wallet singleton
INSERT INTO wallets (owner_type, owner_id, balance)
SELECT 'platform', '00000000-0000-0000-0000-000000000001'::uuid, 0.00
WHERE NOT EXISTS (
    SELECT 1 FROM wallets WHERE owner_type = 'platform'
);

-- ---------------------------------------------------------------------------
-- WALLET TRANSACTIONS (immutable ledger)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS wallet_transactions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    wallet_id UUID NOT NULL REFERENCES wallets(id) ON DELETE RESTRICT,
    transaction_type TEXT NOT NULL CHECK (transaction_type IN (
        'credit', 'debit', 'refund', 'earning', 'withdrawal',
        'commission', 'adjustment', 'payout'
    )),
    amount DECIMAL(14, 2) NOT NULL CHECK (amount > 0),
    balance_before DECIMAL(14, 2) NOT NULL,
    balance_after DECIMAL(14, 2) NOT NULL,
    reference_type TEXT CHECK (reference_type IN (
        'order', 'payout', 'admin', 'refund', 'top_up', 'withdrawal'
    )),
    reference_id UUID,
    description TEXT,
    metadata JSONB NOT NULL DEFAULT '{}',
    idempotency_key TEXT,
    created_by UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_wallet_tx_idempotency
    ON wallet_transactions(idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_wallet_transactions_wallet
    ON wallet_transactions(wallet_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_wallet_transactions_reference
    ON wallet_transactions(reference_type, reference_id);

-- ---------------------------------------------------------------------------
-- ORDER FINANCIALS (per-order breakdown — source of truth for revenue split)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS order_financials (
    order_id UUID PRIMARY KEY REFERENCES orders(id) ON DELETE CASCADE,
    subtotal DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    discount_amount DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    coupon_discount DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    delivery_fee DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    tax_amount DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    total DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    restaurant_commission_rate DECIMAL(5, 2) NOT NULL DEFAULT 0.00,
    restaurant_commission DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    restaurant_earnings DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    driver_earnings DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    platform_fee DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    platform_revenue DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    payment_method TEXT,
    payment_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (payment_status IN ('pending', 'paid', 'failed', 'refunded', 'partial_refund')),
    refund_amount DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    currency TEXT NOT NULL DEFAULT 'USD',
    calculated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB NOT NULL DEFAULT '{}'
);

CREATE INDEX IF NOT EXISTS idx_order_financials_payment_status
    ON order_financials(payment_status);

-- ---------------------------------------------------------------------------
-- Atomic wallet credit/debit (prevents duplicate transactions)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION apply_wallet_transaction(
    p_wallet_id UUID,
    p_type TEXT,
    p_amount DECIMAL,
    p_reference_type TEXT DEFAULT NULL,
    p_reference_id UUID DEFAULT NULL,
    p_description TEXT DEFAULT NULL,
    p_idempotency_key TEXT DEFAULT NULL,
    p_created_by UUID DEFAULT NULL
)
RETURNS UUID AS $$
DECLARE
    v_wallet wallets%ROWTYPE;
    v_tx_id UUID;
    v_balance_before DECIMAL(14, 2);
    v_balance_after DECIMAL(14, 2);
    v_is_credit BOOLEAN;
BEGIN
    IF p_idempotency_key IS NOT NULL THEN
        SELECT id INTO v_tx_id FROM wallet_transactions
        WHERE idempotency_key = p_idempotency_key;
        IF FOUND THEN RETURN v_tx_id; END IF;
    END IF;

    v_is_credit := p_type IN ('credit', 'refund', 'earning', 'adjustment');

    SELECT * INTO v_wallet FROM wallets WHERE id = p_wallet_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Wallet not found: %', p_wallet_id;
    END IF;
    IF v_wallet.status <> 'active' THEN
        RAISE EXCEPTION 'Wallet is not active';
    END IF;

    v_balance_before := v_wallet.balance;
    IF v_is_credit THEN
        v_balance_after := v_balance_before + p_amount;
    ELSE
        IF v_balance_before < p_amount THEN
            RAISE EXCEPTION 'Insufficient wallet balance';
        END IF;
        v_balance_after := v_balance_before - p_amount;
    END IF;

    UPDATE wallets SET balance = v_balance_after, updated_at = NOW()
    WHERE id = p_wallet_id;

    INSERT INTO wallet_transactions (
        wallet_id, transaction_type, amount,
        balance_before, balance_after,
        reference_type, reference_id, description,
        idempotency_key, created_by
    ) VALUES (
        p_wallet_id, p_type, p_amount,
        v_balance_before, v_balance_after,
        p_reference_type, p_reference_id, p_description,
        p_idempotency_key, p_created_by
    ) RETURNING id INTO v_tx_id;

    RETURN v_tx_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_wallets_updated_at ON wallets;
CREATE TRIGGER trg_wallets_updated_at
    BEFORE UPDATE ON wallets
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_commission_settings_updated_at ON commission_settings;
CREATE TRIGGER trg_commission_settings_updated_at
    BEFORE UPDATE ON commission_settings
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
