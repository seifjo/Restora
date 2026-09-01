-- ============================================================================
-- Phase 2 — Row Level Security for platform tables
-- Migration: 020_rls_platform_tables.sql
-- ============================================================================

-- Enable RLS on all new tables
ALTER TABLE customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE customer_addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE customer_favorites ENABLE ROW LEVEL SECURITY;
ALTER TABLE product_option_groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_status_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE coupons ENABLE ROW LEVEL SECURITY;
ALTER TABLE coupon_redemptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE advertisements ENABLE ROW LEVEL SECURITY;
ALTER TABLE commission_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE wallet_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_financials ENABLE ROW LEVEL SECURITY;
ALTER TABLE reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE rider_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE rider_location_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE chat_threads ENABLE ROW LEVEL SECURITY;
ALTER TABLE chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE notification_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform_admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE restaurant_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE driver_applications ENABLE ROW LEVEL SECURITY;

-- ---------------------------------------------------------------------------
-- CUSTOMERS
-- ---------------------------------------------------------------------------
CREATE POLICY "Customers can view own profile"
    ON customers FOR SELECT
    USING (id = auth.uid() OR is_platform_admin());

CREATE POLICY "Customers can update own profile"
    ON customers FOR UPDATE
    USING (id = auth.uid())
    WITH CHECK (id = auth.uid());

CREATE POLICY "Customers can insert own profile on signup"
    ON customers FOR INSERT
    WITH CHECK (id = auth.uid());

CREATE POLICY "Platform admins manage customers"
    ON customers FOR ALL
    USING (is_platform_admin());

-- ---------------------------------------------------------------------------
-- CUSTOMER ADDRESSES
-- ---------------------------------------------------------------------------
CREATE POLICY "Customers manage own addresses"
    ON customer_addresses FOR ALL
    USING (customer_id = get_customer_id())
    WITH CHECK (customer_id = get_customer_id());

CREATE POLICY "Restaurant staff view addresses for their orders"
    ON customer_addresses FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.customer_address_id = customer_addresses.id
              AND o.restaurant_id = get_user_restaurant_id()
        )
    );

CREATE POLICY "Platform admins view all addresses"
    ON customer_addresses FOR SELECT
    USING (is_platform_admin());

-- ---------------------------------------------------------------------------
-- CUSTOMER FAVORITES
-- ---------------------------------------------------------------------------
CREATE POLICY "Customers manage own favorites"
    ON customer_favorites FOR ALL
    USING (customer_id = get_customer_id())
    WITH CHECK (customer_id = get_customer_id());

-- ---------------------------------------------------------------------------
-- PRODUCT OPTION GROUPS (public read for active products)
-- ---------------------------------------------------------------------------
CREATE POLICY "Anyone can view active option groups"
    ON product_option_groups FOR SELECT
    USING (
        is_active = TRUE
        AND EXISTS (
            SELECT 1 FROM products p
            WHERE p.id = product_option_groups.product_id
              AND p.is_active = TRUE
        )
    );

CREATE POLICY "Restaurant staff manage option groups"
    ON product_option_groups FOR ALL
    USING (
        EXISTS (
            SELECT 1 FROM products p
            WHERE p.id = product_option_groups.product_id
              AND p.restaurant_id = get_user_restaurant_id()
        )
        AND user_has_permission('products.manage')
    );

-- ---------------------------------------------------------------------------
-- ORDER STATUS EVENTS
-- ---------------------------------------------------------------------------
CREATE POLICY "Restaurant staff view order events"
    ON order_status_events FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = order_status_events.order_id
              AND o.restaurant_id = get_user_restaurant_id()
        )
    );

CREATE POLICY "Customers view own order events"
    ON order_status_events FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = order_status_events.order_id
              AND o.customer_id = get_customer_id()
        )
    );

CREATE POLICY "Riders view assigned order events"
    ON order_status_events FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = order_status_events.order_id
              AND o.rider_id = get_rider_id_for_auth()
        )
    );

CREATE POLICY "Platform admins view all order events"
    ON order_status_events FOR SELECT
    USING (is_platform_admin());

CREATE POLICY "System insert order events"
    ON order_status_events FOR INSERT
    WITH CHECK (true);

-- ---------------------------------------------------------------------------
-- COUPONS & REDEMPTIONS
-- ---------------------------------------------------------------------------
CREATE POLICY "Public view active coupons"
    ON coupons FOR SELECT
    USING (
        is_active = TRUE
        AND (starts_at IS NULL OR starts_at <= NOW())
        AND (expires_at IS NULL OR expires_at >= NOW())
        AND (
            restaurant_id IS NULL
            OR restaurant_id = get_user_restaurant_id()
        )
    );

CREATE POLICY "Restaurant managers manage coupons"
    ON coupons FOR ALL
    USING (
        restaurant_id = get_user_restaurant_id()
        AND get_user_role() IN ('owner', 'manager')
    );

CREATE POLICY "Platform admins manage all coupons"
    ON coupons FOR ALL
    USING (is_platform_admin());

CREATE POLICY "View coupon redemptions"
    ON coupon_redemptions FOR SELECT
    USING (
        customer_id = get_customer_id()
        OR is_platform_admin()
        OR EXISTS (
            SELECT 1 FROM orders o
            JOIN coupons c ON c.id = coupon_redemptions.coupon_id
            WHERE o.id = coupon_redemptions.order_id
              AND (o.restaurant_id = get_user_restaurant_id() OR c.restaurant_id IS NULL)
        )
    );

CREATE POLICY "Insert coupon redemptions via service"
    ON coupon_redemptions FOR INSERT
    WITH CHECK (
        customer_id = get_customer_id() OR is_platform_admin()
    );

-- ---------------------------------------------------------------------------
-- OFFERS & ADVERTISEMENTS
-- ---------------------------------------------------------------------------
CREATE POLICY "Public view active offers"
    ON offers FOR SELECT
    USING (
        is_active = TRUE
        AND (starts_at IS NULL OR starts_at <= NOW())
        AND (expires_at IS NULL OR expires_at >= NOW())
    );

CREATE POLICY "Restaurant managers manage offers"
    ON offers FOR ALL
    USING (
        restaurant_id = get_user_restaurant_id()
        AND get_user_role() IN ('owner', 'manager')
    );

CREATE POLICY "Public view active advertisements"
    ON advertisements FOR SELECT
    USING (
        is_active = TRUE
        AND (starts_at IS NULL OR starts_at <= NOW())
        AND (expires_at IS NULL OR expires_at >= NOW())
    );

CREATE POLICY "Platform admins manage advertisements"
    ON advertisements FOR ALL
    USING (is_platform_admin());

-- ---------------------------------------------------------------------------
-- COMMISSION SETTINGS
-- ---------------------------------------------------------------------------
CREATE POLICY "Restaurant owners view own commission"
    ON commission_settings FOR SELECT
    USING (
        scope_type = 'platform_default'
        OR restaurant_id = get_user_restaurant_id()
        OR is_platform_admin()
    );

CREATE POLICY "Platform admins manage commission"
    ON commission_settings FOR ALL
    USING (is_platform_admin());

-- ---------------------------------------------------------------------------
-- WALLETS & TRANSACTIONS
-- ---------------------------------------------------------------------------
CREATE POLICY "Owners view own wallet"
    ON wallets FOR SELECT
    USING (
        (owner_type = 'customer' AND owner_id = get_customer_id())
        OR (owner_type = 'restaurant' AND owner_id = get_user_restaurant_id())
        OR (owner_type = 'driver' AND owner_id = get_rider_id_for_auth())
        OR is_platform_admin()
    );

CREATE POLICY "Platform admins manage wallets"
    ON wallets FOR ALL
    USING (is_platform_admin());

CREATE POLICY "View own wallet transactions"
    ON wallet_transactions FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM wallets w
            WHERE w.id = wallet_transactions.wallet_id
              AND (
                  (w.owner_type = 'customer' AND w.owner_id = get_customer_id())
                  OR (w.owner_type = 'restaurant' AND w.owner_id = get_user_restaurant_id())
                  OR (w.owner_type = 'driver' AND w.owner_id = get_rider_id_for_auth())
                  OR is_platform_admin()
              )
        )
    );

-- Inserts only via apply_wallet_transaction() SECURITY DEFINER function
CREATE POLICY "Service role inserts wallet transactions"
    ON wallet_transactions FOR INSERT
    WITH CHECK (is_platform_admin());

-- ---------------------------------------------------------------------------
-- ORDER FINANCIALS
-- ---------------------------------------------------------------------------
CREATE POLICY "Restaurant staff view order financials"
    ON order_financials FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = order_financials.order_id
              AND o.restaurant_id = get_user_restaurant_id()
        )
    );

CREATE POLICY "Customers view own order financials"
    ON order_financials FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = order_financials.order_id
              AND o.customer_id = get_customer_id()
        )
    );

CREATE POLICY "Platform admins manage order financials"
    ON order_financials FOR ALL
    USING (is_platform_admin());

-- ---------------------------------------------------------------------------
-- REVIEWS
-- ---------------------------------------------------------------------------
CREATE POLICY "Public view visible reviews"
    ON reviews FOR SELECT
    USING (is_visible = TRUE OR customer_id = get_customer_id() OR is_platform_admin());

CREATE POLICY "Customers create reviews for own completed orders"
    ON reviews FOR INSERT
    WITH CHECK (
        customer_id = get_customer_id()
        AND EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = reviews.order_id
              AND o.customer_id = get_customer_id()
              AND o.status IN ('delivered', 'completed')
        )
    );

CREATE POLICY "Customers update own reviews"
    ON reviews FOR UPDATE
    USING (customer_id = get_customer_id());

CREATE POLICY "Platform admins manage reviews"
    ON reviews FOR ALL
    USING (is_platform_admin());

-- ---------------------------------------------------------------------------
-- RIDER LOCATIONS
-- Note: Delivra currently uses anon auth — location upsert is open by rider_id.
-- Tighten when drivers migrate to Supabase Auth (Phase 3).
-- ---------------------------------------------------------------------------
CREATE POLICY "Riders upsert own location"
    ON rider_locations FOR ALL
    USING (true)
    WITH CHECK (true);

CREATE POLICY "Customers view driver on own active order"
    ON rider_locations FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.rider_id = rider_locations.rider_id
              AND o.customer_id = get_customer_id()
              AND o.status IN (
                  'driver_assigned', 'driver_arrived_at_restaurant',
                  'out_for_delivery', 'picked_up', 'on_the_way',
                  'driver_arrived', 'delivered'
              )
        )
        OR is_platform_admin()
        OR EXISTS (
            SELECT 1 FROM orders o
            WHERE o.rider_id = rider_locations.rider_id
              AND o.restaurant_id = get_user_restaurant_id()
        )
    );

CREATE POLICY "Riders insert location history"
    ON rider_location_history FOR INSERT
    WITH CHECK (rider_id = get_rider_id_for_auth() OR true);

CREATE POLICY "View location history for authorized parties"
    ON rider_location_history FOR SELECT
    USING (
        is_platform_admin()
        OR EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = rider_location_history.order_id
              AND (
                  o.customer_id = get_customer_id()
                  OR o.restaurant_id = get_user_restaurant_id()
              )
        )
    );

-- ---------------------------------------------------------------------------
-- CHAT
-- ---------------------------------------------------------------------------
CREATE POLICY "Participants view chat threads"
    ON chat_threads FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = chat_threads.order_id
              AND (
                  o.customer_id = get_customer_id()
                  OR o.restaurant_id = get_user_restaurant_id()
                  OR o.rider_id = get_rider_id_for_auth()
                  OR is_platform_admin()
              )
        )
    );

CREATE POLICY "Participants create chat threads"
    ON chat_threads FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = chat_threads.order_id
              AND (
                  o.customer_id = get_customer_id()
                  OR o.restaurant_id = get_user_restaurant_id()
                  OR o.rider_id = get_rider_id_for_auth()
              )
        )
    );

CREATE POLICY "Participants view messages"
    ON chat_messages FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM chat_threads t
            JOIN orders o ON o.id = t.order_id
            WHERE t.id = chat_messages.thread_id
              AND (
                  o.customer_id = get_customer_id()
                  OR o.restaurant_id = get_user_restaurant_id()
                  OR o.rider_id = get_rider_id_for_auth()
                  OR is_platform_admin()
              )
        )
    );

CREATE POLICY "Participants send messages"
    ON chat_messages FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM chat_threads t
            JOIN orders o ON o.id = t.order_id
            WHERE t.id = chat_messages.thread_id
              AND t.is_closed = FALSE
              AND (
                  (chat_messages.sender_type = 'customer' AND o.customer_id = get_customer_id())
                  OR (chat_messages.sender_type = 'restaurant_staff' AND o.restaurant_id = get_user_restaurant_id())
                  OR (chat_messages.sender_type = 'driver' AND o.rider_id = get_rider_id_for_auth())
                  OR is_platform_admin()
              )
        )
    );

CREATE POLICY "Recipients mark messages read"
    ON chat_messages FOR UPDATE
    USING (
        EXISTS (
            SELECT 1 FROM chat_threads t
            JOIN orders o ON o.id = t.order_id
            WHERE t.id = chat_messages.thread_id
              AND (
                  o.customer_id = get_customer_id()
                  OR o.restaurant_id = get_user_restaurant_id()
                  OR o.rider_id = get_rider_id_for_auth()
              )
        )
    );

-- ---------------------------------------------------------------------------
-- NOTIFICATIONS
-- ---------------------------------------------------------------------------
CREATE POLICY "Users manage own notification tokens"
    ON notification_tokens FOR ALL
    USING (
        (user_type = 'customer' AND user_id = get_customer_id())
        OR (user_type = 'staff' AND user_id = auth.uid())
        OR (user_type = 'driver' AND user_id = get_rider_id_for_auth())
        OR (user_type = 'admin' AND user_id = auth.uid() AND is_platform_admin())
    )
    WITH CHECK (
        (user_type = 'customer' AND user_id = get_customer_id())
        OR (user_type = 'staff' AND user_id = auth.uid())
        OR (user_type = 'driver' AND user_id = get_rider_id_for_auth())
        OR (user_type = 'admin' AND user_id = auth.uid())
    );

CREATE POLICY "Recipients view own notifications"
    ON notifications FOR SELECT
    USING (
        (recipient_type = 'customer' AND recipient_id = get_customer_id())
        OR (recipient_type = 'staff' AND recipient_id = auth.uid())
        OR (recipient_type = 'driver' AND recipient_id = get_rider_id_for_auth())
        OR (recipient_type = 'admin' AND recipient_id = auth.uid() AND is_platform_admin())
    );

CREATE POLICY "Recipients update own notifications"
    ON notifications FOR UPDATE
    USING (
        (recipient_type = 'customer' AND recipient_id = get_customer_id())
        OR (recipient_type = 'staff' AND recipient_id = auth.uid())
        OR (recipient_type = 'driver' AND recipient_id = get_rider_id_for_auth())
        OR (recipient_type = 'admin' AND recipient_id = auth.uid())
    );

CREATE POLICY "Service inserts notifications"
    ON notifications FOR INSERT
    WITH CHECK (is_platform_admin() OR auth.uid() IS NOT NULL);

-- ---------------------------------------------------------------------------
-- PLATFORM ADMIN TABLES
-- ---------------------------------------------------------------------------
CREATE POLICY "Admins view own admin profile"
    ON platform_admins FOR SELECT
    USING (id = auth.uid() OR is_super_admin());

CREATE POLICY "Super admins manage platform admins"
    ON platform_admins FOR ALL
    USING (is_super_admin());

CREATE POLICY "Applicants view own restaurant application"
    ON restaurant_applications FOR SELECT
    USING (applicant_user_id = auth.uid() OR is_platform_admin());

CREATE POLICY "Anyone authenticated can apply"
    ON restaurant_applications FOR INSERT
    WITH CHECK (applicant_user_id = auth.uid() OR applicant_user_id IS NULL);

CREATE POLICY "Platform admins manage restaurant applications"
    ON restaurant_applications FOR ALL
    USING (is_platform_admin());

CREATE POLICY "Applicants view own driver application"
    ON driver_applications FOR SELECT
    USING (applicant_user_id = auth.uid() OR is_platform_admin());

CREATE POLICY "Anyone can submit driver application"
    ON driver_applications FOR INSERT
    WITH CHECK (true);

CREATE POLICY "Platform admins manage driver applications"
    ON driver_applications FOR ALL
    USING (is_platform_admin());

-- ---------------------------------------------------------------------------
-- Extend restaurants/products public read for customer app discovery
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Public view active restaurants" ON restaurants;
CREATE POLICY "Public view active restaurants"
    ON restaurants FOR SELECT
    USING (status = 'active' AND availability_status <> 'temporarily_unavailable');

DROP POLICY IF EXISTS "Public view active products" ON products;
CREATE POLICY "Public view active products"
    ON products FOR SELECT
    USING (
        is_active = TRUE AND is_available = TRUE
        AND EXISTS (
            SELECT 1 FROM restaurants r
            WHERE r.id = products.restaurant_id AND r.status = 'active'
        )
    );

DROP POLICY IF EXISTS "Public view active categories" ON categories;
CREATE POLICY "Public view active categories"
    ON categories FOR SELECT
    USING (
        is_active = TRUE
        AND EXISTS (
            SELECT 1 FROM restaurants r
            WHERE r.id = categories.restaurant_id AND r.status = 'active'
        )
    );

DROP POLICY IF EXISTS "Public view product options" ON product_options;
CREATE POLICY "Public view product options"
    ON product_options FOR SELECT
    USING (
        is_active = TRUE
        AND EXISTS (
            SELECT 1 FROM products p
            JOIN restaurants r ON r.id = p.restaurant_id
            WHERE p.id = product_options.product_id
              AND p.is_active = TRUE AND r.status = 'active'
        )
    );

-- Customers: create and view own orders
DROP POLICY IF EXISTS "Customers view own orders" ON orders;
CREATE POLICY "Customers view own orders"
    ON orders FOR SELECT
    USING (customer_id = get_customer_id());

DROP POLICY IF EXISTS "Customers create orders" ON orders;
CREATE POLICY "Customers create orders"
    ON orders FOR INSERT
    WITH CHECK (
        customer_id = get_customer_id()
        AND order_source = 'customer_app'
    );

DROP POLICY IF EXISTS "Customers update own pending orders" ON orders;
CREATE POLICY "Customers update own pending orders"
    ON orders FOR UPDATE
    USING (
        customer_id = get_customer_id()
        AND status IN ('pending', 'draft')
    );

-- Customers view own order items
DROP POLICY IF EXISTS "Customers view own order items" ON order_items;
CREATE POLICY "Customers view own order items"
    ON order_items FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = order_items.order_id
              AND o.customer_id = get_customer_id()
        )
    );

DROP POLICY IF EXISTS "Customers insert own order items" ON order_items;
CREATE POLICY "Customers insert own order items"
    ON order_items FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = order_items.order_id
              AND o.customer_id = get_customer_id()
              AND o.status IN ('pending', 'draft')
        )
    );
