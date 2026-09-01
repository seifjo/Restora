-- ============================================================================
-- 041: Customer favourites, voucher visibility, menu discovery, advanced search
-- ============================================================================
-- Adds:
--   1. customer_favourites  -- the "Liked" list behind the heart icon
--   2. Voucher RPCs         -- coupons a customer can actually use, for the
--                              customer app and for support agents
--   3. Storefront RPC       -- menu with real "most ordered" items first
--   4. Discovery tags       -- cuisine / meal tags derived from live menus
--   5. Advanced support search (filters, date range, more entity types)
-- Reuses existing tables: customers, restaurants, products, categories,
-- orders, order_items, coupons, coupon_redemptions.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 1. CUSTOMER FAVOURITES
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS customer_favourites (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    customer_id UUID NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
    restaurant_id UUID REFERENCES restaurants(id) ON DELETE CASCADE,
    product_id UUID REFERENCES products(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- Exactly one target per row: a restaurant OR a product.
    CONSTRAINT customer_favourites_target_check CHECK (
        (restaurant_id IS NOT NULL AND product_id IS NULL)
        OR (restaurant_id IS NULL AND product_id IS NOT NULL)
    )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_customer_favourites_restaurant
    ON customer_favourites(customer_id, restaurant_id)
    WHERE restaurant_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_customer_favourites_product
    ON customer_favourites(customer_id, product_id)
    WHERE product_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_customer_favourites_customer
    ON customer_favourites(customer_id, created_at DESC);

ALTER TABLE customer_favourites ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS customer_favourites_own ON customer_favourites;
CREATE POLICY customer_favourites_own ON customer_favourites
    FOR ALL
    USING (customer_id = get_customer_id())
    WITH CHECK (customer_id = get_customer_id());

DROP POLICY IF EXISTS customer_favourites_support_read ON customer_favourites;
CREATE POLICY customer_favourites_support_read ON customer_favourites
    FOR SELECT
    USING (is_support_agent() OR is_platform_admin());

GRANT SELECT, INSERT, DELETE ON customer_favourites TO authenticated;

-- Toggle a favourite and report the resulting state, so the UI never has to
-- guess whether an insert or a delete was the right call.
CREATE OR REPLACE FUNCTION toggle_customer_favourite(
    p_restaurant_id UUID DEFAULT NULL,
    p_product_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_customer_id UUID := get_customer_id();
    v_existing UUID;
BEGIN
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Sign in to save favourites';
    END IF;

    IF (p_restaurant_id IS NULL) = (p_product_id IS NULL) THEN
        RAISE EXCEPTION 'Pass exactly one of restaurant or product';
    END IF;

    SELECT id INTO v_existing
    FROM customer_favourites
    WHERE customer_id = v_customer_id
      AND ((p_restaurant_id IS NOT NULL AND restaurant_id = p_restaurant_id)
        OR (p_product_id IS NOT NULL AND product_id = p_product_id))
    LIMIT 1;

    IF v_existing IS NOT NULL THEN
        DELETE FROM customer_favourites WHERE id = v_existing;
        RETURN jsonb_build_object('is_favourite', FALSE);
    END IF;

    INSERT INTO customer_favourites (customer_id, restaurant_id, product_id)
    VALUES (v_customer_id, p_restaurant_id, p_product_id);

    RETURN jsonb_build_object('is_favourite', TRUE);
END;
$$;

-- The full liked list, enriched enough to render cards without extra queries.
CREATE OR REPLACE FUNCTION list_customer_favourites(
    p_customer_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_customer_id UUID := COALESCE(p_customer_id, get_customer_id());
    v_restaurants JSONB;
    v_products JSONB;
BEGIN
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Sign in to view favourites';
    END IF;

    IF v_customer_id <> COALESCE(get_customer_id(), '00000000-0000-0000-0000-000000000000'::UUID)
       AND NOT (is_support_agent() OR is_platform_admin()) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'liked_at') DESC), '[]'::jsonb)
    INTO v_restaurants
    FROM (
        SELECT jsonb_build_object(
            'restaurant_id', r.id,
            'name', r.name,
            'description', r.description,
            'logo', r.logo,
            'cover_image', r.cover_image,
            'delivery_fee', r.delivery_fee,
            'minimum_order', r.minimum_order,
            'average_rating', r.average_rating,
            'rating_count', r.rating_count,
            'status', r.status,
            'availability_status', r.availability_status,
            'is_featured', r.is_featured,
            'updated_at', r.updated_at,
            'liked_at', f.created_at
        ) AS x
        FROM customer_favourites f
        JOIN restaurants r ON r.id = f.restaurant_id
        WHERE f.customer_id = v_customer_id
          AND f.restaurant_id IS NOT NULL
    ) s;

    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'liked_at') DESC), '[]'::jsonb)
    INTO v_products
    FROM (
        SELECT jsonb_build_object(
            'product_id', p.id,
            'name', p.name,
            'description', p.description,
            'price', p.price,
            'image_url', p.image_url,
            'is_available', p.is_available,
            'restaurant_id', p.restaurant_id,
            'restaurant_name', r.name,
            'liked_at', f.created_at
        ) AS x
        FROM customer_favourites f
        JOIN products p ON p.id = f.product_id
        JOIN restaurants r ON r.id = p.restaurant_id
        WHERE f.customer_id = v_customer_id
          AND f.product_id IS NOT NULL
          AND p.is_active
    ) s;

    RETURN jsonb_build_object(
        'restaurants', v_restaurants,
        'products', v_products
    );
END;
$$;

GRANT EXECUTE ON FUNCTION toggle_customer_favourite(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION list_customer_favourites(UUID) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. VOUCHERS
-- ---------------------------------------------------------------------------
-- Coupons the customer can still redeem right now, with the limits the
-- customer and the agent both need to see:
--   expires_at         -> expiry date
--   min_order_amount   -> minimum order value that must be paid to qualify
--   max_discount_amount-> cap on the discount granted
-- Usage headroom is computed from coupon_redemptions so the number shown is
-- the real remaining allowance, not a static column.
CREATE OR REPLACE FUNCTION get_customer_vouchers(
    p_customer_id UUID DEFAULT NULL,
    p_include_expired BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_customer_id UUID := COALESCE(p_customer_id, get_customer_id());
    v_is_agent BOOLEAN := is_support_agent() OR is_platform_admin();
    v_rows JSONB;
BEGIN
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Sign in to view vouchers';
    END IF;

    IF v_customer_id <> COALESCE(get_customer_id(), '00000000-0000-0000-0000-000000000000'::UUID)
       AND NOT v_is_agent THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT COALESCE(jsonb_agg(x ORDER BY (x->>'is_usable') DESC, (x->>'expires_at') NULLS LAST), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT jsonb_build_object(
            'id', c.id,
            'code', c.code,
            'description', c.description,
            'discount_type', c.discount_type,
            'discount_value', c.discount_value,
            'min_order_amount', c.min_order_amount,
            'max_discount_amount', c.max_discount_amount,
            'starts_at', c.starts_at,
            'expires_at', c.expires_at,
            'restaurant_id', c.restaurant_id,
            'restaurant_name', r.name,
            'product_id', c.product_id,
            'product_name', p.name,
            'usage_limit', c.usage_limit,
            'usage_count', c.usage_count,
            'usage_per_user', c.usage_per_user,
            'used_by_customer', used.uses,
            -- NULL means unlimited for this customer.
            'uses_left_for_customer', CASE
                WHEN c.usage_per_user IS NULL THEN NULL
                ELSE GREATEST(c.usage_per_user - used.uses, 0)
            END,
            'is_expired', c.expires_at IS NOT NULL AND c.expires_at < NOW(),
            'is_scheduled', c.starts_at IS NOT NULL AND c.starts_at > NOW(),
            'is_usable', c.is_active
                AND (c.expires_at IS NULL OR c.expires_at >= NOW())
                AND (c.starts_at IS NULL OR c.starts_at <= NOW())
                AND (c.usage_limit IS NULL OR c.usage_count < c.usage_limit)
                AND (c.usage_per_user IS NULL OR used.uses < c.usage_per_user)
        ) AS x
        FROM coupons c
        LEFT JOIN restaurants r ON r.id = c.restaurant_id
        LEFT JOIN products p ON p.id = c.product_id
        CROSS JOIN LATERAL (
            SELECT COUNT(*)::INT AS uses
            FROM coupon_redemptions cr
            WHERE cr.coupon_id = c.id
              AND cr.customer_id = v_customer_id
        ) used
        WHERE c.is_active
          -- Restaurant-scoped coupons only matter if that restaurant is live.
          AND (c.restaurant_id IS NULL OR r.status = 'active')
          AND (
              p_include_expired
              OR (
                  (c.expires_at IS NULL OR c.expires_at >= NOW())
                  AND (c.usage_limit IS NULL OR c.usage_count < c.usage_limit)
                  AND (c.usage_per_user IS NULL OR used.uses < c.usage_per_user)
              )
          )
    ) s;

    RETURN jsonb_build_object(
        'customer_id', v_customer_id,
        'vouchers', v_rows
    );
END;
$$;

GRANT EXECUTE ON FUNCTION get_customer_vouchers(UUID, BOOLEAN) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3. STOREFRONT: menu with the genuinely most-ordered items first
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_restaurant_storefront(
    p_restaurant_id UUID,
    p_popular_limit INT DEFAULT 6
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_limit INT := LEAST(GREATEST(COALESCE(p_popular_limit, 6), 1), 20);
    v_restaurant JSONB;
    v_categories JSONB;
    v_products JSONB;
    v_popular JSONB;
BEGIN
    SELECT jsonb_build_object(
        'id', r.id,
        'name', r.name,
        'description', r.description,
        'logo', r.logo,
        'delivery_fee', r.delivery_fee,
        'minimum_order', r.minimum_order,
        'average_rating', r.average_rating,
        'rating_count', r.rating_count,
        'availability_status', r.availability_status,
        'updated_at', r.updated_at
    )
    INTO v_restaurant
    FROM restaurants r
    WHERE r.id = p_restaurant_id AND r.status = 'active';

    IF v_restaurant IS NULL THEN
        RAISE EXCEPTION 'Restaurant not available';
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', c.id,
        'name', c.name,
        'description', c.description,
        'image_url', c.image_url,
        'sort_order', c.sort_order
    ) ORDER BY c.sort_order, c.name), '[]'::jsonb)
    INTO v_categories
    FROM categories c
    WHERE c.restaurant_id = p_restaurant_id AND c.is_active;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', p.id,
        'restaurant_id', p.restaurant_id,
        'category_id', p.category_id,
        'name', p.name,
        'description', p.description,
        'price', p.price,
        'image_url', p.image_url,
        'sort_order', p.sort_order,
        'is_available', p.is_available
    ) ORDER BY p.sort_order, p.name), '[]'::jsonb)
    INTO v_products
    FROM products p
    WHERE p.restaurant_id = p_restaurant_id
      AND p.is_active
      AND p.is_available;

    -- "Main items" = what customers actually order most over the last 90 days,
    -- falling back to the merchant's own sort order when there is no history.
    SELECT COALESCE(jsonb_agg(x), '[]'::jsonb)
    INTO v_popular
    FROM (
        SELECT jsonb_build_object(
            'id', p.id,
            'restaurant_id', p.restaurant_id,
            'category_id', p.category_id,
            'name', p.name,
            'description', p.description,
            'price', p.price,
            'image_url', p.image_url,
            'is_available', p.is_available,
            'order_count', COALESCE(stats.orders_count, 0),
            'units_sold', COALESCE(stats.units, 0)
        ) AS x
        FROM products p
        LEFT JOIN LATERAL (
            SELECT COUNT(DISTINCT oi.order_id)::INT AS orders_count,
                   COALESCE(SUM(oi.quantity), 0)::INT AS units
            FROM order_items oi
            JOIN orders o ON o.id = oi.order_id
            WHERE oi.product_id = p.id
              AND oi.status = 'active'
              AND o.status NOT IN ('draft', 'cancelled')
              AND o.created_at >= NOW() - INTERVAL '90 days'
        ) stats ON TRUE
        WHERE p.restaurant_id = p_restaurant_id
          AND p.is_active
          AND p.is_available
        ORDER BY COALESCE(stats.units, 0) DESC,
                 COALESCE(stats.orders_count, 0) DESC,
                 p.sort_order,
                 p.name
        LIMIT v_limit
    ) s;

    RETURN jsonb_build_object(
        'restaurant', v_restaurant,
        'categories', v_categories,
        'products', v_products,
        'popular', v_popular
    );
END;
$$;

GRANT EXECUTE ON FUNCTION get_restaurant_storefront(UUID, INT) TO authenticated, anon;

-- ---------------------------------------------------------------------------
-- 4. DISCOVERY TAGS derived from each restaurant's real menu
-- ---------------------------------------------------------------------------
-- Matches category and product names/descriptions (English + Arabic) so the
-- home screen category rail filters on actual menu content rather than on
-- guesses about the restaurant's name.
CREATE OR REPLACE FUNCTION get_restaurant_discovery_tags()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_rows JSONB;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'restaurant_id', t.id,
        'tags', t.tags
    )), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT r.id,
               ARRAY_REMOVE(ARRAY[
                   CASE WHEN m.blob ~* '(pizza|بيتزا)' THEN 'pizza' END,
                   CASE WHEN m.blob ~* '(burger|برجر|برغر)' THEN 'burgers' END,
                   CASE WHEN m.blob ~* '(dessert|cake|sweet|ice cream|waffle|crepe|cr[eê]pe|donut|brownie|cheesecake|حلو|كيك|آيس|وافل|كريب|دونات)' THEN 'desserts' END,
                   CASE WHEN m.blob ~* '(grill|bbq|barbecue|kebab|kofta|shawarma|shish|steak|مشاو|كباب|كفتة|شاورما|ستيك)' THEN 'grills' END,
                   CASE WHEN m.blob ~* '(coffee|espresso|latte|cappuccino|juice|tea|smoothie|shake|soda|قهوة|عصير|شاي|مشروب|ميلك شيك)' THEN 'drinks' END,
                   CASE WHEN m.blob ~* '(breakfast|omelet|omelette|egg|pancake|croissant|foul|ful|falafel|فطار|إفطار|فطير|فول|طعمية|بيض|بان كيك)' THEN 'breakfast' END,
                   CASE WHEN m.blob ~* '(lunch|combo|meal|platter|rice|pasta|sandwich|wrap|غداء|وجب|رز|أرز|مكرونة|ساندو)' THEN 'lunch' END,
                   CASE WHEN m.blob ~* '(dinner|family|feast|mixed grill|seafood|عشاء|عشا|عائل|مشكل|أسماك|سي فود)' THEN 'dinner' END
               ]::TEXT[], NULL) AS tags
        FROM restaurants r
        CROSS JOIN LATERAL (
            SELECT
                COALESCE(string_agg(DISTINCT c.name, ' '), '') || ' ' ||
                COALESCE((
                    SELECT string_agg(DISTINCT p.name || ' ' || COALESCE(p.description, ''), ' ')
                    FROM products p
                    WHERE p.restaurant_id = r.id
                      AND p.is_active
                      AND p.is_available
                ), '') AS blob
            FROM categories c
            WHERE c.restaurant_id = r.id AND c.is_active
        ) m
        WHERE r.status = 'active'
    ) t
    WHERE COALESCE(array_length(t.tags, 1), 0) > 0;

    RETURN jsonb_build_object('restaurants', v_rows);
END;
$$;

GRANT EXECUTE ON FUNCTION get_restaurant_discovery_tags() TO authenticated, anon;

-- ---------------------------------------------------------------------------
-- 5. ADVANCED SUPPORT SEARCH
-- ---------------------------------------------------------------------------
-- Replaces the 2-argument version with a filterable search that also matches
-- orders by customer name/phone, and covers products, coupons and rider
-- order reports. Dropped first so the old signature cannot stay behind and
-- make 2-argument calls ambiguous.
DROP FUNCTION IF EXISTS support_global_search(TEXT, INT);

CREATE OR REPLACE FUNCTION support_global_search(
    p_query TEXT,
    p_limit INT DEFAULT 10,
    p_types TEXT[] DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_from TIMESTAMPTZ DEFAULT NULL,
    p_to TIMESTAMPTZ DEFAULT NULL,
    p_restaurant_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
DECLARE
    v_q TEXT;
    v_like TEXT;
    v_digits TEXT;
    v_num BIGINT;
    v_uuid UUID;
    v_limit INT := LEAST(GREATEST(COALESCE(p_limit, 10), 1), 50);
    v_all BOOLEAN := p_types IS NULL OR array_length(p_types, 1) IS NULL;
    v_customers JSONB := '[]'::jsonb;
    v_riders JSONB := '[]'::jsonb;
    v_restaurants JSONB := '[]'::jsonb;
    v_orders JSONB := '[]'::jsonb;
    v_conversations JSONB := '[]'::jsonb;
    v_tickets JSONB := '[]'::jsonb;
    v_products JSONB := '[]'::jsonb;
    v_vouchers JSONB := '[]'::jsonb;
    v_reports JSONB := '[]'::jsonb;
BEGIN
    IF NOT (is_support_agent() OR is_platform_admin()) THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    v_q := trim(COALESCE(p_query, ''));
    IF char_length(v_q) < 2 THEN
        RAISE EXCEPTION 'Enter at least 2 characters to search';
    END IF;
    v_like := '%' || v_q || '%';

    -- Phone fragments are matched on digits only, so "+20 100" finds "20100…".
    v_digits := NULLIF(regexp_replace(v_q, '[^0-9]', '', 'g'), '');

    BEGIN
        v_num := v_q::BIGINT;
    EXCEPTION WHEN OTHERS THEN
        v_num := NULL;
    END;

    BEGIN
        v_uuid := v_q::UUID;
    EXCEPTION WHEN OTHERS THEN
        v_uuid := NULL;
    END;

    IF v_all OR 'customers' = ANY(p_types) THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_customers FROM (
            SELECT jsonb_build_object(
                'id', c.id,
                'name', c.display_name,
                'email', c.email,
                'phone', c.phone,
                'status', c.status,
                'created_at', c.created_at,
                'order_count', (SELECT COUNT(*) FROM orders o WHERE o.customer_id = c.id),
                -- Vouchers this specific customer can still redeem.
                'voucher_count', (
                    SELECT COUNT(*) FROM coupons cp
                    WHERE cp.is_active
                      AND (cp.expires_at IS NULL OR cp.expires_at >= NOW())
                      AND (cp.starts_at IS NULL OR cp.starts_at <= NOW())
                      AND (cp.usage_limit IS NULL OR cp.usage_count < cp.usage_limit)
                      AND (
                          cp.usage_per_user IS NULL
                          OR cp.usage_per_user > (
                              SELECT COUNT(*) FROM coupon_redemptions cr
                              WHERE cr.coupon_id = cp.id AND cr.customer_id = c.id
                          )
                      )
                )
            ) AS x
            FROM customers c
            WHERE (
                c.display_name ILIKE v_like
                OR c.email ILIKE v_like
                OR (v_digits IS NOT NULL
                    AND regexp_replace(COALESCE(c.phone, ''), '[^0-9]', '', 'g') ILIKE '%' || v_digits || '%')
                OR (v_uuid IS NOT NULL AND c.id = v_uuid)
            )
              AND (p_status IS NULL OR c.status = p_status)
              AND (p_from IS NULL OR c.created_at >= p_from)
              AND (p_to IS NULL OR c.created_at <= p_to)
            ORDER BY c.created_at DESC
            LIMIT v_limit
        ) s;
    END IF;

    IF v_all OR 'riders' = ANY(p_types) THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_riders FROM (
            SELECT jsonb_build_object(
                'id', r.id,
                'name', r.name,
                'phone', r.phone,
                'status', r.status,
                'is_online', r.is_online,
                'restaurant_id', r.restaurant_id,
                'delivery_count', (
                    SELECT COUNT(*) FROM orders o
                    WHERE o.rider_id = r.id AND o.status = 'delivered'
                ),
                'open_reports', (
                    SELECT COUNT(*) FROM order_reports orp
                    WHERE orp.rider_id = r.id AND orp.status = 'open'
                )
            ) AS x
            FROM riders r
            WHERE (
                r.name ILIKE v_like
                OR (v_digits IS NOT NULL
                    AND regexp_replace(COALESCE(r.phone, ''), '[^0-9]', '', 'g') ILIKE '%' || v_digits || '%')
                OR (v_uuid IS NOT NULL AND r.id = v_uuid)
            )
              AND (p_status IS NULL OR r.status = p_status)
              AND (p_restaurant_id IS NULL OR r.restaurant_id = p_restaurant_id)
            ORDER BY r.created_at DESC
            LIMIT v_limit
        ) s;
    END IF;

    IF v_all OR 'restaurants' = ANY(p_types) THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_restaurants FROM (
            SELECT jsonb_build_object(
                'id', t.id,
                'name', t.name,
                'phone', t.phone,
                'email', t.email,
                'status', t.status,
                'availability_status', t.availability_status,
                'order_count', (SELECT COUNT(*) FROM orders o WHERE o.restaurant_id = t.id)
            ) AS x
            FROM restaurants t
            WHERE (
                t.name ILIKE v_like
                OR t.email ILIKE v_like
                OR (v_digits IS NOT NULL
                    AND regexp_replace(COALESCE(t.phone, ''), '[^0-9]', '', 'g') ILIKE '%' || v_digits || '%')
                OR (v_uuid IS NOT NULL AND t.id = v_uuid)
            )
              AND (p_status IS NULL OR t.status = p_status)
              AND (p_restaurant_id IS NULL OR t.id = p_restaurant_id)
            ORDER BY t.created_at DESC
            LIMIT v_limit
        ) s;
    END IF;

    IF v_all OR 'orders' = ANY(p_types) THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_orders FROM (
            SELECT jsonb_build_object(
                'id', o.id,
                'order_number', o.order_number,
                'status', o.status,
                'total', o.total,
                'order_type', o.order_type,
                'created_at', o.created_at,
                'restaurant_id', o.restaurant_id,
                'restaurant_name', (SELECT name FROM restaurants WHERE id = o.restaurant_id),
                'customer_id', o.customer_id,
                'customer_name', (SELECT display_name FROM customers WHERE id = o.customer_id),
                'rider_id', o.rider_id,
                'rider_name', (SELECT name FROM riders WHERE id = o.rider_id),
                'report_count', (
                    SELECT COUNT(*) FROM order_reports orp WHERE orp.order_id = o.id
                )
            ) AS x
            FROM orders o
            WHERE (
                (v_num IS NOT NULL AND o.order_number = v_num)
                OR (v_uuid IS NOT NULL AND o.id = v_uuid)
                -- Pasting a customer, rider or restaurant ID lists that
                -- party's orders, which is how agents pivot from a profile.
                OR (v_uuid IS NOT NULL AND o.customer_id = v_uuid)
                OR (v_uuid IS NOT NULL AND o.rider_id = v_uuid)
                OR (v_uuid IS NOT NULL AND o.restaurant_id = v_uuid)
                OR o.customer_name ILIKE v_like
                OR (v_digits IS NOT NULL
                    AND regexp_replace(COALESCE(o.customer_phone, ''), '[^0-9]', '', 'g') ILIKE '%' || v_digits || '%')
                OR EXISTS (
                    SELECT 1 FROM customers c
                    WHERE c.id = o.customer_id AND c.display_name ILIKE v_like
                )
            )
              AND (p_status IS NULL OR o.status = p_status)
              AND (p_from IS NULL OR o.created_at >= p_from)
              AND (p_to IS NULL OR o.created_at <= p_to)
              AND (p_restaurant_id IS NULL OR o.restaurant_id = p_restaurant_id)
            ORDER BY o.created_at DESC
            LIMIT v_limit
        ) s;
    END IF;

    IF v_all OR 'conversations' = ANY(p_types) THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_conversations FROM (
            SELECT jsonb_build_object(
                'id', c.id,
                'reference', c.reference,
                'requester_type', c.requester_type,
                'status', c.status,
                'priority', c.priority,
                'subject', c.subject,
                'created_at', c.created_at
            ) AS x
            FROM support_conversations c
            WHERE (
                c.reference ILIKE v_like
                OR c.subject ILIKE v_like
                OR (v_uuid IS NOT NULL AND c.id = v_uuid)
                OR (v_uuid IS NOT NULL AND c.requester_id = v_uuid)
            )
              AND (p_status IS NULL OR c.status = p_status)
              AND (p_from IS NULL OR c.created_at >= p_from)
              AND (p_to IS NULL OR c.created_at <= p_to)
            ORDER BY c.created_at DESC
            LIMIT v_limit
        ) s;
    END IF;

    IF v_all OR 'tickets' = ANY(p_types) THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_tickets FROM (
            SELECT jsonb_build_object(
                'id', t.id,
                'reference', t.reference,
                'subject', t.subject,
                'status', t.status,
                'priority', t.priority,
                'conversation_id', t.conversation_id,
                'created_at', t.created_at
            ) AS x
            FROM support_tickets t
            WHERE (
                t.reference ILIKE v_like
                OR t.subject ILIKE v_like
                OR (v_uuid IS NOT NULL AND t.id = v_uuid)
            )
              AND (p_status IS NULL OR t.status = p_status)
              AND (p_from IS NULL OR t.created_at >= p_from)
              AND (p_to IS NULL OR t.created_at <= p_to)
            ORDER BY t.created_at DESC
            LIMIT v_limit
        ) s;
    END IF;

    IF v_all OR 'products' = ANY(p_types) THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_products FROM (
            SELECT jsonb_build_object(
                'id', p.id,
                'name', p.name,
                'price', p.price,
                'is_available', p.is_available,
                'restaurant_id', p.restaurant_id,
                'restaurant_name', r.name
            ) AS x
            FROM products p
            JOIN restaurants r ON r.id = p.restaurant_id
            WHERE (
                p.name ILIKE v_like
                OR p.sku ILIKE v_like
                OR (v_uuid IS NOT NULL AND p.id = v_uuid)
            )
              AND p.is_active
              AND (p_restaurant_id IS NULL OR p.restaurant_id = p_restaurant_id)
            ORDER BY p.name
            LIMIT v_limit
        ) s;
    END IF;

    IF v_all OR 'vouchers' = ANY(p_types) THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_vouchers FROM (
            SELECT jsonb_build_object(
                'id', cp.id,
                'code', cp.code,
                'description', cp.description,
                'discount_type', cp.discount_type,
                'discount_value', cp.discount_value,
                'min_order_amount', cp.min_order_amount,
                'max_discount_amount', cp.max_discount_amount,
                'expires_at', cp.expires_at,
                'usage_limit', cp.usage_limit,
                'usage_count', cp.usage_count,
                'usage_per_user', cp.usage_per_user,
                'is_active', cp.is_active,
                'restaurant_id', cp.restaurant_id,
                'restaurant_name', r.name,
                'is_expired', cp.expires_at IS NOT NULL AND cp.expires_at < NOW()
            ) AS x
            FROM coupons cp
            LEFT JOIN restaurants r ON r.id = cp.restaurant_id
            WHERE (
                cp.code ILIKE v_like
                OR cp.description ILIKE v_like
                OR (v_uuid IS NOT NULL AND cp.id = v_uuid)
            )
              AND (p_restaurant_id IS NULL OR cp.restaurant_id = p_restaurant_id)
            ORDER BY cp.created_at DESC
            LIMIT v_limit
        ) s;
    END IF;

    IF v_all OR 'reports' = ANY(p_types) THEN
        SELECT COALESCE(jsonb_agg(x), '[]'::jsonb) INTO v_reports FROM (
            SELECT jsonb_build_object(
                'id', orp.id,
                'order_id', orp.order_id,
                'order_number', o.order_number,
                'category', orp.category,
                'severity', orp.severity,
                'status', orp.status,
                'description', orp.description,
                'created_at', orp.created_at,
                'rider_id', orp.rider_id,
                'rider_name', (SELECT name FROM riders WHERE id = orp.rider_id)
            ) AS x
            FROM order_reports orp
            JOIN orders o ON o.id = orp.order_id
            WHERE (
                orp.description ILIKE v_like
                OR orp.category ILIKE v_like
                OR (v_num IS NOT NULL AND o.order_number = v_num)
                OR (v_uuid IS NOT NULL AND orp.order_id = v_uuid)
            )
              AND (p_status IS NULL OR orp.status = p_status)
              AND (p_from IS NULL OR orp.created_at >= p_from)
              AND (p_to IS NULL OR orp.created_at <= p_to)
              AND (p_restaurant_id IS NULL OR o.restaurant_id = p_restaurant_id)
            ORDER BY orp.created_at DESC
            LIMIT v_limit
        ) s;
    END IF;

    RETURN jsonb_build_object(
        'query', v_q,
        'customers', v_customers,
        'riders', v_riders,
        'restaurants', v_restaurants,
        'orders', v_orders,
        'conversations', v_conversations,
        'tickets', v_tickets,
        'products', v_products,
        'vouchers', v_vouchers,
        'reports', v_reports,
        'counts', jsonb_build_object(
            'customers', jsonb_array_length(v_customers),
            'riders', jsonb_array_length(v_riders),
            'restaurants', jsonb_array_length(v_restaurants),
            'orders', jsonb_array_length(v_orders),
            'conversations', jsonb_array_length(v_conversations),
            'tickets', jsonb_array_length(v_tickets),
            'products', jsonb_array_length(v_products),
            'vouchers', jsonb_array_length(v_vouchers),
            'reports', jsonb_array_length(v_reports)
        )
    );
END;
$$;

GRANT EXECUTE ON FUNCTION support_global_search(
    TEXT, INT, TEXT[], TEXT, TIMESTAMPTZ, TIMESTAMPTZ, UUID
) TO authenticated;
