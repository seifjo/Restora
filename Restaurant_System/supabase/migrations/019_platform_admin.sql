-- ============================================================================
-- Phase 2 — Platform admin & helper functions
-- Migration: 019_platform_admin.sql
-- ============================================================================

-- ---------------------------------------------------------------------------
-- PLATFORM ADMINS (master dashboard users)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS platform_admins (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT NOT NULL,
    display_name TEXT NOT NULL CHECK (char_length(display_name) > 0),
    role TEXT NOT NULL DEFAULT 'admin'
        CHECK (role IN ('super_admin', 'admin')),
    status TEXT NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'suspended', 'disabled')),
    permissions JSONB NOT NULL DEFAULT '[]',
    last_login_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_platform_admins_status ON platform_admins(status);

-- ---------------------------------------------------------------------------
-- RESTAURANT APPLICATIONS (onboarding / approval workflow)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS restaurant_applications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    applicant_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    restaurant_name TEXT NOT NULL CHECK (char_length(restaurant_name) > 0),
    owner_name TEXT NOT NULL,
    email TEXT NOT NULL,
    phone TEXT,
    address TEXT,
    city TEXT,
    description TEXT,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'approved', 'rejected', 'withdrawn')),
    reviewed_by UUID REFERENCES platform_admins(id) ON DELETE SET NULL,
    reviewed_at TIMESTAMPTZ,
    rejection_reason TEXT,
    approved_restaurant_id UUID REFERENCES restaurants(id) ON DELETE SET NULL,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_restaurant_applications_status
    ON restaurant_applications(status, created_at DESC);

-- ---------------------------------------------------------------------------
-- DRIVER APPLICATIONS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS driver_applications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    applicant_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    rider_id UUID REFERENCES riders(id) ON DELETE SET NULL,
    full_name TEXT NOT NULL,
    email TEXT,
    phone TEXT NOT NULL,
    vehicle_type TEXT,
    license_number TEXT,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'approved', 'rejected', 'withdrawn')),
    reviewed_by UUID REFERENCES platform_admins(id) ON DELETE SET NULL,
    reviewed_at TIMESTAMPTZ,
    rejection_reason TEXT,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_driver_applications_status
    ON driver_applications(status, created_at DESC);

-- ---------------------------------------------------------------------------
-- HELPER FUNCTIONS (used by RLS in 020)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION is_platform_admin()
RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1 FROM platform_admins
        WHERE id = auth.uid() AND status = 'active'
    );
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION is_super_admin()
RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1 FROM platform_admins
        WHERE id = auth.uid() AND status = 'active' AND role = 'super_admin'
    );
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION get_customer_id()
RETURNS UUID AS $$
    SELECT id FROM customers
    WHERE id = auth.uid() AND status = 'active';
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION get_rider_id_for_auth()
RETURNS UUID AS $$
    SELECT id FROM riders
    WHERE auth_user_id = auth.uid()
    LIMIT 1;
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- Customer signup: create profile + wallet after auth.users insert
CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.raw_user_meta_data->>'user_type' = 'customer' THEN
        INSERT INTO customers (id, email, display_name, phone)
        VALUES (
            NEW.id,
            COALESCE(NEW.email, ''),
            COALESCE(
                NEW.raw_user_meta_data->>'display_name',
                split_part(COALESCE(NEW.email, NEW.id::text), '@', 1)
            ),
            NEW.raw_user_meta_data->>'phone'
        )
        ON CONFLICT (id) DO NOTHING;

        INSERT INTO wallets (owner_type, owner_id)
        VALUES ('customer', NEW.id)
        ON CONFLICT (owner_type, owner_id) DO NOTHING;
    END IF;
    -- Staff profiles are still created by owner/manager during staff setup.
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_platform_admins_updated_at ON platform_admins;
CREATE TRIGGER trg_platform_admins_updated_at
    BEFORE UPDATE ON platform_admins
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_restaurant_applications_updated_at ON restaurant_applications;
CREATE TRIGGER trg_restaurant_applications_updated_at
    BEFORE UPDATE ON restaurant_applications
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

DROP TRIGGER IF EXISTS trg_driver_applications_updated_at ON driver_applications;
CREATE TRIGGER trg_driver_applications_updated_at
    BEFORE UPDATE ON driver_applications
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- Seed new permission keys for platform features (restaurant-scoped permissions)
INSERT INTO permissions (key, description, category) VALUES
    ('branches.manage', 'Manage restaurant branches', 'Branches'),
    ('insights.view', 'View smart insights and forecasts', 'Reports'),
    ('coupons.manage', 'Manage coupons and promotions', 'Marketing'),
    ('offers.manage', 'Manage offers and campaigns', 'Marketing')
ON CONFLICT (key) DO NOTHING;
