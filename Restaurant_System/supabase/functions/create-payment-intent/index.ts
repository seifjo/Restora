// Creates a Stripe PaymentIntent for one of the caller's own orders.
//
// Deploy:  supabase functions deploy create-payment-intent
// Secrets: supabase secrets set STRIPE_SECRET_KEY=sk_test_...
//
// The amount is read from the order's payment row in the database and is never
// taken from the request body, so a tampered client cannot underpay. The
// caller's JWT is verified and the order must belong to that customer.

import {
  corsHeaders,
  getCustomerForRequest,
  json,
  serviceClient,
  stripeForm,
  stripeRequest,
} from "../_shared/stripe.ts";

Deno.serve(async (req) => {
  // Without this the runtime answers an uncaught throw with a bare
  // "Internal Server Error", which tells the app nothing about what broke.
  try {
    return await handle(req);
  } catch (e) {
    return json({ error: (e as Error)?.message ?? "Unexpected error" }, 500);
  }
});

async function handle(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  let body: { order_id?: string; payment_method_id?: string };
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }

  const orderId = body.order_id;
  if (!orderId) {
    return json({ error: "order_id is required" }, 400);
  }

  let customer;
  try {
    customer = await getCustomerForRequest(req);
  } catch (e) {
    return json({ error: (e as Error).message }, 401);
  }

  const db = serviceClient();

  // Ownership check: the order must belong to the authenticated customer.
  const { data: order, error: orderError } = await db
    .from("orders")
    .select("id, order_number, customer_id, status")
    .eq("id", orderId)
    .maybeSingle();

  if (orderError) return json({ error: orderError.message }, 500);
  if (!order) return json({ error: "Order not found" }, 404);
  if (order.customer_id !== customer.customerId) {
    return json({ error: "Not authorized for this order" }, 403);
  }

  // Reuse an existing intent when this order is already awaiting payment, so
  // a retry does not create a second charge.
  const { data: existing } = await db
    .from("payments")
    .select("id, amount, currency, status, provider_payment_id")
    .eq("order_id", orderId)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  if (!existing) {
    return json({ error: "No payment record for this order" }, 409);
  }
  if (existing.status === "paid") {
    return json({ error: "This order is already paid" }, 409);
  }

  const amount = Number(existing.amount);
  if (!Number.isFinite(amount) || amount <= 0) {
    return json({ error: "Order amount is not payable" }, 409);
  }
  const currency = (existing.currency ?? "usd").toLowerCase();

  // A Stripe Customer lets the payment sheet offer previously saved cards.
  const stripeCustomerId = await ensureStripeCustomer(db, customer);

  let intent;
  if (existing.provider_payment_id) {
    // Reuse when still usable; Stripe returns the current state.
    const found = await stripeRequest(
      `payment_intents/${existing.provider_payment_id}`,
      undefined,
      "GET",
    );
    const reusable = ["requires_payment_method", "requires_confirmation",
      "requires_action", "processing"];
    if (found.ok && reusable.includes(found.data.status)) {
      intent = found.data;
    }
  }

  if (!intent) {
    const created = await stripeRequest(
      "payment_intents",
      stripeForm({
        amount: Math.round(amount * 100),
        currency,
        customer: stripeCustomerId,
        // Keeps the card on file for future orders once this one succeeds.
        setup_future_usage: "off_session",
        "automatic_payment_methods[enabled]": "true",
        "metadata[order_id]": orderId,
        "metadata[order_number]": String(order.order_number ?? ""),
        "metadata[customer_id]": customer.customerId,
        ...(customer.email ? { receipt_email: customer.email } : {}),
      }),
    );
    if (!created.ok) {
      return json(
        { error: created.data?.error?.message ?? "Stripe error" },
        400,
      );
    }
    intent = created.data;
  }

  // Record the provider reference so the webhook can settle this charge.
  const { error: attachError } = await db.rpc("attach_order_payment_intent", {
    p_order_id: orderId,
    p_provider: "stripe",
    p_provider_payment_id: intent.id,
  });
  if (attachError) return json({ error: attachError.message }, 500);

  // Short-lived key the payment sheet needs to read the customer's cards.
  const ephemeral = await stripeRequest(
    "ephemeral_keys",
    stripeForm({ customer: stripeCustomerId }),
    "POST",
    { "Stripe-Version": "2024-06-20" },
  );

  // The sheet needs the customer id and its ephemeral key together; sending one
  // without the other configures saved cards it cannot read. Dropping both
  // still lets the customer pay, just without their stored cards listed.
  return json({
    id: intent.id,
    client_secret: intent.client_secret,
    amount,
    currency,
    customer_id: ephemeral.ok ? stripeCustomerId : null,
    ephemeral_key: ephemeral.ok ? ephemeral.data.secret : null,
  });
}

/// Finds or creates the Stripe Customer for this app customer, remembering the
/// id on any existing saved card row so we do not create duplicates.
async function ensureStripeCustomer(
  // deno-lint-ignore no-explicit-any
  db: any,
  customer: { customerId: string; email?: string | null },
): Promise<string> {
  const { data: known } = await db
    .from("customer_payment_methods")
    .select("provider_customer_id")
    .eq("customer_id", customer.customerId)
    .limit(1)
    .maybeSingle();

  if (known?.provider_customer_id) return known.provider_customer_id;

  const created = await stripeRequest(
    "customers",
    stripeForm({
      ...(customer.email ? { email: customer.email } : {}),
      "metadata[customer_id]": customer.customerId,
    }),
  );
  if (!created.ok) {
    throw new Error(created.data?.error?.message ?? "Could not create customer");
  }
  return created.data.id;
}
