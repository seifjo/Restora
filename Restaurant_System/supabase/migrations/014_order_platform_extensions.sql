-- ============================================================================
-- Phase 2 — Order platform extensions + status timeline
-- Migration: 014_order_platform_extensions.sql
--
-- Extends orders for customer app checkout, delivery tracking, scheduling.
-- Preserves existing POS/delivery statuses used by Restora + Delivra.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Relax NOT NULL on POS-only fields (customer orders won't have shift/device)
-- Existing POS rows keep their values — no data loss.
-- ---------------------------------------------------------------------------
ALTER TABLE orders ALTER COLUMN cashier_id DROP NOT NULL;
ALTER TABLE orders ALTER COLUMN shift_id DROP NOT NULL;
ALTER TABLE orders ALTER COLUMN device_id DROP NOT NULL;

-- ---------------------------------------------------------------------------
-- New order columns
-- ---------------------------------------------------------------------------
ALTER TABLE orders ADD COLUMN IF NOT EXISTS customer_id UUID REFERENCES customers(id) ON DELETE SET NULL;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS customer_address_id UUID REFERENCES customer_addresses(id) ON DELETE SET NULL;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS order_source TEXT NOT NULL DEFAULT 'pos';
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivery_fee DECIMAL(12, 2) NOT NULL DEFAULT 0.00;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS coupon_id UUID;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS coupon_code TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS coupon_discount DECIMAL(12, 2) NOT NULL DEFAULT 0.00;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivery_latitude DECIMAL(10, 7);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivery_longitude DECIMAL(10, 7);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS delivery_instructions TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS scheduled_for TIMESTAMPTZ;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS is_scheduled BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS rejected_at TIMESTAMPTZ;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS rejection_reason TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS refunded_at TIMESTAMPTZ;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS refund_amount DECIMAL(12, 2);
ALTER TABLE orders ADD COLUMN IF NOT EXISTS refund_reason TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS driver_arrived_at_restaurant_at TIMESTAMPTZ;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS on_the_way_at TIMESTAMPTZ;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS driver_arrived_at_customer_at TIMESTAMPTZ;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS proof_of_delivery_url TEXT;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS estimated_delivery_at TIMESTAMPTZ;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS preparation_time_minutes INTEGER;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS idempotency_key TEXT;

ALTER TABLE orders DROP CONSTRAINT IF EXISTS orders_order_source_check;
ALTER TABLE orders ADD CONSTRAINT orders_order_source_check CHECK (
    order_source IN ('pos', 'customer_app', 'admin', 'api')
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_orders_idempotency_key
    ON orders(idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_orders_customer
    ON orders(customer_id) WHERE customer_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_orders_scheduled
    ON orders(scheduled_for) WHERE is_scheduled = TRUE;
CREATE INDEX IF NOT EXISTS idx_orders_source
    ON orders(order_source, restaurant_id);

-- ---------------------------------------------------------------------------
-- Expanded order status (full delivery platform lifecycle)
-- Keeps legacy values: draft, out_for_delivery, completed, cancelled
-- ---------------------------------------------------------------------------
ALTER TABLE orders DROP CONSTRAINT IF EXISTS orders_status_check;
ALTER TABLE orders ADD CONSTRAINT orders_status_check CHECK (
    status IN (
        'draft',
        'pending',
        'confirmed',
        'rejected',
        'preparing',
        'ready',
        'driver_assigned',
        'driver_arrived_at_restaurant',
        'out_for_delivery',
        'picked_up',
        'on_the_way',
        'driver_arrived',
        'delivered',
        'completed',
        'cancelled',
        'refunded'
    )
);

-- ---------------------------------------------------------------------------
-- ORDER STATUS EVENTS — immutable timeline
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS order_status_events (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    status TEXT NOT NULL,
    previous_status TEXT,
    actor_type TEXT NOT NULL DEFAULT 'system'
        CHECK (actor_type IN ('customer', 'restaurant', 'driver', 'admin', 'system')),
    actor_id UUID,
    note TEXT,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_order_status_events_order
    ON order_status_events(order_id, created_at ASC);

CREATE INDEX IF NOT EXISTS idx_order_status_events_status
    ON order_status_events(status, created_at DESC);

-- ---------------------------------------------------------------------------
-- Trigger: auto-log status changes on orders
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION log_order_status_change()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM NEW.status THEN
        INSERT INTO order_status_events (
            order_id, status, previous_status, actor_type, metadata
        ) VALUES (
            NEW.id,
            NEW.status,
            OLD.status,
            'system',
            jsonb_build_object(
                'rider_id', NEW.rider_id,
                'order_source', NEW.order_source
            )
        );
    ELSIF TG_OP = 'INSERT' AND NEW.status IS NOT NULL AND NEW.status <> 'draft' THEN
        INSERT INTO order_status_events (order_id, status, actor_type)
        VALUES (NEW.id, NEW.status, 'system');
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_orders_status_event ON orders;
CREATE TRIGGER trg_orders_status_event
    AFTER INSERT OR UPDATE OF status ON orders
    FOR EACH ROW EXECUTE FUNCTION log_order_status_change();

-- Backfill initial events for existing orders (idempotent)
INSERT INTO order_status_events (order_id, status, actor_type, created_at)
SELECT o.id, o.status, 'system', COALESCE(o.updated_at, o.created_at)
FROM orders o
WHERE NOT EXISTS (
    SELECT 1 FROM order_status_events e WHERE e.order_id = o.id
);
