// Supabase Edge Function — send FCM push when a notification row is inserted.
// Deploy: supabase functions deploy send-push-notification
// Webhook: Database → notifications → INSERT → this function

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const FCM_URL = "https://fcm.googleapis.com/v1/projects";

interface NotificationRow {
  id: string;
  recipient_type: string;
  recipient_id: string;
  title: string;
  body: string;
  notification_type: string;
}

interface WebhookPayload {
  type: "INSERT";
  table: string;
  record: NotificationRow;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const fcmProjectId = Deno.env.get("FCM_PROJECT_ID");
  const fcmServiceAccount = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");

  if (!serviceRoleKey || !supabaseUrl || !fcmProjectId || !fcmServiceAccount) {
    return new Response(
      JSON.stringify({
        ok: false,
        error: "Missing FCM_PROJECT_ID, FCM_SERVICE_ACCOUNT_JSON, or Supabase env",
      }),
      { status: 500, headers: { "Content-Type": "application/json" } },
    );
  }

  let payload: WebhookPayload;
  try {
    payload = await req.json();
  } catch {
    return new Response("Invalid JSON", { status: 400 });
  }

  if (payload.table !== "notifications" || payload.type !== "INSERT") {
    return new Response(JSON.stringify({ ok: true, skipped: true }), {
      headers: { "Content-Type": "application/json" },
    });
  }

  const record = payload.record;
  const supabase = createClient(supabaseUrl, serviceRoleKey);

  const userType =
    record.recipient_type === "customer"
      ? "customer"
      : record.recipient_type === "driver"
        ? "driver"
        : record.recipient_type;

  const { data: tokens, error } = await supabase
    .from("notification_tokens")
    .select("token, platform")
    .eq("user_type", userType)
    .eq("user_id", record.recipient_id)
    .eq("is_active", true);

  if (error || !tokens?.length) {
    return new Response(
      JSON.stringify({ ok: true, sent: 0, reason: "no_tokens" }),
      { headers: { "Content-Type": "application/json" } },
    );
  }

  const accessToken = await getFcmAccessToken(fcmServiceAccount);
  let sent = 0;

  for (const row of tokens) {
    const token = row.token as string;
    // Skip legacy placeholder UUID tokens — only send to real FCM tokens.
    if (!token || token.length < 80) continue;

    const message = {
      message: {
        token,
        notification: {
          title: record.title,
          body: record.body,
        },
        data: {
          notification_id: record.id,
          notification_type: record.notification_type,
          recipient_type: record.recipient_type,
          title: record.title,
          body: record.body,
        },
        android: {
          priority: "HIGH",
          notification: {
            channel_id:
              record.recipient_type === "driver"
                ? "restora_rider"
                : "restora_orders",
          },
        },
      },
    };

    const res = await fetch(
      `${FCM_URL}/${fcmProjectId}/messages:send`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(message),
      },
    );

    if (res.ok) sent += 1;
  }

  return new Response(JSON.stringify({ ok: true, sent }), {
    headers: { "Content-Type": "application/json" },
  });
});

async function getFcmAccessToken(serviceAccountJson: string): Promise<string> {
  const account = JSON.parse(serviceAccountJson);
  const now = Math.floor(Date.now() / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64UrlEncode(
    JSON.stringify({
      iss: account.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    }),
  );

  const unsigned = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const jwt = `${unsigned}.${base64UrlEncodeBytes(new Uint8Array(signature))}`;

  const tokenRes = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });

  const tokenJson = await tokenRes.json();
  if (!tokenJson.access_token) {
    throw new Error(`FCM auth failed: ${JSON.stringify(tokenJson)}`);
  }
  return tokenJson.access_token as string;
}

function base64UrlEncode(input: string): string {
  return btoa(input)
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

function base64UrlEncodeBytes(bytes: Uint8Array): string {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return base64UrlEncode(binary);
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const b64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s/g, "");
  const raw = atob(b64);
  const buf = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) buf[i] = raw.charCodeAt(i);
  return buf.buffer;
}
