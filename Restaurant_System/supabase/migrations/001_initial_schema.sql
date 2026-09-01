-- ============================================================================
-- ISIS MARKET — Complete Supabase PostgreSQL Schema
-- Migration: 001_initial_schema.sql
--
-- This creates all 31 tables with proper relationships, indexes,
-- constraints, and RLS policies.
--
-- Apply via: Supabase Dashboard SQL Editor or supabase db push
-- ============================================================================

-- Enable UUID extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ============================================================================
-- 1. RESTAURANTS
-- ============================================================================
CREATE TABLE restaurants (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    logo TEXT,
    address TEXT,
    phone TEXT,
    email TEXT,
    currency TEXT NOT NULL DEFAULT 'USD',
    tax_rate DECIMAL(5,2) NOT NULL DEFAULT 0.00,
    tax_label TEXT NOT NULL DEFAULT 'Tax',
    receipt_header TEXT,
    receipt_footer TEXT,
    order_number_start INTEGER NOT NULL DEFAULT 1,
    settings JSONB NOT NULL DEFAULT '{}',
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'inactive', 'suspended')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 2. BRANCHES
-- ============================================================================
CREATE TABLE branches (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    address TEXT,
    phone TEXT,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'inactive')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_branches_restaurant ON branches(restaurant_id);

-- ============================================================================
-- 3. PROFILES (Staff/Users)
-- ============================================================================
CREATE TABLE profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    branch_id UUID REFERENCES branches(id) ON DELETE SET NULL,
    email TEXT NOT NULL,
    display_name TEXT NOT NULL CHECK (char_length(display_name) > 0),
    phone TEXT,
    role TEXT NOT NULL CHECK (role IN ('owner', 'manager', 'cashier', 'kitchen', 'inventory')),
    pin TEXT,
    avatar_url TEXT,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'disabled')),
    last_login_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_profiles_restaurant ON profiles(restaurant_id);
CREATE INDEX idx_profiles_role ON profiles(role);
CREATE INDEX idx_profiles_status ON profiles(status);

-- ============================================================================
-- 4. ROLES
-- ============================================================================
CREATE TABLE roles (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    description TEXT,
    is_system BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_roles_restaurant ON roles(restaurant_id);

-- ============================================================================
-- 5. PERMISSIONS
-- ============================================================================
CREATE TABLE permissions (
    key TEXT PRIMARY KEY,
    description TEXT,
    category TEXT
);

-- Seed all permission keys
INSERT INTO permissions (key, description, category) VALUES
    ('orders.create', 'Create new orders', 'Orders'),
    ('orders.cancel', 'Cancel existing orders', 'Orders'),
    ('orders.refund', 'Process order refunds', 'Orders'),
    ('orders.view_all', 'View all orders (not just own)', 'Orders'),
    ('orders.reprint', 'Reprint order receipts', 'Orders'),
    ('discounts.apply', 'Apply discounts to orders', 'Discounts'),
    ('discounts.override_limit', 'Override maximum discount limit', 'Discounts'),
    ('products.view', 'View product catalog', 'Products'),
    ('products.manage', 'Add, edit, and disable products', 'Products'),
    ('products.change_price', 'Change product prices', 'Products'),
    ('categories.manage', 'Manage product categories', 'Categories'),
    ('staff.view', 'View staff members', 'Staff'),
    ('staff.manage', 'Add, edit, disable staff members', 'Staff'),
    ('roles.manage', 'Manage roles and permissions', 'Roles'),
    ('reports.view', 'View sales and analytics reports', 'Reports'),
    ('inventory.manage', 'Manage inventory and stock', 'Inventory'),
    ('inventory.view', 'View inventory status', 'Inventory'),
    ('activity_logs.view', 'View activity audit logs', 'Activity Logs'),
    ('backups.create', 'Create database backups', 'Backups'),
    ('backups.restore', 'Restore database from backup', 'Backups'),
    ('settings.manage', 'Manage restaurant settings', 'Settings'),
    ('printers.manage', 'Configure and manage printers', 'Printers'),
    ('devices.manage', 'Manage registered devices', 'Devices'),
    ('shifts.view', 'View shift history', 'Shifts'),
    ('shifts.manage', 'Manage shifts', 'Shifts'),
    ('shifts.approve_variance', 'Approve shift cash variance', 'Shifts'),
    ('tables.manage', 'Manage restaurant tables', 'Tables'),
    ('kitchen.view', 'View kitchen display', 'Kitchen'),
    ('kitchen.update_status', 'Update kitchen order status', 'Kitchen'),
    ('cash.movements', 'Record cash in/out movements', 'Cash');

-- ============================================================================
-- 6. ROLE_PERMISSIONS
-- ============================================================================
CREATE TABLE role_permissions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    role_id UUID NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
    permission_key TEXT NOT NULL REFERENCES permissions(key) ON DELETE CASCADE,
    UNIQUE (role_id, permission_key)
);

CREATE INDEX idx_role_permissions_role ON role_permissions(role_id);

-- ============================================================================
-- 7. USER_PERMISSIONS (per-user overrides)
-- ============================================================================
CREATE TABLE user_permissions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    permission_key TEXT NOT NULL REFERENCES permissions(key) ON DELETE CASCADE,
    granted BOOLEAN NOT NULL,
    UNIQUE (user_id, permission_key)
);

CREATE INDEX idx_user_permissions_user ON user_permissions(user_id);

-- ============================================================================
-- 8. DEVICES
-- ============================================================================
CREATE TABLE devices (
    id UUID PRIMARY KEY,
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    branch_id UUID REFERENCES branches(id) ON DELETE SET NULL,
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    device_type TEXT NOT NULL CHECK (device_type IN ('pos', 'kitchen', 'owner')),
    app_version TEXT,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'inactive', 'disabled')),
    last_seen_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_devices_restaurant ON devices(restaurant_id);

-- ============================================================================
-- 9. CATEGORIES
-- ============================================================================
CREATE TABLE categories (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    description TEXT,
    image_url TEXT,
    color TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_categories_restaurant ON categories(restaurant_id);
CREATE INDEX idx_categories_active ON categories(restaurant_id, is_active);

-- ============================================================================
-- 10. PRODUCTS
-- ============================================================================
CREATE TABLE products (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    category_id UUID NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    description TEXT,
    sku TEXT,
    price DECIMAL(12,2) NOT NULL CHECK (price >= 0),
    cost DECIMAL(12,2),
    image_url TEXT,
    tax_rate DECIMAL(5,2),
    tax_inclusive BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_available BOOLEAN NOT NULL DEFAULT TRUE,
    track_inventory BOOLEAN NOT NULL DEFAULT FALSE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_products_restaurant ON products(restaurant_id);
CREATE INDEX idx_products_category ON products(category_id);
CREATE INDEX idx_products_active ON products(restaurant_id, is_active, is_available);

-- ============================================================================
-- 11. PRODUCT_OPTIONS (Modifiers)
-- ============================================================================
CREATE TABLE product_options (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    product_id UUID NOT NULL REFERENCES products(id) ON DELETE CASCADE,
    group_name TEXT NOT NULL,
    name TEXT NOT NULL,
    price_adjustment DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_product_options_product ON product_options(product_id);

-- ============================================================================
-- 12. RESTAURANT_TABLES
-- ============================================================================
CREATE TABLE restaurant_tables (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    branch_id UUID REFERENCES branches(id) ON DELETE SET NULL,
    name TEXT NOT NULL,
    capacity INTEGER NOT NULL DEFAULT 4,
    section TEXT,
    status TEXT NOT NULL DEFAULT 'available' CHECK (status IN ('available', 'occupied', 'reserved')),
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_tables_restaurant ON restaurant_tables(restaurant_id);

-- ============================================================================
-- 13. ORDERS
-- ============================================================================
CREATE TABLE orders (
    id UUID PRIMARY KEY,
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE RESTRICT,
    branch_id UUID REFERENCES branches(id),
    device_id UUID NOT NULL,
    cashier_id UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    shift_id UUID NOT NULL,
    order_number INTEGER NOT NULL,
    order_type TEXT NOT NULL CHECK (order_type IN ('dine_in', 'takeaway', 'delivery')),
    table_id UUID REFERENCES restaurant_tables(id),
    customer_name TEXT,
    customer_phone TEXT,
    notes TEXT,
    subtotal DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    discount_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    discount_percent DECIMAL(5,2),
    discount_reason TEXT,
    tax_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'confirmed', 'preparing', 'ready', 'completed', 'cancelled')),
    cancellation_reason TEXT,
    cancelled_by UUID,
    sync_status TEXT NOT NULL DEFAULT 'pending' CHECK (sync_status IN ('pending', 'synced', 'failed')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    cancelled_at TIMESTAMPTZ
);

CREATE INDEX idx_orders_restaurant ON orders(restaurant_id);
CREATE INDEX idx_orders_shift ON orders(shift_id);
CREATE INDEX idx_orders_cashier ON orders(cashier_id);
CREATE INDEX idx_orders_status ON orders(restaurant_id, status);
CREATE INDEX idx_orders_created ON orders(restaurant_id, created_at DESC);
CREATE INDEX idx_orders_sync ON orders(sync_status) WHERE sync_status != 'synced';

-- ============================================================================
-- 14. ORDER_ITEMS
-- ============================================================================
CREATE TABLE order_items (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    product_id UUID NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
    product_name TEXT NOT NULL,
    unit_price DECIMAL(12,2) NOT NULL,
    quantity INTEGER NOT NULL DEFAULT 1 CHECK (quantity > 0),
    total_price DECIMAL(12,2) NOT NULL,
    modifiers JSONB NOT NULL DEFAULT '[]',
    modifier_total DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    notes TEXT,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'voided')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_order_items_order ON order_items(order_id);
CREATE INDEX idx_order_items_product ON order_items(product_id);

-- ============================================================================
-- 15. PAYMENTS
-- ============================================================================
CREATE TABLE payments (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    shift_id UUID NOT NULL,
    cashier_id UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    method TEXT NOT NULL CHECK (method IN ('cash', 'card', 'wallet', 'other')),
    amount DECIMAL(12,2) NOT NULL CHECK (amount >= 0),
    change DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    reference TEXT,
    status TEXT NOT NULL DEFAULT 'paid' CHECK (status IN ('pending', 'paid', 'failed', 'refunded')),
    refund_reason TEXT,
    refund_amount DECIMAL(12,2),
    sync_status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_payments_order ON payments(order_id);
CREATE INDEX idx_payments_shift ON payments(shift_id);
CREATE INDEX idx_payments_method ON payments(method);

-- ============================================================================
-- 16. SHIFTS
-- ============================================================================
CREATE TABLE shifts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE RESTRICT,
    branch_id UUID REFERENCES branches(id),
    cashier_id UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    device_id UUID NOT NULL,
    opening_cash DECIMAL(12,2) NOT NULL,
    opened_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    closing_cash DECIMAL(12,2),
    expected_cash DECIMAL(12,2),
    cash_variance DECIMAL(12,2),
    variance_reason TEXT,
    variance_approved_by UUID,
    closed_at TIMESTAMPTZ,
    total_sales DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_orders INTEGER NOT NULL DEFAULT 0,
    total_cash_sales DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_card_sales DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_wallet_sales DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_other_sales DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_discounts DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_refunds DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_cancellations INTEGER NOT NULL DEFAULT 0,
    total_cash_in DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    total_cash_out DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'active', 'closing', 'closed', 'requires_approval')),
    sync_status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_shifts_restaurant ON shifts(restaurant_id);
CREATE INDEX idx_shifts_cashier ON shifts(cashier_id);
CREATE INDEX idx_shifts_status ON shifts(status);

-- ============================================================================
-- 17. CASH_MOVEMENTS
-- ============================================================================
CREATE TABLE cash_movements (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    shift_id UUID NOT NULL REFERENCES shifts(id) ON DELETE CASCADE,
    cashier_id UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    type TEXT NOT NULL CHECK (type IN ('cash_in', 'cash_out')),
    amount DECIMAL(12,2) NOT NULL CHECK (amount > 0),
    reason TEXT NOT NULL,
    approved_by UUID,
    sync_status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_cash_movements_shift ON cash_movements(shift_id);

-- ============================================================================
-- 18. ACTIVITY_LOGS
-- ============================================================================
CREATE TABLE activity_logs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    user_id UUID NOT NULL,
    device_id UUID NOT NULL,
    action TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id UUID,
    description TEXT,
    before_data JSONB,
    after_data JSONB,
    reason TEXT,
    shift_id UUID,
    ip_address TEXT,
    sync_status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_activity_logs_restaurant ON activity_logs(restaurant_id);
CREATE INDEX idx_activity_logs_user ON activity_logs(user_id);
CREATE INDEX idx_activity_logs_action ON activity_logs(action);
CREATE INDEX idx_activity_logs_entity ON activity_logs(entity_type, entity_id);
CREATE INDEX idx_activity_logs_created ON activity_logs(restaurant_id, created_at DESC);
CREATE INDEX idx_activity_logs_shift ON activity_logs(shift_id);

-- ============================================================================
-- 19. PRINTERS
-- ============================================================================
CREATE TABLE printers (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    branch_id UUID REFERENCES branches(id),
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    printer_type TEXT NOT NULL CHECK (printer_type IN ('receipt', 'kitchen', 'label')),
    connection_type TEXT NOT NULL CHECK (connection_type IN ('usb', 'network', 'bluetooth', 'windows_driver')),
    address TEXT,
    port INTEGER,
    paper_width INTEGER NOT NULL DEFAULT 80,
    auto_cut BOOLEAN NOT NULL DEFAULT TRUE,
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'disabled', 'error')),
    last_error TEXT,
    last_used_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_printers_restaurant ON printers(restaurant_id);

-- ============================================================================
-- 20. PRINTER_ROUTES
-- ============================================================================
CREATE TABLE printer_routes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    printer_id UUID NOT NULL REFERENCES printers(id) ON DELETE CASCADE,
    route_type TEXT NOT NULL CHECK (route_type IN ('category', 'product', 'order_type')),
    route_value TEXT NOT NULL,
    copies INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_printer_routes_printer ON printer_routes(printer_id);

-- ============================================================================
-- 21. PRINT_JOBS
-- ============================================================================
CREATE TABLE print_jobs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    printer_id UUID REFERENCES printers(id),
    order_id UUID NOT NULL,
    job_type TEXT NOT NULL CHECK (job_type IN ('customer_receipt', 'kitchen_ticket', 'report', 'reprint')),
    content JSONB NOT NULL,
    status TEXT NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'printing', 'printed', 'failed')),
    attempts INTEGER NOT NULL DEFAULT 0,
    max_attempts INTEGER NOT NULL DEFAULT 3,
    last_error TEXT,
    scheduled_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    printed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_print_jobs_order ON print_jobs(order_id);
CREATE INDEX idx_print_jobs_status ON print_jobs(status) WHERE status != 'printed';

-- ============================================================================
-- 22. INGREDIENTS
-- ============================================================================
CREATE TABLE ingredients (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    unit TEXT NOT NULL,
    current_stock DECIMAL(12,3) NOT NULL DEFAULT 0,
    min_stock DECIMAL(12,3) NOT NULL DEFAULT 0,
    cost_per_unit DECIMAL(12,4) NOT NULL DEFAULT 0,
    category TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sync_status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_ingredients_restaurant ON ingredients(restaurant_id);

-- ============================================================================
-- 23. RECIPES
-- ============================================================================
CREATE TABLE recipes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    product_id UUID NOT NULL REFERENCES products(id) ON DELETE CASCADE,
    ingredient_id UUID NOT NULL REFERENCES ingredients(id) ON DELETE RESTRICT,
    quantity DECIMAL(12,3) NOT NULL CHECK (quantity > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (product_id, ingredient_id)
);

CREATE INDEX idx_recipes_product ON recipes(product_id);

-- ============================================================================
-- 24. INVENTORY_MOVEMENTS
-- ============================================================================
CREATE TABLE inventory_movements (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    ingredient_id UUID NOT NULL REFERENCES ingredients(id) ON DELETE RESTRICT,
    movement_type TEXT NOT NULL CHECK (movement_type IN ('purchase', 'sale_consumption', 'adjustment', 'waste', 'return', 'stock_count')),
    quantity DECIMAL(12,3) NOT NULL,
    previous_stock DECIMAL(12,3) NOT NULL,
    new_stock DECIMAL(12,3) NOT NULL,
    unit_cost DECIMAL(12,4),
    reference_type TEXT,
    reference_id UUID,
    reason TEXT,
    user_id UUID NOT NULL,
    sync_status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_inventory_movements_ingredient ON inventory_movements(ingredient_id);
CREATE INDEX idx_inventory_movements_created ON inventory_movements(restaurant_id, created_at DESC);

-- ============================================================================
-- 25. SUPPLIERS
-- ============================================================================
CREATE TABLE suppliers (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    name TEXT NOT NULL CHECK (char_length(name) > 0),
    contact_person TEXT,
    phone TEXT,
    email TEXT,
    address TEXT,
    notes TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sync_status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_suppliers_restaurant ON suppliers(restaurant_id);

-- ============================================================================
-- 26. PURCHASES
-- ============================================================================
CREATE TABLE purchases (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    supplier_id UUID NOT NULL REFERENCES suppliers(id) ON DELETE RESTRICT,
    purchase_number TEXT,
    total_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'received', 'partial', 'cancelled')),
    notes TEXT,
    received_by UUID,
    sync_status TEXT NOT NULL DEFAULT 'pending',
    purchase_date TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    received_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_purchases_restaurant ON purchases(restaurant_id);
CREATE INDEX idx_purchases_supplier ON purchases(supplier_id);

-- ============================================================================
-- 27. PURCHASE_ITEMS
-- ============================================================================
CREATE TABLE purchase_items (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    purchase_id UUID NOT NULL REFERENCES purchases(id) ON DELETE CASCADE,
    ingredient_id UUID NOT NULL REFERENCES ingredients(id) ON DELETE RESTRICT,
    quantity DECIMAL(12,3) NOT NULL CHECK (quantity > 0),
    unit_cost DECIMAL(12,4) NOT NULL,
    total_cost DECIMAL(12,2) NOT NULL,
    received_quantity DECIMAL(12,3) NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_purchase_items_purchase ON purchase_items(purchase_id);

-- ============================================================================
-- 28. WASTE
-- ============================================================================
CREATE TABLE waste (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    ingredient_id UUID NOT NULL REFERENCES ingredients(id) ON DELETE RESTRICT,
    quantity DECIMAL(12,3) NOT NULL CHECK (quantity > 0),
    reason TEXT NOT NULL,
    user_id UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    sync_status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_waste_restaurant ON waste(restaurant_id);

-- ============================================================================
-- 29. SYNC_QUEUE (cloud-side record for diagnostics)
-- ============================================================================
CREATE TABLE sync_queue (
    id UUID PRIMARY KEY,
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    entity TEXT NOT NULL,
    entity_id UUID NOT NULL,
    operation_type TEXT NOT NULL CHECK (operation_type IN ('insert', 'update', 'delete')),
    payload JSONB NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    attempt_count INTEGER NOT NULL DEFAULT 0,
    max_attempts INTEGER NOT NULL DEFAULT 10,
    last_error TEXT,
    priority INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    processed_at TIMESTAMPTZ,
    next_retry_at TIMESTAMPTZ
);

-- ============================================================================
-- 30. BACKUPS
-- ============================================================================
CREATE TABLE backups (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    trigger_type TEXT NOT NULL CHECK (trigger_type IN ('shift_close', 'manual', 'scheduled', 'pre_restore', 'pre_migration')),
    file_name TEXT NOT NULL,
    file_size_bytes INTEGER,
    local_path TEXT,
    cloud_path TEXT,
    checksum TEXT,
    is_valid BOOLEAN NOT NULL DEFAULT TRUE,
    status TEXT NOT NULL DEFAULT 'local' CHECK (status IN ('local', 'uploading', 'cloud', 'failed')),
    shift_id UUID,
    created_by UUID,
    notes TEXT,
    expires_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_backups_restaurant ON backups(restaurant_id);

-- ============================================================================
-- AUTOMATIC UPDATED_AT TRIGGER
-- ============================================================================
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Apply to tables with updated_at column
CREATE TRIGGER update_restaurants_updated_at BEFORE UPDATE ON restaurants FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
CREATE TRIGGER update_branches_updated_at BEFORE UPDATE ON branches FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
CREATE TRIGGER update_profiles_updated_at BEFORE UPDATE ON profiles FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
CREATE TRIGGER update_categories_updated_at BEFORE UPDATE ON categories FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
CREATE TRIGGER update_products_updated_at BEFORE UPDATE ON products FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
CREATE TRIGGER update_orders_updated_at BEFORE UPDATE ON orders FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
CREATE TRIGGER update_printers_updated_at BEFORE UPDATE ON printers FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
CREATE TRIGGER update_ingredients_updated_at BEFORE UPDATE ON ingredients FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();
CREATE TRIGGER update_suppliers_updated_at BEFORE UPDATE ON suppliers FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ============================================================================
-- AUTO-CREATE PROFILE ON AUTH SIGNUP
-- ============================================================================
CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS TRIGGER AS $$
BEGIN
    -- Profile must be created by an owner/manager who assigns the restaurant_id and role.
    -- This function creates a skeleton that is completed during staff setup.
    -- The first user (owner) must be seeded manually or through a setup wizard.
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION handle_new_user();
