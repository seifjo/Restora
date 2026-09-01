// Records the card a customer just saved, immediately after the payment sheet
// reports success.
//
// Deploy:  supabase functions deploy sync-setup-intent
// Secrets: supabase secrets set STRIPE_SECRET_KEY=sk_test_...
//
// The webhook also records saved cards, but relying on it alone means the card
// is missing from the list until the event is delivered — the customer saves a
// card, sees "added", and finds an empty screen. This closes that window; the
// upsert is keyed on the payment method id, so both paths are idempotent.
//
// Card details still never pass through the app: only Stripe's own brand/last4
// metadata is read back here, using the authenticated caller's own SetupIntent.

import {
  corsHeaders,
  getCustomerForRequest,
  json,
  serviceClient,
  stripeRequest,
} from "../_shared/stripe.ts";

Deno.serve(async (req) => {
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

  let body: { setup_intent_id?: string };
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }

  const setupIntentId = body.setup_intent_id;
  if (!setupIntentId) {
    return json({ error: "setup_intent_id is required" }, 400);
  }

  let customer;
  try {
    customer = await getCustomerForRequest(req);
  } catch (e) {
    return json({ error: (e as Error).message }, 401);
  }

  const intent = await stripeRequest(
    `setup_intents/${setupIntentId}`,
    undefined,
    "GET",
  );
  if (!intent.ok) {
    return json(
      { error: intent.data?.error?.message ?? "Setup intent not found" },
      400,
    );
  }

  // The SetupIntent must be one we created for this caller, so a leaked id
  // cannot be used to attach someone else's card to this account.
  if (intent.data.metadata?.customer_id !== customer.customerId) {
    return json({ error: "Not authorized for this setup intent" }, 403);
  }
  if (intent.data.status !== "succeeded") {
    return json({ error: "Card setup is not complete yet", saved: false }, 409);
  }

  const paymentMethodId = intent.data.payment_method as string | null;
  const stripeCustomerId = intent.data.customer as string | null;
  if (!paymentMethodId || !stripeCustomerId) {
    return json({ error: "Setup intent has no saved card" }, 409);
  }

  const pm = await stripeRequest(
    `payment_methods/${paymentMethodId}`,
    undefined,
    "GET",
  );
  if (!pm.ok) {
    return json(
      { error: pm.data?.error?.message ?? "Could not read card details" },
      400,
    );
  }

  const card = pm.data.card ?? {};
  const db = serviceClient();
  const { error } = await db.rpc("upsert_customer_payment_method", {
    p_customer_id: customer.customerId,
    p_provider_customer_id: stripeCustomerId,
    p_provider_payment_method_id: paymentMethodId,
    p_brand: card.brand ?? null,
    p_last4: card.last4 ?? null,
    p_exp_month: card.exp_month ?? null,
    p_exp_year: card.exp_year ?? null,
    p_funding: card.funding ?? null,
    p_country: card.country ?? null,
  });
  if (error) return json({ error: error.message }, 500);

  return json({ saved: true, brand: card.brand ?? null, last4: card.last4 ?? null });
}
