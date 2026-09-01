# Phase 9 — Rider wallet payouts + auto FCM push

## Apply migrations

Run in Supabase SQL Editor (in order):

1. `029_fcm_push_tokens.sql` (if not done)
2. **`030_rider_payouts_fcm_trigger.sql`**

---

## What's included

### Delivra (Rider app) — Wallet tab

| Feature | File |
|---------|------|
| Balance, pending payout, available | `lib/screens/wallet_tab.dart` |
| Transaction history | `get_rider_wallet_transactions` RPC |
| Request payout | `request_rider_payout` RPC |
| Service layer | `lib/services/rider_wallet_service.dart` |

New bottom nav tab: **Wallet** (between Delivered and Profile).

### Restora owner — Rider payouts

| Feature | File |
|---------|------|
| Review pending payout requests | `payout_requests_screen.dart` |
| Approve → Mark as paid (debits rider wallet) | `process_payout_request` RPC |
| Sidebar: **CUSTOMER APP → Rider payouts** | |

### Automatic FCM push (server)

Migration 030 adds a **database trigger** on `notifications` INSERT that calls the `send-push-notification` edge function via `pg_net`.

**One-time setup** (Supabase SQL Editor):

```sql
-- Enable pg_net (included in migration 030)
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

-- Store service role key for the push trigger (Supabase Vault)
SELECT vault.create_secret(
  '<YOUR_SERVICE_ROLE_KEY>',
  'service_role_key',
  'Service role key for FCM push trigger'
);
```

Also deploy the edge function (see `FCM_SETUP.md`):

```bash
supabase secrets set FCM_PROJECT_ID=restora-3d91c
supabase secrets set FCM_SERVICE_ACCOUNT_JSON='{...service account json...}'
supabase functions deploy send-push-notification
```

---

## Payout flow

```
Rider completes deliveries → earnings credited to wallet
       ↓
Rider → Wallet tab → Request payout ($X)
       ↓
Owner → Rider payouts → Approve → Mark as paid
       ↓
Wallet debited, payout status = paid
```

---

## Test plan

### Wallet

1. Rider completes a delivery (Phase 8 commission settlement).
2. Open **Wallet** tab → see balance and earning transaction.
3. Request payout for available amount.
4. Owner sees request under **Rider payouts** → Approve → Mark as paid.
5. Rider wallet balance decreases; transaction shows payout debit.

### FCM auto-push

1. Complete vault secret + edge function deploy.
2. Insert notification or change order status (triggers `enqueue_notification`).
3. Device receives push even when app is backgrounded/killed.

---

## Next (Phase 10) ✅

See `PHASE10_ORDER_CHAT.md` — live customer ↔ driver chat on orders.
