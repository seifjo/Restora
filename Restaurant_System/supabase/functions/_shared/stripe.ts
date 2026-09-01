// Shared helpers for the Stripe edge functions.
//
// Kept dependency-free on purpose: the Stripe REST API is called directly with
// fetch so these functions have no npm/deno module to keep in sync.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

/// Supabase client with the service role, for reads and writes that must
/// bypass RLS (amount lookups, settling payments).
export function serviceClient() {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );
}

export interface RequestCustomer {
  authUserId: string;
  customerId: string;
  email?: string | null;
}

/// Verifies the caller's JWT and resolves the customers row it belongs to.
/// Throws when the token is missing, invalid, or has no customer profile.
export async function getCustomerForRequest(
  req: Request,
): Promise<RequestCustomer> {
  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) throw new Error("Missing authorization header");

  const db = serviceClient();
  const { data: userData, error: userError } = await db.auth.getUser(token);
  if (userError || !userData?.user) throw new Error("Invalid session");

  const authUserId = userData.user.id;
  // `customers.id` IS the auth user id (it references auth.users directly),
  // so there is no separate auth_user_id column to match on.
  const { data: row, error } = await db
    .from("customers")
    .select("id, email")
    .eq("id", authUserId)
    .maybeSingle();

  if (error) throw new Error(error.message);
  if (!row) throw new Error("No customer profile for this account");

  return {
    authUserId,
    customerId: row.id,
    email: row.email ?? userData.user.email,
  };
}

/// Builds an `application/x-www-form-urlencoded` body, skipping empty values.
export function stripeForm(
  fields: Record<string, string | number | undefined | null>,
): URLSearchParams {
  const params = new URLSearchParams();
  for (const [key, value] of Object.entries(fields)) {
    if (value === undefined || value === null || value === "") continue;
    params.set(key, String(value));
  }
  return params;
}

export interface StripeResponse {
  ok: boolean;
  // deno-lint-ignore no-explicit-any
  data: any;
}

/// Calls the Stripe REST API. Returns the parsed body plus an `ok` flag rather
/// than throwing, so callers can map Stripe errors onto their own responses.
export async function stripeRequest(
  path: string,
  body?: URLSearchParams,
  method: "GET" | "POST" = "POST",
  extraHeaders: Record<string, string> = {},
): Promise<StripeResponse> {
  const key = Deno.env.get("STRIPE_SECRET_KEY");
  if (!key) throw new Error("STRIPE_SECRET_KEY is not configured");

  const res = await fetch(`https://api.stripe.com/v1/${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${key}`,
      "Content-Type": "application/x-www-form-urlencoded",
      ...extraHeaders,
    },
    body: method === "GET" ? undefined : body,
  });

  return { ok: res.ok, data: await res.json() };
}
