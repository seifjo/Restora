// Stripe webhook: the only place a payment is marked as paid.
//
// Deploy:  supabase functions deploy stripe-webhook --no-verify-jwt
// Secrets: supabase secrets set STRIPE_SECRET_KEY=sk_test_...
//          supabase secrets set STRIPE_WEBHOOK_SECRET=whsec_...
//
// Stripe calls this endpoint directly, so it runs without a user JWT
// (--no-verify-jwt) and instead authenticates the request by verifying the
// signature over the raw body. Never mark a payment paid from the client.

import { json, serviceClient, stripeRequest } from "../_shared/stripe.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  const signature = req.headers.get("stripe-signature");
  const secret = Deno.env.get("STRIPE_WEBHOOK_SECRET");
  if (!secret) return json({ error: "Webhook secret not configured" }, 500);
  if (!signature) return json({ error: "Missing signature" }, 400);

  // The signature covers the exact bytes Stripe sent, so read the raw body.
  const raw = await req.text();

  if (!(await isValidSignature(raw, signature, secret))) {
    return json({ error: "Invalid signature" }, 400);
  }

  let event: { type?: string; data?: { object?: Record<string, unknown> } };
  try {
    event = JSON.parse(raw);
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }

  const db = serviceClient();
  const object = event.data?.object ?? {};

  switch (event.type) {
    case "payment_intent.succeeded": {
      await db.rpc("settle_order_payment", {
        p_provider_payment_id: object.id as string,
        p_status: "paid",
      });
      // A successful order payment also leaves a reusable card on the
      // customer, so record it for next time.
      await syncPaymentMethod(db, object.customer as string | null,
        object.payment_method as string | null);
      break;
    }

    case "payment_intent.payment_failed": {
      const error = object.last_payment_error as
        | { message?: string }
        | undefined;
      await db.rpc("settle_order_payment", {
        p_provider_payment_id: object.id as string,
        p_status: "failed",
        p_failure_reason: error?.message ?? "Payment failed",
      });
      break;
    }

    case "charge.refunded": {
      const intentId = object.payment_intent as string | null;
      if (intentId) {
        await db.rpc("settle_order_payment", {
          p_provider_payment_id: intentId,
          p_status: "refunded",
        });
      }
      break;
    }

    case "setup_intent.succeeded": {
      const customerId = (object.customer ?? null) as string | null;
      const paymentMethodId = (object.payment_method ?? null) as string | null;
    
      await syncPaymentMethod(db, customerId, paymentMethodId);
      break;
    }
    case "payment_method.attached": {
      const customerId = (object.customer ?? null) as string | null;
      const paymentMethodId = (object.payment_method ?? object.id ?? null) as
        | string
        | null;
      await syncPaymentMethod(db, customerId, paymentMethodId);
      break;
    }

    default:
      // Unhandled event types are acknowledged so Stripe stops retrying.
      break;
  }

  return json({ received: true });
});

/// Mirrors a Stripe payment method into `customer_payment_methods` so the app
/// can list saved cards without calling Stripe on every screen load.
async function syncPaymentMethod(
  // deno-lint-ignore no-explicit-any
  db: any,
  stripeCustomerId: string | null,
  paymentMethodId: string | null,
) {
  if (!stripeCustomerId || !paymentMethodId) return;

  const pm = await stripeRequest(
    `payment_methods/${paymentMethodId}`,
    undefined,
    "GET",
  );
  if (!pm.ok || pm.data.type !== "card") return;

  const customerId = pm.data.metadata?.customer_id ??
    (await resolveCustomerId(db, stripeCustomerId));
  if (!customerId) return;

  const card = pm.data.card ?? {};
  await db.rpc("upsert_customer_payment_method", {
    p_customer_id: customerId,
    p_provider_customer_id: stripeCustomerId,
    p_provider_payment_method_id: paymentMethodId,
    p_brand: card.brand ?? null,
    p_last4: card.last4 ?? null,
    p_exp_month: card.exp_month ?? null,
    p_exp_year: card.exp_year ?? null,
    p_funding: card.funding ?? null,
    p_country: card.country ?? null,
  });
}

/// Maps a Stripe customer back to our customer, first via an existing saved
/// card, then via the metadata we set when the Stripe customer was created.
async function resolveCustomerId(
  // deno-lint-ignore no-explicit-any
  db: any,
  stripeCustomerId: string,
): Promise<string | null> {
  const { data } = await db
    .from("customer_payment_methods")
    .select("customer_id")
    .eq("provider_customer_id", stripeCustomerId)
    .limit(1)
    .maybeSingle();
  if (data?.customer_id) return data.customer_id;

  const customer = await stripeRequest(
    `customers/${stripeCustomerId}`,
    undefined,
    "GET",
  );
  return customer.ok ? customer.data.metadata?.customer_id ?? null : null;
}

/// Verifies Stripe's `t=...,v1=...` signature header using HMAC-SHA256, with a
/// timestamp tolerance to limit replay, and a constant-time comparison.
async function isValidSignature(
  payload: string,
  header: string,
  secret: string,
): Promise<boolean> {
  const parts = header.split(",").map((p) => p.trim().split("="));
  const timestamp = parts.find((p) => p[0] === "t")?.[1];
  const signatures = parts.filter((p) => p[0] === "v1").map((p) => p[1]);
  if (!timestamp || signatures.length === 0) return false;

  const age = Math.abs(Date.now() / 1000 - Number(timestamp));
  if (!Number.isFinite(age) || age > 300) return false;

  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const mac = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(`${timestamp}.${payload}`),
  );
  const expected = Array.from(new Uint8Array(mac))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");

  return signatures.some((sig) => timingSafeEqual(sig, expected));
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}
