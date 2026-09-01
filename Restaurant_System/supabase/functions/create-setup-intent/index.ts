// Creates a Stripe SetupIntent so a customer can save a card without paying.
//
// Deploy:  supabase functions deploy create-setup-intent
// Secrets: supabase secrets set STRIPE_SECRET_KEY=sk_test_...
//
// Card details are entered in Stripe's own sheet and never reach this app, so
// no card data is transmitted to or stored by our backend.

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

  let customer;
  try {
    customer = await getCustomerForRequest(req);
  } catch (e) {
    return json({ error: (e as Error).message }, 401);
  }

  const db = serviceClient();

  const { data: known } = await db
    .from("customer_payment_methods")
    .select("provider_customer_id")
    .eq("customer_id", customer.customerId)
    .limit(1)
    .maybeSingle();

  let stripeCustomerId = known?.provider_customer_id as string | undefined;

  if (!stripeCustomerId) {
    const created = await stripeRequest(
      "customers",
      stripeForm({
        ...(customer.email ? { email: customer.email } : {}),
        "metadata[customer_id]": customer.customerId,
      }),
    );
    if (!created.ok) {
      return json(
        { error: created.data?.error?.message ?? "Stripe error" },
        400,
      );
    }
    stripeCustomerId = created.data.id;
  }

  const intent = await stripeRequest(
    "setup_intents",
    stripeForm({
      customer: stripeCustomerId,
      usage: "off_session",
      "automatic_payment_methods[enabled]": "true",
      "metadata[customer_id]": customer.customerId,
    }),
  );
  if (!intent.ok) {
    return json({ error: intent.data?.error?.message ?? "Stripe error" }, 400);
  }

  const ephemeral = await stripeRequest(
    "ephemeral_keys",
    stripeForm({ customer: stripeCustomerId }),
    "POST",
    { "Stripe-Version": "2024-06-20" },
  );

  // Saving a card is meaningless without the customer, so a failed ephemeral
  // key is a hard error here rather than something to degrade past.
  if (!ephemeral.ok) {
    return json(
      { error: ephemeral.data?.error?.message ?? "Could not prepare card setup" },
      400,
    );
  }

  return json({
    id: intent.data.id,
    client_secret: intent.data.client_secret,
    customer_id: stripeCustomerId,
    ephemeral_key: ephemeral.data.secret,
  });
}
