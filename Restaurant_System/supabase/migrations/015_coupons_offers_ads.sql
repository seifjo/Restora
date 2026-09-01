-- ============================================================================
-- Phase 2 — Coupons, offers, advertisements
-- Migration: 015_coupons_offers_ads.sql
-- ============================================================================

-- ---------------------------------------------------------------------------
-- COUPONS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS coupons (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    code TEXT NOT NULL CHECK (char_length(code) >= 3),
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE CASCADE,
    product_id UUID REFERENCES products(id) ON DELETE SET NULL,
    discount_type TEXT NOT NULL CHECK (discount_type IN ('percentage', 'fixed')),
    discount_value DECIMAL(12, 2) NOT NULL CHECK (discount_value > 0),
    min_order_amount DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    max_discount_amount DECIMAL(12, 2),
    usage_limit INTEGER CHECK (usage_limit IS NULL OR usage_limit > 0),
    usage_per_user INTEGER CHECK (usage_per_user IS NULL OR usage_per_user > 0),
    usage_count INTEGER NOT NULL DEFAULT 0,
    starts_at TIMESTAMPTZ,
    expires_at TIMESTAMPTZ,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    description TEXT,
    created_by UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT coupons_date_range_check CHECK (
        starts_at IS NULL OR expires_at IS NULL OR starts_at <= expires_at
    )
);

-- Platform-wide coupons: restaurant_id IS NULL; restaurant-specific: unique per restaurant
CREATE UNIQUE INDEX IF NOT EXISTS uq_coupons_code_platform
    ON coupons(upper(code)) WHERE restaurant_id IS NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_coupons_code_restaurant
    ON coupons(restaurant_id, upper(code)) WHERE restaurant_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_coupons_active
    ON coupons(is_active, starts_at, expires_at);

-- Link orders.coupon_id now that coupons table exists
ALTER TABLE orders DROP CONSTRAINT IF EXISTS orders_coupon_id_fkey;
ALTER TABLE orders ADD CONSTRAINT orders_coupon_id_fkey
    FOREIGN KEY (coupon_id) REFERENCES coupons(id) ON DELETE SET NULL;

-- ---------------------------------------------------------------------------
-- COUPON REDEMPTIONS (audit + per-user limits)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS coupon_redemptions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    coupon_id UUID NOT NULL REFERENCES coupons(id) ON DELETE RESTRICT,
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    customer_id UUID REFERENCES customers(id) ON DELETE SET NULL,
    discount_amount DECIMAL(12, 2) NOT NULL CHECK (discount_amount >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (coupon_id, order_id)
);

CREATE INDEX IF NOT EXISTS idx_coupon_redemptions_coupon
    ON coupon_redemptions(coupon_id);
CREATE INDEX IF NOT EXISTS idx_coupon_redemptions_customer
    ON coupon_redemptions(customer_id, coupon_id);

-- ---------------------------------------------------------------------------
-- OFFERS / PROMOTIONS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS offers (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    product_id UUID REFERENCES products(id) ON DELETE SET NULL,
    title TEXT NOT NULL CHECK (char_length(title) > 0),
    description TEXT,
    offer_type TEXT NOT NULL CHECK (offer_type IN (
        'product_discount', 'restaurant_discount', 'free_delivery',
        'minimum_order', 'featured', 'bundle'
    )),
    discount_percent DECIMAL(5, 2) CHECK (discount_percent IS NULL OR discount_percent > 0),
    discount_amount DECIMAL(12, 2) CHECK (discount_amount IS NULL OR discount_amount >= 0),
    min_order_amount DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
    starts_at TIMESTAMPTZ,
    expires_at TIMESTAMPTZ,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    image_url TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_offers_restaurant_active
    ON offers(restaurant_id, is_active, starts_at, expires_at);

-- ---------------------------------------------------------------------------
-- ADVERTISEMENTS (platform-managed banners)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS advertisements (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    title TEXT NOT NULL CHECK (char_length(title) > 0),
    description TEXT,
    image_url TEXT,
    target_screen TEXT NOT NULL DEFAULT 'home'
        CHECK (target_screen IN ('home', 'restaurants', 'offers', 'product', 'restaurant_detail')),
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE SET NULL,
    product_id UUID REFERENCES products(id) ON DELETE SET NULL,
    action_url TEXT,
    starts_at TIMESTAMPTZ,
    expires_at TIMESTAMPTZ,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_by UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_advertisements_active
    ON advertisements(is_active, target_screen, sort_order);

DROP TRIGGER IF EXISTS trg_coupons_updated_at ON coupons;
CREATE TRIGGER trg_coupons_updated_at
    BEFORE UPDATE ON coupons
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_offers_updated_at ON offers;
CREATE TRIGGER trg_offers_updated_at
    BEFORE UPDATE ON offers
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_advertisements_updated_at ON advertisements;
CREATE TRIGGER trg_advertisements_updated_at
    BEFORE UPDATE ON advertisements
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
