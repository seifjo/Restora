-- ============================================================================
-- Seed full manager defaults + ensure owner/manager can close shifts
-- Migration: 006_seed_manager_owner_shift_permissions.sql
--
-- Problem: role_permissions was incomplete (managers often had only 1 key),
-- so the app UI stayed the same even after granting shifts.manage alone.
-- ============================================================================

-- Ensure permission keys exist
INSERT INTO permissions (key, description, category) VALUES
    ('shifts.view', 'View shift history', 'Shifts'),
    ('shifts.manage', 'Manage shifts', 'Shifts'),
    ('shifts.approve_variance', 'Approve shift cash variance', 'Shifts')
ON CONFLICT (key) DO NOTHING;

-- Grant manager defaults (including shifts.manage) for every restaurant's manager role
WITH manager_perms(permission_key) AS (
  VALUES
    ('orders.create'),
    ('orders.cancel'),
    ('orders.refund'),
    ('orders.view_all'),
    ('orders.reprint'),
    ('discounts.apply'),
    ('discounts.override_limit'),
    ('products.view'),
    ('products.manage'),
    ('categories.manage'),
    ('staff.view'),
    ('reports.view'),
    ('inventory.view'),
    ('shifts.view'),
    ('shifts.manage'),
    ('kitchen.view'),
    ('kitchen.update_status'),
    ('cash.movements')
)
INSERT INTO role_permissions (role_id, permission_key)
SELECT r.id, mp.permission_key
FROM roles r
CROSS JOIN manager_perms mp
WHERE r.name = 'manager'
ON CONFLICT (role_id, permission_key) DO NOTHING;

-- Owner role gets shifts.manage explicitly (owner already bypasses via RLS helper)
INSERT INTO role_permissions (role_id, permission_key)
SELECT r.id, 'shifts.manage'
FROM roles r
WHERE r.name = 'owner'
ON CONFLICT (role_id, permission_key) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_key)
SELECT r.id, 'shifts.view'
FROM roles r
WHERE r.name = 'owner'
ON CONFLICT (role_id, permission_key) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_key)
SELECT r.id, 'shifts.approve_variance'
FROM roles r
WHERE r.name = 'owner'
ON CONFLICT (role_id, permission_key) DO NOTHING;
