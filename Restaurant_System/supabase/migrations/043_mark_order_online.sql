-- ============================================================================
-- 043: Flag an order as "to be paid online" before the charge is attempted
-- ============================================================================
-- Without this, an order whose PaymentIntent could never be created (network
-- failure, provider outage) is indistinguishable from a pay-on-delivery card
-- order: both have method 'card' and no provider. The customer would then see
-- no way to pay, and the order would look settled when it is not.
--
-- The app calls this immediately after placing an online order, so the payment
-- row is marked before any charge is attempted. `requires_payment` in
-- get_my_order_payment then reports true and the app shows "Pay now".
-- ============================================================================

CREATE OR REPLACE FUNCTION mark_order_pays_online(p_order_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_customer_id UUID := get_customer_id();
    v_payment_id UUID;
BEGIN
    IF v_customer_id IS NULL THEN
        RAISE EXCEPTION 'Sign in to pay for this order';
    END IF;

    -- Only the owner of the order may mark it, and only while it is unpaid.
    SELECT p.id INTO v_payment_id
    FROM payments p
    JOIN orders o ON o.id = p.order_id
    WHERE p.order_id = p_order_id
      AND o.customer_id = v_customer_id
      AND p.status <> 'paid'
    ORDER BY p.created_at DESC
    LIMIT 1;

    IF v_payment_id IS NULL THEN
        RETURN jsonb_build_object('marked', FALSE);
    END IF;

    -- Set the provider only; provider_payment_id still comes from the edge
    -- function once Stripe issues the intent.
    UPDATE payments
    SET provider = COALESCE(provider, 'stripe')
    WHERE id = v_payment_id;

    RETURN jsonb_build_object('marked', TRUE);
END;
$$;

GRANT EXECUTE ON FUNCTION mark_order_pays_online(UUID) TO authenticated;
