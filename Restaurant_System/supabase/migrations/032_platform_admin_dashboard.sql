-- ============================================================================
-- Phase 11 — Platform admin dashboard RPCs
-- Migration: 032_platform_admin_dashboard.sql
-- ============================================================================

CREATE OR REPLACE FUNCTION get_platform_dashboard_stats()
RETURNS JSONB AS $$
BEGIN
    IF NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    RETURN jsonb_build_object(
        'restaurants', (SELECT COUNT(*) FROM restaurants),
        'orders_today', (
            SELECT COUNT(*) FROM orders
            WHERE created_at >= date_trunc('day', NOW() AT TIME ZONE 'UTC')
        ),
        'orders_total', (SELECT COUNT(*) FROM orders),
        'pending_restaurant_apps', (
            SELECT COUNT(*) FROM restaurant_applications WHERE status = 'pending'
        ),
        'active_drivers', (
            SELECT COUNT(*) FROM riders WHERE is_online = TRUE AND status = 'ACTIVE'
        ),
        'revenue_today', (
            SELECT COALESCE(SUM(total), 0) FROM orders
            WHERE created_at >= date_trunc('day', NOW() AT TIME ZONE 'UTC')
              AND status NOT IN ('cancelled', 'rejected', 'refunded')
        ),
        'customers', (SELECT COUNT(*) FROM customers WHERE status = 'active')
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION list_restaurant_applications(
    p_status TEXT DEFAULT 'pending',
    p_limit INT DEFAULT 50
)
RETURNS SETOF restaurant_applications AS $$
BEGIN
    IF NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    RETURN QUERY
    SELECT *
    FROM restaurant_applications
    WHERE p_status IS NULL OR status = p_status
    ORDER BY created_at DESC
    LIMIT GREATEST(p_limit, 1);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION review_restaurant_application(
    p_application_id UUID,
    p_action TEXT,
    p_rejection_reason TEXT DEFAULT NULL
)
RETURNS JSONB AS $$
DECLARE
    v_app restaurant_applications%ROWTYPE;
BEGIN
    IF NOT is_platform_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    IF p_action NOT IN ('approve', 'reject') THEN
        RAISE EXCEPTION 'Invalid action';
    END IF;

    SELECT * INTO v_app FROM restaurant_applications
    WHERE id = p_application_id FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Application not found';
    END IF;

    IF v_app.status <> 'pending' THEN
        RAISE EXCEPTION 'Application already reviewed';
    END IF;

    UPDATE restaurant_applications SET
        status = CASE WHEN p_action = 'approve' THEN 'approved' ELSE 'rejected' END,
        reviewed_by = auth.uid(),
        reviewed_at = NOW(),
        rejection_reason = CASE WHEN p_action = 'reject' THEN p_rejection_reason ELSE NULL END
    WHERE id = p_application_id;

    RETURN jsonb_build_object(
        'application_id', p_application_id,
        'status', CASE WHEN p_action = 'approve' THEN 'approved' ELSE 'rejected' END
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

GRANT EXECUTE ON FUNCTION get_platform_dashboard_stats() TO authenticated;
GRANT EXECUTE ON FUNCTION list_restaurant_applications(TEXT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION review_restaurant_application(UUID, TEXT, TEXT) TO authenticated;
