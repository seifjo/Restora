-- ============================================================================
-- Sync + RLS fixes for orders/tables/activity_logs/profiles
-- Migration: 009_sync_rls_fixes.sql
-- ============================================================================

-- Allow authenticated users to insert their own profile (needed for sync bootstrap).
DROP POLICY IF EXISTS "Users can insert own profile" ON profiles;
CREATE POLICY "Users can insert own profile"
    ON profiles FOR INSERT
    WITH CHECK (id = auth.uid());

-- Catalog sync: any restaurant member can upsert tables (not only tables.manage).
DROP POLICY IF EXISTS "Restaurant members can insert tables" ON restaurant_tables;
CREATE POLICY "Restaurant members can insert tables"
    ON restaurant_tables FOR INSERT
    WITH CHECK (restaurant_id = get_user_restaurant_id());

DROP POLICY IF EXISTS "Restaurant members can update tables" ON restaurant_tables;
CREATE POLICY "Restaurant members can update tables"
    ON restaurant_tables FOR UPDATE
    USING (restaurant_id = get_user_restaurant_id())
    WITH CHECK (restaurant_id = get_user_restaurant_id());

-- Activity log upsert needs UPDATE (PostgREST upsert).
DROP POLICY IF EXISTS "Users can update activity logs in restaurant" ON activity_logs;
CREATE POLICY "Users can update activity logs in restaurant"
    ON activity_logs FOR UPDATE
    USING (restaurant_id = get_user_restaurant_id())
    WITH CHECK (restaurant_id = get_user_restaurant_id());

-- Ensure product stock column exists (idempotent).
ALTER TABLE products ADD COLUMN IF NOT EXISTS stock_quantity DECIMAL(12,2) NOT NULL DEFAULT 0;
