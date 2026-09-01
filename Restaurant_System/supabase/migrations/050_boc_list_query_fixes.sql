-- ============================================================================
-- 050_boc_list_query_fixes.sql
--
-- PL/pgSQL functions that RETURNS TABLE expose output column names as
-- variables. Unqualified names like "status" and "created_at" then clash with
-- real table columns and break the query (ambiguous column / wrong result
-- type). Prefer table columns via #variable_conflict use_column and qualify
-- anything still ambiguous.
-- ============================================================================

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
#variable_conflict use_column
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
        SELECT COUNT(*)::BIGINT AS n FROM matched
    ), page AS (
        SELECT m.*
          FROM matched m
         ORDER BY m.created_at DESC
         LIMIT GREATEST(p_limit, 1) OFFSET GREATEST(p_offset, 0)
    )
    SELECT p.id, p.display_name, p.email, p.phone, p.status,
           p.phone_verified_at, p.last_login_at, p.created_at,
           COALESCE(o.n, 0::BIGINT), COALESCE(o.spent, 0::NUMERIC), o.last_at,
           (SELECT cnt.n FROM counted cnt)
      FROM page p
      LEFT JOIN (
            SELECT ord.customer_id,
                   COUNT(*)::BIGINT AS n,
                   SUM(ord.total) AS spent,
                   MAX(ord.created_at) AS last_at
              FROM orders ord
             WHERE ord.customer_id IN (SELECT pg.id FROM page pg)
             GROUP BY ord.customer_id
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
#variable_conflict use_column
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
        SELECT COUNT(*)::BIGINT AS n FROM matched
    )
    SELECT m.id, m.order_reference, m.order_number, m.status, m.order_type,
           m.total, m.customer_name, m.customer_phone, m.customer_id,
           m.restaurant_id, r.name, m.rider_id, d.name,
           COALESCE(m.awaiting_payment, FALSE), m.created_at,
           (SELECT cnt.n FROM counted cnt)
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
#variable_conflict use_column
DECLARE
    v_q TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
BEGIN
    PERFORM boc_require_access();

    RETURN QUERY
    WITH docs AS (
        SELECT rd.rider_id,
               COUNT(*)::BIGINT AS n,
               COUNT(*) FILTER (WHERE rd.status = 'pending')::BIGINT AS pending,
               COUNT(*) FILTER (WHERE rd.status = 'approved')::BIGINT AS approved,
               COUNT(*) FILTER (WHERE rd.status = 'rejected')::BIGINT AS rejected
          FROM rider_documents rd
         WHERE rd.is_current
         GROUP BY rd.rider_id
    ), matched AS (
        SELECT d.id,
               d.name,
               d.phone,
               d.status,
               d.is_online,
               d.restaurant_id,
               d.created_at,
               x.n,
               x.pending,
               x.approved,
               x.rejected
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
        SELECT COUNT(*)::BIGINT AS n FROM matched
    )
    SELECT m.id, m.name, m.phone, m.status, COALESCE(m.is_online, FALSE),
           m.restaurant_id, r.name, m.created_at,
           COALESCE(m.n, 0::BIGINT), COALESCE(m.pending, 0::BIGINT),
           COALESCE(m.approved, 0::BIGINT), COALESCE(m.rejected, 0::BIGINT),
           (SELECT COUNT(*)::BIGINT FROM orders o
             WHERE o.rider_id = m.id AND o.status = 'delivered'),
           (SELECT cnt.n FROM counted cnt)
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
#variable_conflict use_column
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
        SELECT COUNT(*)::BIGINT AS n FROM matched
    ), page AS (
        SELECT m.* FROM matched m ORDER BY m.name
         LIMIT GREATEST(p_limit, 1) OFFSET GREATEST(p_offset, 0)
    )
    SELECT p.id, p.name, p.status, p.phone, p.email, p.address, p.currency,
           p.created_at,
           (SELECT COUNT(*)::BIGINT FROM orders o WHERE o.restaurant_id = p.id),
           (SELECT COALESCE(SUM(o.total), 0::NUMERIC) FROM orders o
             WHERE o.restaurant_id = p.id AND o.status = 'delivered'),
           (SELECT COUNT(*)::BIGINT FROM riders d WHERE d.restaurant_id = p.id),
           (SELECT cnt.n FROM counted cnt)
      FROM page p
     ORDER BY p.name;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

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
#variable_conflict use_column
DECLARE
    v_q TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
BEGIN
    PERFORM boc_require_access();

    RETURN QUERY
    WITH matched AS (
        SELECT x.id,
               x.rider_id,
               d.name AS rname,
               d.phone AS rphone,
               x.kind,
               x.status,
               x.storage_path,
               x.document_number,
               x.expires_on,
               x.review_notes,
               x.reviewed_at,
               x.reviewed_by,
               x.is_current,
               x.created_at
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
        SELECT COUNT(*)::BIGINT AS n FROM matched
    )
    SELECT m.id, m.rider_id, m.rname, m.rphone, m.kind, m.status,
           m.storage_path, m.document_number, m.expires_on, m.review_notes,
           m.reviewed_at,
           (SELECT u.email::TEXT FROM auth.users u WHERE u.id = m.reviewed_by),
           m.is_current, m.created_at,
           (SELECT cnt.n FROM counted cnt)
      FROM matched m
     ORDER BY (m.status = 'pending') DESC, m.created_at DESC
     LIMIT GREATEST(p_limit, 1) OFFSET GREATEST(p_offset, 0);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
