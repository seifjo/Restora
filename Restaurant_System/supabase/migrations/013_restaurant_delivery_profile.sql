-- ============================================================================
-- Phase 2 — Restaurant & product delivery profile extensions
-- Migration: 013_restaurant_delivery_profile.sql
-- ============================================================================

-- ---------------------------------------------------------------------------
-- RESTAURANTS — customer-facing profile & delivery settings
-- ---------------------------------------------------------------------------
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS cover_image TEXT;
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS description TEXT;
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS latitude DECIMAL(10, 7);
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS longitude DECIMAL(10, 7);
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS opening_hours JSONB NOT NULL DEFAULT '{}';
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS delivery_radius_km DECIMAL(8, 2);
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS delivery_fee DECIMAL(12, 2) NOT NULL DEFAULT 0.00;
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS minimum_order DECIMAL(12, 2) NOT NULL DEFAULT 0.00;
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS average_rating DECIMAL(3, 2) NOT NULL DEFAULT 0.00;
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS rating_count INTEGER NOT NULL DEFAULT 0;
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS is_featured BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE restaurants ADD COLUMN IF NOT EXISTS availability_status TEXT NOT NULL DEFAULT 'open';

ALTER TABLE restaurants DROP CONSTRAINT IF EXISTS restaurants_availability_status_check;
ALTER TABLE restaurants ADD CONSTRAINT restaurants_availability_status_check CHECK (
    availability_status IN ('open', 'closed', 'busy', 'temporarily_unavailable')
);

-- Extend restaurant lifecycle for admin approval workflow
ALTER TABLE restaurants DROP CONSTRAINT IF EXISTS restaurants_status_check;
ALTER TABLE restaurants ADD CONSTRAINT restaurants_status_check CHECK (
    status IN ('active', 'inactive', 'suspended', 'pending_approval', 'rejected')
);

CREATE INDEX IF NOT EXISTS idx_restaurants_featured
    ON restaurants(is_featured) WHERE is_featured = TRUE AND status = 'active';
CREATE INDEX IF NOT EXISTS idx_restaurants_availability
    ON restaurants(availability_status) WHERE status = 'active';

-- ---------------------------------------------------------------------------
-- PRODUCTS — customer-facing fields
-- ---------------------------------------------------------------------------
ALTER TABLE products ADD COLUMN IF NOT EXISTS discount_price DECIMAL(12, 2);
ALTER TABLE products ADD COLUMN IF NOT EXISTS preparation_time_minutes INTEGER;

ALTER TABLE products DROP CONSTRAINT IF EXISTS products_discount_price_check;
ALTER TABLE products ADD CONSTRAINT products_discount_price_check CHECK (
    discount_price IS NULL OR discount_price >= 0
);

ALTER TABLE products DROP CONSTRAINT IF EXISTS products_prep_time_check;
ALTER TABLE products ADD CONSTRAINT products_prep_time_check CHECK (
    preparation_time_minutes IS NULL OR preparation_time_minutes >= 0
);

CREATE INDEX IF NOT EXISTS idx_products_discount
    ON products(restaurant_id, is_active, is_available)
    WHERE discount_price IS NOT NULL;

-- ---------------------------------------------------------------------------
-- PRODUCT OPTION GROUPS (structured add-on / extras)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS product_option_groups (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    product_id UUID NOT NULL REFERENCES products(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    min_selections INTEGER NOT NULL DEFAULT 0 CHECK (min_selections >= 0),
    max_selections INTEGER CHECK (max_selections IS NULL OR max_selections >= 1),
    is_required BOOLEAN NOT NULL DEFAULT FALSE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_product_option_groups_product
    ON product_option_groups(product_id);

ALTER TABLE product_options ADD COLUMN IF NOT EXISTS group_id UUID
    REFERENCES product_option_groups(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_product_options_group
    ON product_options(group_id) WHERE group_id IS NOT NULL;

-- Backfill option groups from existing group_name values (idempotent)
INSERT INTO product_option_groups (product_id, name, sort_order)
SELECT DISTINCT po.product_id, po.group_name, 0
FROM product_options po
WHERE po.group_name IS NOT NULL
  AND char_length(trim(po.group_name)) > 0
  AND NOT EXISTS (
      SELECT 1 FROM product_option_groups pog
      WHERE pog.product_id = po.product_id AND pog.name = po.group_name
  );

UPDATE product_options po
SET group_id = pog.id
FROM product_option_groups pog
WHERE po.group_id IS NULL
  AND po.product_id = pog.product_id
  AND po.group_name = pog.name;

DROP TRIGGER IF EXISTS trg_product_option_groups_updated_at ON product_option_groups;
CREATE TRIGGER trg_product_option_groups_updated_at
    BEFORE UPDATE ON product_option_groups
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ---------------------------------------------------------------------------
-- RIDERS — fields for driver profile & future auth upgrade
-- ---------------------------------------------------------------------------
ALTER TABLE riders ADD COLUMN IF NOT EXISTS auth_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL;
ALTER TABLE riders ADD COLUMN IF NOT EXISTS email TEXT;
ALTER TABLE riders ADD COLUMN IF NOT EXISTS avatar_url TEXT;
ALTER TABLE riders ADD COLUMN IF NOT EXISTS average_rating DECIMAL(3, 2) NOT NULL DEFAULT 0.00;
ALTER TABLE riders ADD COLUMN IF NOT EXISTS rating_count INTEGER NOT NULL DEFAULT 0;
ALTER TABLE riders ADD COLUMN IF NOT EXISTS total_deliveries INTEGER NOT NULL DEFAULT 0;

CREATE UNIQUE INDEX IF NOT EXISTS uq_riders_auth_user
    ON riders(auth_user_id) WHERE auth_user_id IS NOT NULL;
