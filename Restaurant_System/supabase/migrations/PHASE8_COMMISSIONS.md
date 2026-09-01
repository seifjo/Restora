# Phase 8 — Rider commissions + FCM push template

## Prerequisites

- Phase 7 applied (background notifications)
- Migration **028** applied in Supabase SQL editor

```bash
# Run in Supabase → SQL Editor:
# Restaurant_System/supabase/migrations/028_rider_commissions_settlement.sql
```

---

## What's included

### 1. Rider commission settlement (backend)

| RPC | Purpose |
|-----|---------|
| `rider_complete_delivery(order_id, rider_id)` | Mark delivered, calculate financials, credit driver wallet |
| `get_rider_earnings_summary(rider_id)` | Total earnings, wallet balance, commission rate |
| `get_rider_delivery_history(rider_id, limit)` | Delivered orders with `driver_earnings` |
| `get_owner_commission_settings(restaurant_id)` | Owner reads current rates |
| `upsert_owner_commission_settings(...)` | Owner sets driver % of delivery fee |

**How driver earnings work**

```
Delivery fee on order: $5.00
Driver commission rate: 80%  (from commission_settings)
Driver earns: $5.00 × 80% = $4.00 → credited to driver wallet
```

Rates come from `commission_settings` — platform default or per-restaurant override.

### 2. Delivra (Rider app)

| Feature | File |
|---------|------|
| Complete delivery via RPC + wallet credit | `lib/services/rider_earnings_service.dart` |
| Earnings snackbar on deliver | `lib/screens/home_tab.dart` |
| Earnings summary + per-order badges | `lib/screens/history_tab.dart` |

### 3. Restora owner — Driver commission

| Feature | File |
|---------|------|
| Set driver % of delivery fee | `lib/features/owner/presentation/screens/commission_settings_screen.dart` |
| Sidebar: **CUSTOMER APP → Driver commission** | `owner_sidebar.dart` |

### 4. FCM Edge Function (optional — killed-app push)

Template at `supabase/functions/send-push-notification/index.ts`

**Setup**

1. Create Firebase project → enable Cloud Messaging
2. Download service account JSON
3. Deploy function:
   ```bash
   cd Restaurant_System
   supabase secrets set FCM_PROJECT_ID=your-project-id
   supabase secrets set FCM_SERVICE_ACCOUNT_JSON='{"type":"service_account",...}'
   supabase functions deploy send-push-notification
   ```
4. Supabase Dashboard → **Database Webhooks** → new webhook:
   - Table: `notifications`
   - Events: `INSERT`
   - URL: your `send-push-notification` function URL

When FCM is configured, replace placeholder device UUIDs in `notification_tokens` with real FCM tokens from `firebase_messaging`.

---

## Test plan

### Commission flow

1. Owner → **Driver commission** → set rate to **80%** → Save
2. Customer places delivery order with **$5 delivery fee**
3. Rider accepts → picks up → **Mark delivered**
4. Rider sees: *"Delivered! You earned $4.00"*
5. **Delivered** tab shows wallet balance + total earned
6. Supabase: `order_financials.driver_earnings = 4.00`, driver `wallets.balance` increased

### Back-fill

Migration 028 recalculates `order_financials` for existing delivered orders that were missing breakdowns.

---

## Next (Phase 9) ✅

See `PHASE9_PAYOUTS_FCM.md` — rider wallet payouts + automatic FCM push trigger.
