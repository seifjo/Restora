-- ============================================================================
-- ISIS MARKET — Row Level Security (RLS) Policies
-- Migration: 002_rls_policies.sql
--
-- Every table is protected with RLS. Users can only access data
-- belonging to their authorized restaurant(s).
--
-- Reference: PDF Sections 4, 15, 24
-- ============================================================================

-- ============================================================================
-- HELPER FUNCTION: Get user's restaurant_id
-- ============================================================================
CREATE OR REPLACE FUNCTION get_user_restaurant_id()
RETURNS UUID AS $$
    SELECT restaurant_id FROM profiles WHERE id = auth.uid()
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- ============================================================================
-- HELPER FUNCTION: Get user's role
-- ============================================================================
CREATE OR REPLACE FUNCTION get_user_role()
RETURNS TEXT AS $$
    SELECT role FROM profiles WHERE id = auth.uid()
$$ LANGUAGE sql SECURITY DEFINER STABLE;

-- ============================================================================
-- HELPER FUNCTION: Check if user has a specific permission
-- ============================================================================
CREATE OR REPLACE FUNCTION user_has_permission(perm_key TEXT)
RETURNS BOOLEAN AS $$
DECLARE
    user_role TEXT;
    has_role_perm BOOLEAN;
    user_override BOOLEAN;
BEGIN
    -- Owner has all permissions
    SELECT role INTO user_role FROM profiles WHERE id = auth.uid();
    IF user_role = 'owner' THEN RETURN TRUE; END IF;

    -- Check role-based permission
    SELECT EXISTS (
        SELECT 1 FROM role_permissions rp
        JOIN roles r ON rp.role_id = r.id
        JOIN profiles p ON r.name = p.role AND r.restaurant_id = p.restaurant_id
        WHERE p.id = auth.uid() AND rp.permission_key = perm_key
    ) INTO has_role_perm;

    -- Check user-specific override
    SELECT granted INTO user_override
    FROM user_permissions
    WHERE user_id = auth.uid() AND permission_key = perm_key;

    -- User override takes precedence
    IF user_override IS NOT NULL THEN RETURN user_override; END IF;

    RETURN COALESCE(has_role_perm, FALSE);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- ============================================================================
-- ENABLE RLS ON ALL TABLES
-- ============================================================================
ALTER TABLE restaurants ENABLE ROW LEVEL SECURITY;
ALTER TABLE branches ENABLE ROW LEVEL SECURITY;
ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE user_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE products ENABLE ROW LEVEL SECURITY;
ALTER TABLE product_options ENABLE ROW LEVEL SECURITY;
ALTER TABLE restaurant_tables ENABLE ROW LEVEL SECURITY;
ALTER TABLE orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE shifts ENABLE ROW LEVEL SECURITY;
ALTER TABLE cash_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE activity_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE printers ENABLE ROW LEVEL SECURITY;
ALTER TABLE printer_routes ENABLE ROW LEVEL SECURITY;
ALTER TABLE print_jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE ingredients ENABLE ROW LEVEL SECURITY;
ALTER TABLE recipes ENABLE ROW LEVEL SECURITY;
ALTER TABLE inventory_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE suppliers ENABLE ROW LEVEL SECURITY;
ALTER TABLE purchases ENABLE ROW LEVEL SECURITY;
ALTER TABLE purchase_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE waste ENABLE ROW LEVEL SECURITY;
ALTER TABLE backups ENABLE ROW LEVEL SECURITY;

-- ============================================================================
-- RESTAURANTS — Only members can access their restaurant
-- ============================================================================
CREATE POLICY "Users can view their restaurant"
    ON restaurants FOR SELECT
    USING (id = get_user_restaurant_id());

CREATE POLICY "Owners can update their restaurant"
    ON restaurants FOR UPDATE
    USING (id = get_user_restaurant_id() AND get_user_role() = 'owner');

-- ============================================================================
-- BRANCHES
-- ============================================================================
CREATE POLICY "Users can view branches of their restaurant"
    ON branches FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Owners can manage branches"
    ON branches FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND get_user_role() = 'owner');

-- ============================================================================
-- PROFILES
-- ============================================================================
CREATE POLICY "Users can view profiles in their restaurant"
    ON profiles FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Users can update own profile"
    ON profiles FOR UPDATE
    USING (id = auth.uid());

CREATE POLICY "Owners/managers can manage staff"
    ON profiles FOR INSERT
    WITH CHECK (restaurant_id = get_user_restaurant_id() AND user_has_permission('staff.manage'));

CREATE POLICY "Owners can update any profile in restaurant"
    ON profiles FOR UPDATE
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('staff.manage'));

-- ============================================================================
-- ROLES
-- ============================================================================
CREATE POLICY "Users can view roles in their restaurant"
    ON roles FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Owners can manage roles"
    ON roles FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('roles.manage'));

-- ============================================================================
-- PERMISSIONS — Public read (key list is not sensitive)
-- ============================================================================
CREATE POLICY "Anyone can view permissions"
    ON permissions FOR SELECT
    USING (true);

-- ============================================================================
-- ROLE_PERMISSIONS
-- ============================================================================
CREATE POLICY "Users can view role permissions"
    ON role_permissions FOR SELECT
    USING (EXISTS (
        SELECT 1 FROM roles WHERE roles.id = role_permissions.role_id
        AND roles.restaurant_id = get_user_restaurant_id()
    ));

CREATE POLICY "Owners can manage role permissions"
    ON role_permissions FOR ALL
    USING (EXISTS (
        SELECT 1 FROM roles WHERE roles.id = role_permissions.role_id
        AND roles.restaurant_id = get_user_restaurant_id()
    ) AND user_has_permission('roles.manage'));

-- ============================================================================
-- USER_PERMISSIONS
-- ============================================================================
CREATE POLICY "Users can view own permissions"
    ON user_permissions FOR SELECT
    USING (user_id = auth.uid() OR user_has_permission('roles.manage'));

CREATE POLICY "Owners can manage user permissions"
    ON user_permissions FOR ALL
    USING (user_has_permission('roles.manage'));

-- ============================================================================
-- DEVICES
-- ============================================================================
CREATE POLICY "Users can view devices in their restaurant"
    ON devices FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Authorized users can manage devices"
    ON devices FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('devices.manage'));

-- ============================================================================
-- CATEGORIES
-- ============================================================================
CREATE POLICY "Users can view categories"
    ON categories FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Authorized users can manage categories"
    ON categories FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('categories.manage'));

-- ============================================================================
-- PRODUCTS
-- ============================================================================
CREATE POLICY "Users can view products"
    ON products FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Authorized users can manage products"
    ON products FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('products.manage'));

-- ============================================================================
-- PRODUCT_OPTIONS
-- ============================================================================
CREATE POLICY "Users can view product options"
    ON product_options FOR SELECT
    USING (EXISTS (
        SELECT 1 FROM products WHERE products.id = product_options.product_id
        AND products.restaurant_id = get_user_restaurant_id()
    ));

CREATE POLICY "Authorized users can manage product options"
    ON product_options FOR ALL
    USING (EXISTS (
        SELECT 1 FROM products WHERE products.id = product_options.product_id
        AND products.restaurant_id = get_user_restaurant_id()
    ) AND user_has_permission('products.manage'));

-- ============================================================================
-- RESTAURANT_TABLES
-- ============================================================================
CREATE POLICY "Users can view tables"
    ON restaurant_tables FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Authorized users can manage tables"
    ON restaurant_tables FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('tables.manage'));

-- ============================================================================
-- ORDERS — Cashiers can create; view depends on permission
-- ============================================================================
CREATE POLICY "Users can view orders in their restaurant"
    ON orders FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Cashiers can create orders"
    ON orders FOR INSERT
    WITH CHECK (restaurant_id = get_user_restaurant_id() AND user_has_permission('orders.create'));

CREATE POLICY "Authorized users can update orders"
    ON orders FOR UPDATE
    USING (restaurant_id = get_user_restaurant_id());

-- ============================================================================
-- ORDER_ITEMS
-- ============================================================================
CREATE POLICY "Users can view order items"
    ON order_items FOR SELECT
    USING (EXISTS (
        SELECT 1 FROM orders WHERE orders.id = order_items.order_id
        AND orders.restaurant_id = get_user_restaurant_id()
    ));

CREATE POLICY "Users can create order items"
    ON order_items FOR INSERT
    WITH CHECK (EXISTS (
        SELECT 1 FROM orders WHERE orders.id = order_items.order_id
        AND orders.restaurant_id = get_user_restaurant_id()
    ));

-- ============================================================================
-- PAYMENTS
-- ============================================================================
CREATE POLICY "Users can view payments"
    ON payments FOR SELECT
    USING (EXISTS (
        SELECT 1 FROM orders WHERE orders.id = payments.order_id
        AND orders.restaurant_id = get_user_restaurant_id()
    ));

CREATE POLICY "Cashiers can create payments"
    ON payments FOR INSERT
    WITH CHECK (EXISTS (
        SELECT 1 FROM orders WHERE orders.id = payments.order_id
        AND orders.restaurant_id = get_user_restaurant_id()
    ));

CREATE POLICY "Authorized users can update payments (refund)"
    ON payments FOR UPDATE
    USING (user_has_permission('orders.refund'));

-- ============================================================================
-- SHIFTS
-- ============================================================================
CREATE POLICY "Users can view shifts"
    ON shifts FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Cashiers can create/update own shifts"
    ON shifts FOR INSERT
    WITH CHECK (restaurant_id = get_user_restaurant_id() AND cashier_id = auth.uid());

CREATE POLICY "Users can update own shifts"
    ON shifts FOR UPDATE
    USING (restaurant_id = get_user_restaurant_id()
        AND (cashier_id = auth.uid() OR user_has_permission('shifts.manage')));

-- ============================================================================
-- CASH_MOVEMENTS
-- ============================================================================
CREATE POLICY "Users can view cash movements"
    ON cash_movements FOR SELECT
    USING (EXISTS (
        SELECT 1 FROM shifts WHERE shifts.id = cash_movements.shift_id
        AND shifts.restaurant_id = get_user_restaurant_id()
    ));

CREATE POLICY "Authorized users can create cash movements"
    ON cash_movements FOR INSERT
    WITH CHECK (user_has_permission('cash.movements'));

-- ============================================================================
-- ACTIVITY_LOGS
-- ============================================================================
CREATE POLICY "Authorized users can view activity logs"
    ON activity_logs FOR SELECT
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('activity_logs.view'));

CREATE POLICY "Any authenticated user can create activity logs"
    ON activity_logs FOR INSERT
    WITH CHECK (restaurant_id = get_user_restaurant_id());

-- ============================================================================
-- PRINTERS
-- ============================================================================
CREATE POLICY "Users can view printers"
    ON printers FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Authorized users can manage printers"
    ON printers FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('printers.manage'));

-- ============================================================================
-- PRINTER_ROUTES
-- ============================================================================
CREATE POLICY "Users can view printer routes"
    ON printer_routes FOR SELECT
    USING (EXISTS (
        SELECT 1 FROM printers WHERE printers.id = printer_routes.printer_id
        AND printers.restaurant_id = get_user_restaurant_id()
    ));

CREATE POLICY "Authorized users can manage printer routes"
    ON printer_routes FOR ALL
    USING (user_has_permission('printers.manage'));

-- ============================================================================
-- PRINT_JOBS
-- ============================================================================
CREATE POLICY "Users can view print jobs"
    ON print_jobs FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Users can create print jobs"
    ON print_jobs FOR INSERT
    WITH CHECK (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Users can update print jobs"
    ON print_jobs FOR UPDATE
    USING (restaurant_id = get_user_restaurant_id());

-- ============================================================================
-- INVENTORY TABLES (ingredients, recipes, movements, suppliers, etc.)
-- ============================================================================

-- Ingredients
CREATE POLICY "Users can view ingredients"
    ON ingredients FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Authorized users can manage ingredients"
    ON ingredients FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('inventory.manage'));

-- Recipes
CREATE POLICY "Users can view recipes"
    ON recipes FOR SELECT
    USING (EXISTS (
        SELECT 1 FROM products WHERE products.id = recipes.product_id
        AND products.restaurant_id = get_user_restaurant_id()
    ));

CREATE POLICY "Authorized users can manage recipes"
    ON recipes FOR ALL
    USING (user_has_permission('inventory.manage'));

-- Inventory Movements
CREATE POLICY "Users can view inventory movements"
    ON inventory_movements FOR SELECT
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('inventory.view'));

CREATE POLICY "Authorized users can create movements"
    ON inventory_movements FOR INSERT
    WITH CHECK (restaurant_id = get_user_restaurant_id());

-- Suppliers
CREATE POLICY "Users can view suppliers"
    ON suppliers FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Authorized users can manage suppliers"
    ON suppliers FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('inventory.manage'));

-- Purchases
CREATE POLICY "Users can view purchases"
    ON purchases FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Authorized users can manage purchases"
    ON purchases FOR ALL
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('inventory.manage'));

-- Purchase Items
CREATE POLICY "Users can view purchase items"
    ON purchase_items FOR SELECT
    USING (EXISTS (
        SELECT 1 FROM purchases WHERE purchases.id = purchase_items.purchase_id
        AND purchases.restaurant_id = get_user_restaurant_id()
    ));

CREATE POLICY "Authorized users can manage purchase items"
    ON purchase_items FOR ALL
    USING (user_has_permission('inventory.manage'));

-- Waste
CREATE POLICY "Users can view waste"
    ON waste FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

CREATE POLICY "Authorized users can record waste"
    ON waste FOR INSERT
    WITH CHECK (restaurant_id = get_user_restaurant_id() AND user_has_permission('inventory.manage'));

-- ============================================================================
-- BACKUPS
-- ============================================================================
CREATE POLICY "Authorized users can view backups"
    ON backups FOR SELECT
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('backups.create'));

CREATE POLICY "Authorized users can create backups"
    ON backups FOR INSERT
    WITH CHECK (restaurant_id = get_user_restaurant_id() AND user_has_permission('backups.create'));

CREATE POLICY "Authorized users can update backups"
    ON backups FOR UPDATE
    USING (restaurant_id = get_user_restaurant_id() AND user_has_permission('backups.create'));
