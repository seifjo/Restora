-- ============================================================================
-- Phase 2 — Customer platform tables
-- Migration: 012_customer_platform.sql
--
-- Customer accounts (Supabase Auth), saved addresses, favorites.
-- Does NOT modify existing restaurant/staff tables.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- CUSTOMERS (linked to auth.users — same pattern as profiles for staff)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS customers (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT NOT NULL,
    phone TEXT,
    display_name TEXT NOT NULL CHECK (char_length(display_name) > 0),
    avatar_url TEXT,
    preferred_language TEXT NOT NULL DEFAULT 'en'
        CHECK (preferred_language IN ('en', 'ar')),
    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'suspended', 'blocked', 'pending_verification')),
    email_verified_at TIMESTAMPTZ,
    phone_verified_at TIMESTAMPTZ,
    last_login_at TIMESTAMPTZ,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_customers_email ON customers(email);
CREATE INDEX IF NOT EXISTS idx_customers_phone ON customers(phone) WHERE phone IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_customers_status ON customers(status);

-- ---------------------------------------------------------------------------
-- CUSTOMER ADDRESSES
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS customer_addresses (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    customer_id UUID NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
    label TEXT NOT NULL DEFAULT 'Home',
    address_line TEXT NOT NULL CHECK (char_length(address_line) > 0),
    address_line2 TEXT,
    city TEXT,
    state TEXT,
    postal_code TEXT,
    country TEXT NOT NULL DEFAULT 'US',
    latitude DECIMAL(10, 7),
    longitude DECIMAL(10, 7),
    delivery_instructions TEXT,
    contact_phone TEXT,
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_customer_addresses_customer
    ON customer_addresses(customer_id);
CREATE INDEX IF NOT EXISTS idx_customer_addresses_default
    ON customer_addresses(customer_id) WHERE is_default = TRUE;

-- Only one default address per customer
CREATE UNIQUE INDEX IF NOT EXISTS uq_customer_addresses_one_default
    ON customer_addresses(customer_id)
    WHERE is_default = TRUE;

-- ---------------------------------------------------------------------------
-- CUSTOMER FAVORITES (restaurants or products)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS customer_favorites (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    customer_id UUID NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
    favorite_type TEXT NOT NULL CHECK (favorite_type IN ('restaurant', 'product')),
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE CASCADE,
    product_id UUID REFERENCES products(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT customer_favorites_target_check CHECK (
        (favorite_type = 'restaurant' AND restaurant_id IS NOT NULL AND product_id IS NULL)
        OR (favorite_type = 'product' AND product_id IS NOT NULL)
    )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_customer_fav_restaurant
    ON customer_favorites(customer_id, restaurant_id)
    WHERE favorite_type = 'restaurant';

CREATE UNIQUE INDEX IF NOT EXISTS uq_customer_fav_product
    ON customer_favorites(customer_id, product_id)
    WHERE favorite_type = 'product';

CREATE INDEX IF NOT EXISTS idx_customer_favorites_customer
    ON customer_favorites(customer_id);

-- ---------------------------------------------------------------------------
-- updated_at triggers (reuse function from 001_initial_schema.sql)
-- ---------------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_customers_updated_at ON customers;
CREATE TRIGGER trg_customers_updated_at
    BEFORE UPDATE ON customers
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_customer_addresses_updated_at ON customer_addresses;
CREATE TRIGGER trg_customer_addresses_updated_at
    BEFORE UPDATE ON customer_addresses
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
