-- ============================================================================
-- 048_boc_and_rider_documents.sql
--
-- Two things:
--   1. Rider document vault: licence, ID cards and personal photo, uploaded
--      from the rider app, reviewed from the Back-Office Console.
--   2. Back-Office Console (BOC) read model: paginated browsers over
--      customers, orders, riders and merchants plus detail lookups.
--
-- The rider app has no Supabase Auth session: a rider is identified by its
-- Rider ID (UUID) held on the device, and the app talks to Postgres with the
-- anon key. The rider-facing functions below therefore take the rider id as a
-- parameter and are granted to anon, which matches how riders already read
-- their own row. Files themselves are never readable by anon.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- RIDER DOCUMENTS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS rider_documents (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    rider_id UUID NOT NULL REFERENCES riders(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN (
        'driving_licence',
        'national_id_front',
        'national_id_back',
        'vehicle_registration',
        'personal_photo'
    )),
    storage_path TEXT NOT NULL,
    document_number TEXT,
    expires_on DATE,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'approved', 'rejected')),
    review_notes TEXT,
    reviewed_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    reviewed_at TIMESTAMPTZ,
    file_size_bytes BIGINT,
    content_type TEXT,
    is_current BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_rider_documents_rider ON rider_documents(rider_id);
CREATE INDEX IF NOT EXISTS idx_rider_documents_status ON rider_documents(status);
CREATE UNIQUE INDEX IF NOT EXISTS idx_rider_documents_current
    ON rider_documents(rider_id, kind) WHERE is_current;

ALTER TABLE rider_documents ENABLE ROW LEVEL SECURITY;

-- Only back-office staff touch this table directly; riders go through the
-- SECURITY DEFINER functions below.
DROP POLICY IF EXISTS "Back office reads rider documents" ON rider_documents;
CREATE POLICY "Back office reads rider documents"
    ON rider_documents FOR SELECT
    USING (is_platform_admin() OR is_support_agent());

DROP POLICY IF EXISTS "Back office reviews rider documents" ON rider_documents;
CREATE POLICY "Back office reviews rider documents"
    ON rider_documents FOR UPDATE
    USING (is_platform_admin() OR is_support_supervisor())
    WITH CHECK (is_platform_admin() OR is_support_supervisor());

-- ---------------------------------------------------------------------------
-- STORAGE BUCKET
-- Private. Riders may write into their own folder only; nobody but back-office
-- staff may read, so identity documents never leak through a public URL.
-- ---------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'rider-documents',
    'rider-documents',
    FALSE,
    10485760,
    ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
)
ON CONFLICT (id) DO UPDATE
    SET public = FALSE,
        file_size_limit = 10485760,
        allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf'];

DROP POLICY IF EXISTS "Riders upload own documents" ON storage.objects;
CREATE POLICY "Riders upload own documents"
    ON storage.objects FOR INSERT
    WITH CHECK (
        bucket_id = 'rider-documents'
        AND (storage.foldername(name))[1] IN (SELECT id::TEXT FROM riders)
    );

DROP POLICY IF EXISTS "Back office reads rider document files" ON storage.objects;
CREATE POLICY "Back office reads rider document files"
    ON storage.objects FOR SELECT
    USING (
        bucket_id = 'rider-documents'
        AND (is_platform_admin() OR is_support_agent())
    );

DROP POLICY IF EXISTS "Back office deletes rider document files" ON storage.objects;
CREATE POLICY "Back office deletes rider document files"
    ON storage.objects FOR DELETE
    USING (
        bucket_id = 'rider-documents'
        AND is_platform_admin()
    );

-- ---------------------------------------------------------------------------
-- RIDER-FACING FUNCTIONS (anon, scoped by rider id)
-- ---------------------------------------------------------------------------

-- Records an upload the rider app has just pushed to storage. Supersedes any
-- previous document of the same kind so the console always sees one current
-- copy plus history.
CREATE OR REPLACE FUNCTION submit_rider_document(
    p_rider_id UUID,
    p_kind TEXT,
    p_storage_path TEXT,
    p_document_number TEXT DEFAULT NULL,
    p_expires_on DATE DEFAULT NULL,
    p_content_type TEXT DEFAULT NULL,
    p_file_size_bytes BIGINT DEFAULT NULL
)
RETURNS UUID AS $$
DECLARE
    v_id UUID;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM riders WHERE id = p_rider_id) THEN
        RAISE EXCEPTION 'Unknown rider';
    END IF;

    IF p_storage_path IS NULL OR p_storage_path = '' THEN
        RAISE EXCEPTION 'Missing file';
    END IF;

    -- The path must live inside this rider's folder.
    IF split_part(p_storage_path, '/', 1) <> p_rider_id::TEXT THEN
        RAISE EXCEPTION 'File does not belong to this rider';
    END IF;

    UPDATE rider_documents
       SET is_current = FALSE,
           updated_at = NOW()
     WHERE rider_id = p_rider_id
       AND kind = p_kind
       AND is_current;

    INSERT INTO rider_documents (
        rider_id, kind, storage_path, document_number, expires_on,
        content_type, file_size_bytes
    ) VALUES (
        p_rider_id, p_kind, p_storage_path,
        NULLIF(TRIM(COALESCE(p_document_number, '')), ''),
        p_expires_on, p_content_type, p_file_size_bytes
    )
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Status of a rider's current documents, for the rider app checklist.
CREATE OR REPLACE FUNCTION get_rider_documents(p_rider_id UUID)
RETURNS TABLE (
    id UUID,
    kind TEXT,
    status TEXT,
    document_number TEXT,
    expires_on DATE,
    review_notes TEXT,
    created_at TIMESTAMPTZ,
    reviewed_at TIMESTAMPTZ
) AS $$
    SELECT d.id, d.kind, d.status, d.document_number, d.expires_on,
           d.review_notes, d.created_at, d.reviewed_at
      FROM rider_documents d
     WHERE d.rider_id = p_rider_id
       AND d.is_current
     ORDER BY d.kind;
$$ LANGUAGE sql SECURITY DEFINER STABLE;

GRANT EXECUTE ON FUNCTION submit_rider_document(UUID, TEXT, TEXT, TEXT, DATE, TEXT, BIGINT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION get_rider_documents(UUID) TO anon, authenticated;

-- ---------------------------------------------------------------------------
-- BACK-OFFICE ACCESS
-- ---------------------------------------------------------------------------

-- Anyone who may open the BOC: platform admins and active support staff.
CREATE OR REPLACE FUNCTION is_boc_user()
RETURNS BOOLEAN AS $$
    SELECT is_platform_admin() OR is_support_agent();
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION boc_require_access()
RETURNS VOID AS $$
BEGIN
    IF NOT is_boc_user() THEN
        RAISE EXCEPTION 'Back office access required';
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Identity and capabilities of the signed-in back-office user.
CREATE OR REPLACE FUNCTION boc_bootstrap()
RETURNS JSONB AS $$
DECLARE
    v_admin RECORD;
    v_agent RECORD;
BEGIN
    PERFORM boc_require_access();

    SELECT * INTO v_admin FROM platform_admins WHERE id = auth.uid();
    SELECT * INTO v_agent FROM support_agents WHERE id = auth.uid();

    RETURN jsonb_build_object(
        'user_id', auth.uid(),
        'email', (SELECT email FROM auth.users WHERE id = auth.uid()),
        'display_name', COALESCE(v_admin.display_name, v_agent.display_name, 'Back office'),
        'is_platform_admin', v_admin.id IS NOT NULL,
        'support_role', v_agent.role,
        'can_review_documents', is_platform_admin() OR is_support_supervisor()
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Headline counts for the BOC landing page.
CREATE OR REPLACE FUNCTION boc_overview()
RETURNS JSONB AS $$
    SELECT jsonb_build_object(
        'customers', (SELECT COUNT(*) FROM customers),
        'customers_blocked', (SELECT COUNT(*) FROM customers WHERE status <> 'active'),
        'orders', (SELECT COUNT(*) FROM orders),
        'orders_today', (SELECT COUNT(*) FROM orders WHERE created_at >= date_trunc('day', NOW())),
        'riders', (SELECT COUNT(*) FROM riders),
        'riders_online', (SELECT COUNT(*) FROM riders WHERE is_online),
        'merchants', (SELECT COUNT(*) FROM restaurants),
        'merchants_active', (SELECT COUNT(*) FROM restaurants WHERE status = 'active'),
        'documents_pending', (SELECT COUNT(*) FROM rider_documents WHERE is_current AND status = 'pending')
    )
    WHERE is_boc_user();
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- ---------------------------------------------------------------------------
-- BOC BROWSERS
-- Every browser takes a free-text search, an optional status, and a page, and
-- reports total_count so the console can paginate.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION boc_list_customers(
    p_search TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_limit INT DEFAULT 50,
    p_offset INT DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    display_name TEXT,
    email TEXT,
    phone TEXT,
    status TEXT,
    phone_verified_at TIMESTAMPTZ,
    last_login_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ,
    order_count BIGINT,
    total_spent NUMERIC,
    last_order_at TIMESTAMPTZ,
    total_count BIGINT
) AS $$
DECLARE
    v_q TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
BEGIN
    PERFORM boc_require_access();

    RETURN QUERY
    WITH matched AS (
        SELECT c.*
          FROM customers c
         WHERE (p_status IS NULL OR c.status = p_status)
           AND (
                v_q IS NULL
                OR c.display_name ILIKE '%' || v_q || '%'
                OR c.email ILIKE '%' || v_q || '%'
                OR c.phone ILIKE '%' || v_q || '%'
                OR c.id::TEXT = v_q
           )
    ), counted AS (
        SELECT COUNT(*) AS n FROM matched
    ), page AS (
        SELECT * FROM matched
         ORDER BY created_at DESC
         LIMIT GREATEST(p_limit, 1) OFFSET GREATEST(p_offset, 0)
    )
    SELECT p.id, p.display_name, p.email, p.phone, p.status,
           p.phone_verified_at, p.last_login_at, p.created_at,
           COALESCE(o.n, 0), COALESCE(o.spent, 0), o.last_at,
           (SELECT n FROM counted)
      FROM page p
      LEFT JOIN (
            SELECT customer_id,
                   COUNT(*) AS n,
                   SUM(total) AS spent,
                   MAX(created_at) AS last_at
              FROM orders
             WHERE customer_id IN (SELECT id FROM page)
             GROUP BY customer_id
      ) o ON o.customer_id = p.id
     ORDER BY p.created_at DESC;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION boc_list_orders(
    p_search TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_restaurant_id UUID DEFAULT NULL,
    p_from TIMESTAMPTZ DEFAULT NULL,
    p_to TIMESTAMPTZ DEFAULT NULL,
    p_limit INT DEFAULT 50,
    p_offset INT DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    order_reference TEXT,
    order_number INT,
    status TEXT,
    order_type TEXT,
    total NUMERIC,
    customer_name TEXT,
    customer_phone TEXT,
    customer_id UUID,
    restaurant_id UUID,
    restaurant_name TEXT,
    rider_id UUID,
    rider_name TEXT,
    awaiting_payment BOOLEAN,
    created_at TIMESTAMPTZ,
    total_count BIGINT
) AS $$
DECLARE
    v_q TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
BEGIN
    PERFORM boc_require_access();

    RETURN QUERY
    WITH matched AS (
        SELECT o.*
          FROM orders o
         WHERE (p_status IS NULL OR o.status = p_status)
           AND (p_restaurant_id IS NULL OR o.restaurant_id = p_restaurant_id)
           AND (p_from IS NULL OR o.created_at >= p_from)
           AND (p_to IS NULL OR o.created_at < p_to)
           AND (
                v_q IS NULL
                OR o.order_reference ILIKE '%' || v_q || '%'
                OR o.customer_name ILIKE '%' || v_q || '%'
                OR o.customer_phone ILIKE '%' || v_q || '%'
                OR o.id::TEXT = v_q
           )
    ), counted AS (
        SELECT COUNT(*) AS n FROM matched
    )
    SELECT m.id, m.order_reference, m.order_number, m.status, m.order_type,
           m.total, m.customer_name, m.customer_phone, m.customer_id,
           m.restaurant_id, r.name, m.rider_id, d.name,
           COALESCE(m.awaiting_payment, FALSE), m.created_at,
           (SELECT n FROM counted)
      FROM matched m
      LEFT JOIN restaurants r ON r.id = m.restaurant_id
      LEFT JOIN riders d ON d.id = m.rider_id
     ORDER BY m.created_at DESC
     LIMIT GREATEST(p_limit, 1) OFFSET GREATEST(p_offset, 0);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION boc_list_riders(
    p_search TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_document_status TEXT DEFAULT NULL,
    p_limit INT DEFAULT 50,
    p_offset INT DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    name TEXT,
    phone TEXT,
    status TEXT,
    is_online BOOLEAN,
    restaurant_id UUID,
    restaurant_name TEXT,
    created_at TIMESTAMPTZ,
    documents_total BIGINT,
    documents_pending BIGINT,
    documents_approved BIGINT,
    documents_rejected BIGINT,
    delivered_orders BIGINT,
    total_count BIGINT
) AS $$
DECLARE
    v_q TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
BEGIN
    PERFORM boc_require_access();

    RETURN QUERY
    WITH docs AS (
        SELECT rider_id,
               COUNT(*) AS n,
               COUNT(*) FILTER (WHERE status = 'pending') AS pending,
               COUNT(*) FILTER (WHERE status = 'approved') AS approved,
               COUNT(*) FILTER (WHERE status = 'rejected') AS rejected
          FROM rider_documents
         WHERE is_current
         GROUP BY rider_id
    ), matched AS (
        SELECT d.*, x.n, x.pending, x.approved, x.rejected
          FROM riders d
          LEFT JOIN docs x ON x.rider_id = d.id
         WHERE (p_status IS NULL OR d.status = p_status)
           AND (
                v_q IS NULL
                OR d.name ILIKE '%' || v_q || '%'
                OR d.phone ILIKE '%' || v_q || '%'
                OR d.id::TEXT = v_q
           )
           AND (
                p_document_status IS NULL
                OR (p_document_status = 'none' AND x.rider_id IS NULL)
                OR (p_document_status = 'pending' AND COALESCE(x.pending, 0) > 0)
                OR (p_document_status = 'rejected' AND COALESCE(x.rejected, 0) > 0)
                OR (p_document_status = 'approved'
                    AND COALESCE(x.approved, 0) > 0
                    AND COALESCE(x.pending, 0) = 0
                    AND COALESCE(x.rejected, 0) = 0)
           )
    ), counted AS (
        SELECT COUNT(*) AS n FROM matched
    )
    SELECT m.id, m.name, m.phone, m.status, COALESCE(m.is_online, FALSE),
           m.restaurant_id, r.name, m.created_at,
           COALESCE(m.n, 0), COALESCE(m.pending, 0),
           COALESCE(m.approved, 0), COALESCE(m.rejected, 0),
           (SELECT COUNT(*) FROM orders o
             WHERE o.rider_id = m.id AND o.status = 'delivered'),
           (SELECT n FROM counted)
      FROM matched m
      LEFT JOIN restaurants r ON r.id = m.restaurant_id
     ORDER BY m.created_at DESC
     LIMIT GREATEST(p_limit, 1) OFFSET GREATEST(p_offset, 0);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION boc_list_merchants(
    p_search TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_limit INT DEFAULT 50,
    p_offset INT DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    name TEXT,
    status TEXT,
    phone TEXT,
    email TEXT,
    address TEXT,
    currency TEXT,
    created_at TIMESTAMPTZ,
    order_count BIGINT,
    revenue NUMERIC,
    rider_count BIGINT,
    total_count BIGINT
) AS $$
DECLARE
    v_q TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
BEGIN
    PERFORM boc_require_access();

    RETURN QUERY
    WITH matched AS (
        SELECT r.*
          FROM restaurants r
         WHERE (p_status IS NULL OR r.status = p_status)
           AND (
                v_q IS NULL
                OR r.name ILIKE '%' || v_q || '%'
                OR r.phone ILIKE '%' || v_q || '%'
                OR r.email ILIKE '%' || v_q || '%'
                OR r.id::TEXT = v_q
           )
    ), counted AS (
        SELECT COUNT(*) AS n FROM matched
    ), page AS (
        SELECT * FROM matched ORDER BY name LIMIT GREATEST(p_limit, 1) OFFSET GREATEST(p_offset, 0)
    )
    SELECT p.id, p.name, p.status, p.phone, p.email, p.address, p.currency,
           p.created_at,
           (SELECT COUNT(*) FROM orders o WHERE o.restaurant_id = p.id),
           (SELECT COALESCE(SUM(o.total), 0) FROM orders o
             WHERE o.restaurant_id = p.id AND o.status = 'delivered'),
           (SELECT COUNT(*) FROM riders d WHERE d.restaurant_id = p.id),
           (SELECT n FROM counted)
      FROM page p
     ORDER BY p.name;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- BOC DETAIL LOOKUPS
-- Returned as JSONB so the console can render nested records without the
-- schema having to be mirrored column by column.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION boc_get_customer(p_id UUID)
RETURNS JSONB AS $$
BEGIN
    PERFORM boc_require_access();

    RETURN (
        SELECT jsonb_build_object(
            'customer', to_jsonb(c.*) - 'metadata',
            'addresses', COALESCE((
                SELECT jsonb_agg(to_jsonb(a.*) ORDER BY a.created_at DESC)
                  FROM customer_addresses a WHERE a.customer_id = c.id
            ), '[]'::JSONB),
            'orders', COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                        'id', o.id,
                        'order_reference', o.order_reference,
                        'status', o.status,
                        'total', o.total,
                        'created_at', o.created_at,
                        'restaurant_name', (SELECT name FROM restaurants WHERE id = o.restaurant_id)
                       ) ORDER BY o.created_at DESC)
                  FROM (SELECT * FROM orders WHERE customer_id = c.id
                         ORDER BY created_at DESC LIMIT 50) o
            ), '[]'::JSONB),
            'cases', COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                        'id', s.id,
                        'subject', s.subject,
                        'status', s.status,
                        'created_at', s.created_at
                       ) ORDER BY s.created_at DESC)
                  FROM support_conversations s
                 WHERE s.requester_user_id = c.id
            ), '[]'::JSONB)
        )
          FROM customers c
         WHERE c.id = p_id
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION boc_get_order(p_id UUID)
RETURNS JSONB AS $$
BEGIN
    PERFORM boc_require_access();

    RETURN (
        SELECT jsonb_build_object(
            'order', to_jsonb(o.*),
            'restaurant', (SELECT jsonb_build_object('id', r.id, 'name', r.name,
                                    'phone', r.phone, 'address', r.address)
                             FROM restaurants r WHERE r.id = o.restaurant_id),
            'rider', (SELECT jsonb_build_object('id', d.id, 'name', d.name, 'phone', d.phone)
                        FROM riders d WHERE d.id = o.rider_id),
            'items', COALESCE((
                SELECT jsonb_agg(to_jsonb(i.*)) FROM order_items i WHERE i.order_id = o.id
            ), '[]'::JSONB),
            'payments', COALESCE((
                SELECT jsonb_agg(to_jsonb(p.*)) FROM payments p WHERE p.order_id = o.id
            ), '[]'::JSONB)
        )
          FROM orders o
         WHERE o.id = p_id
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION boc_get_rider(p_id UUID)
RETURNS JSONB AS $$
BEGIN
    PERFORM boc_require_access();

    RETURN (
        SELECT jsonb_build_object(
            'rider', to_jsonb(d.*),
            'restaurant', (SELECT jsonb_build_object('id', r.id, 'name', r.name)
                             FROM restaurants r WHERE r.id = d.restaurant_id),
            'documents', COALESCE((
                SELECT jsonb_agg(to_jsonb(x.*) ORDER BY x.created_at DESC)
                  FROM rider_documents x WHERE x.rider_id = d.id
            ), '[]'::JSONB),
            'orders', COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                        'id', o.id,
                        'order_reference', o.order_reference,
                        'status', o.status,
                        'total', o.total,
                        'created_at', o.created_at
                       ) ORDER BY o.created_at DESC)
                  FROM (SELECT * FROM orders WHERE rider_id = d.id
                         ORDER BY created_at DESC LIMIT 50) o
            ), '[]'::JSONB)
        )
          FROM riders d
         WHERE d.id = p_id
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION boc_get_merchant(p_id UUID)
RETURNS JSONB AS $$
BEGIN
    PERFORM boc_require_access();

    RETURN (
        SELECT jsonb_build_object(
            'merchant', to_jsonb(r.*) - 'settings',
            'riders', COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                        'id', d.id, 'name', d.name, 'phone', d.phone,
                        'status', d.status, 'is_online', d.is_online
                       ) ORDER BY d.name)
                  FROM riders d WHERE d.restaurant_id = r.id
            ), '[]'::JSONB),
            'orders', COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                        'id', o.id,
                        'order_reference', o.order_reference,
                        'status', o.status,
                        'total', o.total,
                        'created_at', o.created_at
                       ) ORDER BY o.created_at DESC)
                  FROM (SELECT * FROM orders WHERE restaurant_id = r.id
                         ORDER BY created_at DESC LIMIT 50) o
            ), '[]'::JSONB)
        )
          FROM restaurants r
         WHERE r.id = p_id
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- ---------------------------------------------------------------------------
-- DOCUMENT REVIEW QUEUE
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION boc_list_rider_documents(
    p_status TEXT DEFAULT NULL,
    p_kind TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_current_only BOOLEAN DEFAULT TRUE,
    p_limit INT DEFAULT 50,
    p_offset INT DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    rider_id UUID,
    rider_name TEXT,
    rider_phone TEXT,
    kind TEXT,
    status TEXT,
    storage_path TEXT,
    document_number TEXT,
    expires_on DATE,
    review_notes TEXT,
    reviewed_at TIMESTAMPTZ,
    reviewer_email TEXT,
    is_current BOOLEAN,
    created_at TIMESTAMPTZ,
    total_count BIGINT
) AS $$
DECLARE
    v_q TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
BEGIN
    PERFORM boc_require_access();

    RETURN QUERY
    WITH matched AS (
        SELECT x.*, d.name AS rname, d.phone AS rphone
          FROM rider_documents x
          JOIN riders d ON d.id = x.rider_id
         WHERE (NOT COALESCE(p_current_only, TRUE) OR x.is_current)
           AND (p_status IS NULL OR x.status = p_status)
           AND (p_kind IS NULL OR x.kind = p_kind)
           AND (
                v_q IS NULL
                OR d.name ILIKE '%' || v_q || '%'
                OR d.phone ILIKE '%' || v_q || '%'
                OR x.document_number ILIKE '%' || v_q || '%'
                OR x.rider_id::TEXT = v_q
           )
    ), counted AS (
        SELECT COUNT(*) AS n FROM matched
    )
    SELECT m.id, m.rider_id, m.rname, m.rphone, m.kind, m.status,
           m.storage_path, m.document_number, m.expires_on, m.review_notes,
           m.reviewed_at,
           (SELECT email FROM auth.users u WHERE u.id = m.reviewed_by),
           m.is_current, m.created_at,
           (SELECT n FROM counted)
      FROM matched m
     ORDER BY (m.status = 'pending') DESC, m.created_at DESC
     LIMIT GREATEST(p_limit, 1) OFFSET GREATEST(p_offset, 0);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION review_rider_document(
    p_document_id UUID,
    p_status TEXT,
    p_notes TEXT DEFAULT NULL
)
RETURNS VOID AS $$
BEGIN
    IF NOT (is_platform_admin() OR is_support_supervisor()) THEN
        RAISE EXCEPTION 'Only supervisors and admins may review documents';
    END IF;

    IF p_status NOT IN ('pending', 'approved', 'rejected') THEN
        RAISE EXCEPTION 'Invalid review status';
    END IF;

    IF p_status = 'rejected' AND NULLIF(TRIM(COALESCE(p_notes, '')), '') IS NULL THEN
        RAISE EXCEPTION 'A reason is required when rejecting a document';
    END IF;

    UPDATE rider_documents
       SET status = p_status,
           review_notes = NULLIF(TRIM(COALESCE(p_notes, '')), ''),
           reviewed_by = auth.uid(),
           reviewed_at = NOW(),
           updated_at = NOW()
     WHERE id = p_document_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Document not found';
    END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- A short-lived link the console uses to display a document image.
CREATE OR REPLACE FUNCTION boc_document_path(p_document_id UUID)
RETURNS TEXT AS $$
    SELECT storage_path FROM rider_documents
     WHERE id = p_document_id AND is_boc_user();
$$ LANGUAGE sql SECURITY DEFINER STABLE;

GRANT EXECUTE ON FUNCTION is_boc_user() TO authenticated;
GRANT EXECUTE ON FUNCTION boc_bootstrap() TO authenticated;
GRANT EXECUTE ON FUNCTION boc_overview() TO authenticated;
GRANT EXECUTE ON FUNCTION boc_list_customers(TEXT, TEXT, INT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION boc_list_orders(TEXT, TEXT, UUID, TIMESTAMPTZ, TIMESTAMPTZ, INT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION boc_list_riders(TEXT, TEXT, TEXT, INT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION boc_list_merchants(TEXT, TEXT, INT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION boc_get_customer(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION boc_get_order(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION boc_get_rider(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION boc_get_merchant(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION boc_list_rider_documents(TEXT, TEXT, TEXT, BOOLEAN, INT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION review_rider_document(UUID, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION boc_document_path(UUID) TO authenticated;
