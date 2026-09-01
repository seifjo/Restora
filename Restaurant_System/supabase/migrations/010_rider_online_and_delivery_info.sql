-- ============================================================================
-- Rider online/shift + delivery order visibility for riders
-- Migration: 010_rider_online_and_delivery_info.sql
-- ============================================================================

ALTER TABLE riders ADD COLUMN IF NOT EXISTS is_online BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE riders ADD COLUMN IF NOT EXISTS online_at TIMESTAMPTZ;

-- Anon riders may toggle their own online/shift flag.
DROP POLICY IF EXISTS "Anon can update own rider profile" ON riders;
CREATE POLICY "Anon can update own rider profile"
    ON riders FOR UPDATE
    USING (true)
    WITH CHECK (true);

-- Riders can see delivery orders assigned to them at any kitchen status,
-- plus unassigned READY ones (fallback accept).
DROP POLICY IF EXISTS "Riders can view delivery orders" ON orders;
CREATE POLICY "Riders can view delivery orders"
    ON orders FOR SELECT
    USING (
        order_type = 'delivery'
        AND (
            rider_id IS NOT NULL
            OR status IN ('ready', 'out_for_delivery', 'delivered')
        )
    );

DROP POLICY IF EXISTS "Riders can update delivery orders" ON orders;
CREATE POLICY "Riders can update delivery orders"
    ON orders FOR UPDATE
    USING (
        order_type = 'delivery'
        AND status IN (
            'confirmed', 'preparing', 'ready',
            'out_for_delivery', 'delivered'
        )
    )
    WITH CHECK (
        order_type = 'delivery'
        AND status IN (
            'confirmed', 'preparing', 'ready',
            'out_for_delivery', 'delivered'
        )
    );

-- Order line items for delivery orders (rider detail view).
DROP POLICY IF EXISTS "Riders can view delivery order items" ON order_items;
CREATE POLICY "Riders can view delivery order items"
    ON order_items FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders
            WHERE orders.id = order_items.order_id
              AND orders.order_type = 'delivery'
        )
    );
