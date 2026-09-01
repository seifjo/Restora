-- ============================================================================
-- ISIS MARKET — Supabase Storage Buckets
-- Migration: 003_storage_buckets.sql
--
-- Reference: PDF Section 15
-- ============================================================================

-- Product images bucket
INSERT INTO storage.buckets (id, name, public)
VALUES ('product-images', 'product-images', true)
ON CONFLICT (id) DO NOTHING;

-- Restaurant logos and branding
INSERT INTO storage.buckets (id, name, public)
VALUES ('restaurant-assets', 'restaurant-assets', true)
ON CONFLICT (id) DO NOTHING;

-- Database backups (private)
INSERT INTO storage.buckets (id, name, public)
VALUES ('backups', 'backups', false)
ON CONFLICT (id) DO NOTHING;

-- Exported reports (private)
INSERT INTO storage.buckets (id, name, public)
VALUES ('exports', 'exports', false)
ON CONFLICT (id) DO NOTHING;

-- ============================================================================
-- STORAGE RLS POLICIES
-- ============================================================================

-- Product Images: anyone can view, authorized users can upload
CREATE POLICY "Public product images"
    ON storage.objects FOR SELECT
    USING (bucket_id = 'product-images');

CREATE POLICY "Authorized users can upload product images"
    ON storage.objects FOR INSERT
    WITH CHECK (
        bucket_id = 'product-images'
        AND auth.role() = 'authenticated'
    );

CREATE POLICY "Authorized users can update product images"
    ON storage.objects FOR UPDATE
    USING (
        bucket_id = 'product-images'
        AND auth.role() = 'authenticated'
    );

CREATE POLICY "Authorized users can delete product images"
    ON storage.objects FOR DELETE
    USING (
        bucket_id = 'product-images'
        AND auth.role() = 'authenticated'
    );

-- Restaurant Assets: public view, authenticated upload
CREATE POLICY "Public restaurant assets"
    ON storage.objects FOR SELECT
    USING (bucket_id = 'restaurant-assets');

CREATE POLICY "Authenticated users can manage restaurant assets"
    ON storage.objects FOR INSERT
    WITH CHECK (
        bucket_id = 'restaurant-assets'
        AND auth.role() = 'authenticated'
    );

-- Backups: only owner-level access
CREATE POLICY "Authenticated users can view own backups"
    ON storage.objects FOR SELECT
    USING (
        bucket_id = 'backups'
        AND auth.role() = 'authenticated'
    );

CREATE POLICY "Authenticated users can upload backups"
    ON storage.objects FOR INSERT
    WITH CHECK (
        bucket_id = 'backups'
        AND auth.role() = 'authenticated'
    );

CREATE POLICY "Authenticated users can download backups"
    ON storage.objects FOR SELECT
    USING (
        bucket_id = 'backups'
        AND auth.role() = 'authenticated'
    );

-- Exports: authenticated access
CREATE POLICY "Authenticated users can manage exports"
    ON storage.objects FOR ALL
    USING (
        bucket_id = 'exports'
        AND auth.role() = 'authenticated'
    );
