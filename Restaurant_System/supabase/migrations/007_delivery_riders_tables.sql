-- ============================================================================
-- Delivery / riders / table status / product stock
-- Migration: 007_delivery_riders_tables.sql
-- ============================================================================

-- Riders (permanent ID; restaurant assignment stored separately)
CREATE TABLE IF NOT EXISTS riders (
    id UUID PRIMARY KEY,
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE SET NULL,
    status TEXT NOT NULL DEFAULT 'UNASSIGNED'
        CHECK (status IN ('UNASSIGNED', 'ACTIVE', 'DISABLED')),
    phone TEXT,
    device_id TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    assigned_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_riders_restaurant ON riders(restaurant_id);
CREATE INDEX IF NOT EXISTS idx_riders_status ON riders(status);

ALTER TABLE riders ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view riders in restaurant" ON riders;
CREATE POLICY "Users can view riders in restaurant"
    ON riders FOR SELECT
    USING (
        restaurant_id = get_user_restaurant_id()
        OR restaurant_id IS NULL
    );

DROP POLICY IF EXISTS "Managers can update riders" ON riders;
CREATE POLICY "Managers can update riders"
    ON riders FOR UPDATE
    USING (
        get_user_role() IN ('owner', 'manager')
        OR restaurant_id = get_user_restaurant_id()
    );

DROP POLICY IF EXISTS "Anyone authenticated can register rider" ON riders;
CREATE POLICY "Anyone authenticated can register rider"
    ON riders FOR INSERT
    WITH CHECK (true);

DROP POLICY IF EXISTS "Anon can register unassigned riders" ON riders;
CREATE POLICY "Anon can register unassigned riders"
    ON riders FOR INSERT
    WITH CHECK (status = 'UNASSIGNED' AND restaurant_id IS NULL);

DROP POLICY IF EXISTS "Anon can read own rider by id" ON riders;
CREATE POLICY "Anon can read own rider by id"
    ON riders FOR SELECT
    USING (true);

-- Order delivery fields + expanded status
ALTER TABLE orders ADD COLUMN IF NOT EXISTS rider_id UUID REFERENCES riders(id);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivery_address TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS assigned_at TIMESTAMPTZ;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS picked_up_at TIMESTAMPTZ;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivered_at TIMESTAMPTZ;

-- Expand order status check (drop + recreate)
ALTER TABLE orders DROP CONSTRAINT IF EXISTS orders_status_check;
ALTER TABLE orders ADD CONSTRAINT orders_status_check CHECK (
    status IN (
        'draft', 'confirmed', 'preparing', 'ready',
        'out_for_delivery', 'delivered', 'completed', 'cancelled'
    )
);

-- Product stock quantity
ALTER TABLE products ADD COLUMN IF NOT EXISTS stock_quantity DECIMAL(12,2) NOT NULL DEFAULT 0;

-- Table statuses: available | occupied | reserved | disabled
ALTER TABLE restaurant_tables DROP CONSTRAINT IF EXISTS restaurant_tables_status_check;
ALTER TABLE restaurant_tables ADD CONSTRAINT restaurant_tables_status_check CHECK (
    status IN ('available', 'occupied', 'reserved', 'disabled')
);
ALTER TABLE restaurant_tables ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_orders_rider ON orders(rider_id);
CREATE INDEX IF NOT EXISTS idx_orders_type_status ON orders(order_type, status);

-- Rider app (anon) — view/update delivery orders
DROP POLICY IF EXISTS "Riders can view delivery orders" ON orders;
CREATE POLICY "Riders can view delivery orders"
    ON orders FOR SELECT
    USING (
        order_type = 'delivery'
        AND status IN ('ready', 'out_for_delivery', 'delivered')
    );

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
