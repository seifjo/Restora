-- Fix kitchen order sync RPC (use staff JWT restaurant, no param mismatch)
-- Run in Supabase SQL Editor if KDS WAITING column stays empty.

DROP POLICY IF EXISTS "Users can view orders in their restaurant" ON orders;
CREATE POLICY "Users can view orders in their restaurant"
    ON orders FOR SELECT
    USING (restaurant_id = get_user_restaurant_id());

DROP POLICY IF EXISTS "Users can update orders in their restaurant" ON orders;
CREATE POLICY "Users can update orders in their restaurant"
    ON orders FOR UPDATE
    USING (restaurant_id = get_user_restaurant_id());

DROP POLICY IF EXISTS "Users can view order items in their restaurant" ON order_items;
CREATE POLICY "Users can view order items in their restaurant"
    ON order_items FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM orders o
            WHERE o.id = order_items.order_id
              AND o.restaurant_id = get_user_restaurant_id()
        )
    );

DROP FUNCTION IF EXISTS get_restaurant_kitchen_orders(UUID);

CREATE OR REPLACE FUNCTION get_restaurant_kitchen_orders()
RETURNS SETOF orders
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_rid UUID;
BEGIN
    v_rid := get_user_restaurant_id();
    IF v_rid IS NULL THEN
        RAISE EXCEPTION 'Staff profile has no restaurant_id';
    END IF;

    RETURN QUERY
    SELECT o.*
    FROM orders o
    WHERE o.restaurant_id = v_rid
      AND o.status IN ('pending', 'confirmed', 'preparing', 'ready')
    ORDER BY o.created_at ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION get_restaurant_kitchen_orders() TO authenticated;
