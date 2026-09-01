-- ============================================================================
-- Restaurant branding storage fix
-- Migration: 026_restaurant_assets_branding.sql
-- ============================================================================

-- Upsert requires UPDATE on restaurant-assets (INSERT policy existed only).
DROP POLICY IF EXISTS "Authenticated users can update restaurant assets" ON storage.objects;
CREATE POLICY "Authenticated users can update restaurant assets"
    ON storage.objects FOR UPDATE
    USING (
        bucket_id = 'restaurant-assets'
        AND auth.role() = 'authenticated'
    );

DROP POLICY IF EXISTS "Authenticated users can delete restaurant assets" ON storage.objects;
CREATE POLICY "Authenticated users can delete restaurant assets"
    ON storage.objects FOR DELETE
    USING (
        bucket_id = 'restaurant-assets'
        AND auth.role() = 'authenticated'
    );

-- Rewrite legacy branding URLs saved under product-images bucket.
UPDATE restaurants
SET logo = REPLACE(
        logo,
        '/storage/v1/object/public/product-images/branding/',
        '/storage/v1/object/public/restaurant-assets/'
    ),
    updated_at = NOW()
WHERE logo LIKE '%/product-images/branding/%';

UPDATE restaurants
SET cover_image = REPLACE(
        cover_image,
        '/storage/v1/object/public/product-images/branding/',
        '/storage/v1/object/public/restaurant-assets/'
    ),
    updated_at = NOW()
WHERE cover_image LIKE '%/product-images/branding/%';

-- Root-level legacy uploads in product-images (logo.png / cover.jpg at bucket root).
UPDATE restaurants
SET logo = REPLACE(
        logo,
        '/storage/v1/object/public/product-images/',
        '/storage/v1/object/public/restaurant-assets/'
    ),
    updated_at = NOW()
WHERE logo LIKE '%/product-images/%'
  AND logo NOT LIKE '%/product-images/%/%';

UPDATE restaurants
SET cover_image = REPLACE(
        cover_image,
        '/storage/v1/object/public/product-images/',
        '/storage/v1/object/public/restaurant-assets/'
    ),
    updated_at = NOW()
WHERE cover_image LIKE '%/product-images/%'
  AND cover_image NOT LIKE '%/product-images/%/%';

-- Realtime delivery for in-app notifications (safe if already added).
DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE notifications;
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

-- Rider app uses anon session (Rider ID only) — expose notifications via RPC.
CREATE OR REPLACE FUNCTION get_driver_notifications(
    p_rider_id UUID,
    p_limit INT DEFAULT 20
)
RETURNS SETOF notifications
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT *
    FROM notifications
    WHERE recipient_type = 'driver'
      AND recipient_id = p_rider_id
      AND is_read = FALSE
    ORDER BY created_at DESC
    LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 20), 50));
$$;

CREATE OR REPLACE FUNCTION register_driver_notification_token(
    p_rider_id UUID,
    p_token TEXT,
    p_platform TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM riders WHERE id = p_rider_id) THEN
        RAISE EXCEPTION 'Invalid rider id';
    END IF;

    INSERT INTO notification_tokens (
        user_type, user_id, token, platform, is_active, last_used_at
    )
    VALUES ('driver', p_rider_id, p_token, p_platform, TRUE, NOW())
    ON CONFLICT (user_type, user_id, token)
    DO UPDATE SET
        is_active = TRUE,
        last_used_at = NOW(),
        platform = EXCLUDED.platform;
END;
$$;

GRANT EXECUTE ON FUNCTION get_driver_notifications(UUID, INT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION register_driver_notification_token(UUID, TEXT, TEXT) TO anon, authenticated;
