-- ============================================================================
-- Restaurant branding: sync storage URLs to DB + manager update access
-- Migration: 027_restaurant_branding_sync.sql
-- ============================================================================

-- Managers could upload to storage but not save logo/cover_image (owner-only UPDATE).
DROP POLICY IF EXISTS "Managers can update delivery profile" ON restaurants;
CREATE POLICY "Managers can update delivery profile"
    ON restaurants FOR UPDATE
    USING (
        id = get_user_restaurant_id()
        AND get_user_role() IN ('owner', 'manager')
    )
    WITH CHECK (id = get_user_restaurant_id());

-- Resolve public URLs from files in restaurant-assets bucket.
CREATE OR REPLACE FUNCTION get_restaurant_branding_urls(p_restaurant_id UUID)
RETURNS TABLE(logo_url TEXT, cover_url TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, storage
AS $$
DECLARE
    v_base TEXT;
    v_logo TEXT;
    v_cover TEXT;
BEGIN
    v_base := current_setting('app.settings.supabase_url', true);
    IF v_base IS NULL OR v_base = '' THEN
        v_base := 'https://fbuksylxoilwrnmupngw.supabase.co';
    END IF;

    SELECT o.name INTO v_logo
    FROM storage.objects o
    WHERE o.bucket_id = 'restaurant-assets'
      AND o.name LIKE p_restaurant_id::text || '/logo.%'
    ORDER BY o.updated_at DESC NULLS LAST
    LIMIT 1;

    SELECT o.name INTO v_cover
    FROM storage.objects o
    WHERE o.bucket_id = 'restaurant-assets'
      AND o.name LIKE p_restaurant_id::text || '/cover.%'
    ORDER BY o.updated_at DESC NULLS LAST
    LIMIT 1;

    logo_url := CASE
        WHEN v_logo IS NOT NULL THEN
            v_base || '/storage/v1/object/public/restaurant-assets/' || v_logo
        ELSE NULL
    END;

    cover_url := CASE
        WHEN v_cover IS NOT NULL THEN
            v_base || '/storage/v1/object/public/restaurant-assets/' || v_cover
        ELSE NULL
    END;

    RETURN NEXT;
END;
$$;

GRANT EXECUTE ON FUNCTION get_restaurant_branding_urls(UUID) TO anon, authenticated;

-- Back-fill restaurants where files exist but columns are empty.
DO $$
DECLARE
    r RECORD;
    branding RECORD;
BEGIN
    FOR r IN SELECT id FROM restaurants LOOP
        SELECT * INTO branding FROM get_restaurant_branding_urls(r.id);
        IF branding.logo_url IS NOT NULL OR branding.cover_url IS NOT NULL THEN
            UPDATE restaurants
            SET
                logo = COALESCE(logo, branding.logo_url),
                cover_image = COALESCE(cover_image, branding.cover_url),
                updated_at = NOW()
            WHERE id = r.id
              AND (logo IS NULL OR cover_image IS NULL);
        END IF;
    END LOOP;
END $$;
