-- ============================================================================
-- Grant shift closing permissions
-- Migration: 005_grant_shift_close_permissions.sql
--
-- Backend enforcement (RLS) allows closing/updating shifts when:
--   - the authenticated user is the cashier for the shift, OR
--   - the authenticated user has permission_key = 'shifts.manage'
--
-- This migration grants 'shifts.manage' to:
--   - owner role
--   - manager role
-- ============================================================================

INSERT INTO role_permissions (role_id, permission_key)
SELECT
  r.id AS role_id,
  'shifts.manage'::TEXT AS permission_key
FROM roles r
WHERE r.name IN ('owner', 'manager')
ON CONFLICT (role_id, permission_key) DO NOTHING;

