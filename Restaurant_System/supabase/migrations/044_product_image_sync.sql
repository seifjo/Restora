-- ============================================================================
-- 044: Link uploaded product photos to products.image_url
-- ============================================================================
-- Photos uploaded from RESTORA land in the `product-images` bucket under
--     <restaurant_id>/<product_id>/<timestamp>.<ext>
-- but products.image_url stayed NULL, so every customer-facing surface (menu,
-- most-ordered rail, product detail, cart) fell back to a coloured initial even
-- though a real photo existed. This is the same gap migration 027 closed for
-- restaurant logos and covers.
--
-- Provides a resolver the apps can call for a single product, plus a back-fill
-- for photos already uploaded. Safe to re-run: it only fills empty columns.
-- ============================================================================

CREATE OR REPLACE FUNCTION get_product_image_url(p_product_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, storage
AS $$
DECLARE
    v_base TEXT;
    v_name TEXT;
BEGIN
    v_base := current_setting('app.settings.supabase_url', true);
    IF v_base IS NULL OR v_base = '' THEN
        v_base := 'https://fbuksylxoilwrnmupngw.supabase.co';
    END IF;

    -- The product id is the second path segment; take the most recent upload.
    SELECT o.name INTO v_name
    FROM storage.objects o
    WHERE o.bucket_id = 'product-images'
      AND split_part(o.name, '/', 2) = p_product_id::text
    ORDER BY o.updated_at DESC NULLS LAST
    LIMIT 1;

    IF v_name IS NULL THEN
        RETURN NULL;
    END IF;

    RETURN v_base || '/storage/v1/object/public/product-images/' || v_name;
END;
$$;

GRANT EXECUTE ON FUNCTION get_product_image_url(UUID) TO anon, authenticated;

-- Back-fill products that have an uploaded photo but no stored URL.
DO $$
DECLARE
    p RECORD;
    v_url TEXT;
BEGIN
    FOR p IN
        SELECT id FROM products WHERE image_url IS NULL OR image_url = ''
    LOOP
        v_url := get_product_image_url(p.id);
        IF v_url IS NOT NULL THEN
            UPDATE products
            SET image_url = v_url,
                updated_at = NOW()
            WHERE id = p.id;
        END IF;
    END LOOP;
END $$;
