-- ============================================================================
-- Phase 2 — Reviews & rider live location
-- Migration: 017_reviews_rider_tracking.sql
-- ============================================================================

-- ---------------------------------------------------------------------------
-- REVIEWS (restaurant, order experience, driver)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS reviews (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    customer_id UUID NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
    review_type TEXT NOT NULL CHECK (review_type IN ('restaurant', 'order', 'driver')),
    target_restaurant_id UUID REFERENCES restaurants(id) ON DELETE SET NULL,
    target_rider_id UUID REFERENCES riders(id) ON DELETE SET NULL,
    rating INTEGER NOT NULL CHECK (rating >= 1 AND rating <= 5),
    comment TEXT,
    is_visible BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (order_id, customer_id, review_type)
);

CREATE INDEX IF NOT EXISTS idx_reviews_restaurant
    ON reviews(target_restaurant_id, created_at DESC)
    WHERE review_type = 'restaurant';

CREATE INDEX IF NOT EXISTS idx_reviews_rider
    ON reviews(target_rider_id, created_at DESC)
    WHERE review_type = 'driver';

CREATE INDEX IF NOT EXISTS idx_reviews_customer
    ON reviews(customer_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- RIDER LOCATIONS (current position — one row per rider, upserted)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS rider_locations (
    rider_id UUID PRIMARY KEY REFERENCES riders(id) ON DELETE CASCADE,
    latitude DECIMAL(10, 7) NOT NULL,
    longitude DECIMAL(10, 7) NOT NULL,
    accuracy_meters DECIMAL(8, 2),
    heading DECIMAL(6, 2),
    speed_mps DECIMAL(8, 2),
    is_on_active_delivery BOOLEAN NOT NULL DEFAULT FALSE,
    active_order_id UUID REFERENCES orders(id) ON DELETE SET NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_rider_locations_active_order
    ON rider_locations(active_order_id) WHERE active_order_id IS NOT NULL;

-- ---------------------------------------------------------------------------
-- RIDER LOCATION HISTORY (for route replay / audit — sampled points)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS rider_location_history (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    rider_id UUID NOT NULL REFERENCES riders(id) ON DELETE CASCADE,
    order_id UUID REFERENCES orders(id) ON DELETE SET NULL,
    latitude DECIMAL(10, 7) NOT NULL,
    longitude DECIMAL(10, 7) NOT NULL,
    accuracy_meters DECIMAL(8, 2),
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_rider_location_history_order
    ON rider_location_history(order_id, recorded_at ASC)
    WHERE order_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_rider_location_history_rider
    ON rider_location_history(rider_id, recorded_at DESC);

-- Prune helper: keep last 7 days of history (call from cron/edge function)
-- Not auto-deleted here to avoid surprise data loss in migration.

-- ---------------------------------------------------------------------------
-- Update restaurant/rider aggregate ratings when review inserted
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION update_aggregate_ratings_on_review()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.review_type = 'restaurant' AND NEW.target_restaurant_id IS NOT NULL THEN
        UPDATE restaurants SET
            average_rating = (
                SELECT ROUND(AVG(rating)::numeric, 2)
                FROM reviews
                WHERE target_restaurant_id = NEW.target_restaurant_id
                  AND review_type = 'restaurant' AND is_visible = TRUE
            ),
            rating_count = (
                SELECT COUNT(*) FROM reviews
                WHERE target_restaurant_id = NEW.target_restaurant_id
                  AND review_type = 'restaurant' AND is_visible = TRUE
            )
        WHERE id = NEW.target_restaurant_id;
    ELSIF NEW.review_type = 'driver' AND NEW.target_rider_id IS NOT NULL THEN
        UPDATE riders SET
            average_rating = (
                SELECT ROUND(AVG(rating)::numeric, 2)
                FROM reviews
                WHERE target_rider_id = NEW.target_rider_id
                  AND review_type = 'driver' AND is_visible = TRUE
            ),
            rating_count = (
                SELECT COUNT(*) FROM reviews
                WHERE target_rider_id = NEW.target_rider_id
                  AND review_type = 'driver' AND is_visible = TRUE
            )
        WHERE id = NEW.target_rider_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_reviews_aggregate ON reviews;
CREATE TRIGGER trg_reviews_aggregate
    AFTER INSERT OR UPDATE OF rating, is_visible ON reviews
    FOR EACH ROW EXECUTE FUNCTION update_aggregate_ratings_on_review();

DROP TRIGGER IF EXISTS trg_reviews_updated_at ON reviews;
CREATE TRIGGER trg_reviews_updated_at
    BEFORE UPDATE ON reviews
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
