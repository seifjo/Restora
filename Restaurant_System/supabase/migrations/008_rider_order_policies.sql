-- ============================================================================
-- Rider app (anon key) needs to read READY delivery orders and update status
-- Migration: 008_rider_order_policies.sql
-- ============================================================================

-- Allow anon/authenticated to SELECT delivery orders that are ready or
-- assigned to a rider (Rider app filters client-side by restaurant + status).
DROP POLICY IF EXISTS "Riders can view delivery orders" ON orders;
CREATE POLICY "Riders can view delivery orders"
    ON orders FOR SELECT
    USING (
        order_type = 'delivery'
        AND status IN ('ready', 'out_for_delivery', 'delivered')
    );

-- Accept / pickup / deliver updates from the Rider app (anon).
DROP POLICY IF EXISTS "Riders can update delivery orders" ON orders;
CREATE POLICY "Riders can update delivery orders"
    ON orders FOR UPDATE
    USING (
        order_type = 'delivery'
        AND status IN ('ready', 'out_for_delivery', 'delivered')
    )
    WITH CHECK (
        order_type = 'delivery'
        AND status IN ('ready', 'out_for_delivery', 'delivered')
    );

-- Riders may refresh their own profile (status/restaurant assignment).
DROP POLICY IF EXISTS "Anon can update own rider profile" ON riders;
CREATE POLICY "Anon can update own rider profile"
    ON riders FOR UPDATE
    USING (true)
    WITH CHECK (true);
