# Phase 11 — Stripe payments + Master admin dashboard

## 1. Apply migration

Run in Supabase SQL Editor:

`Restaurant_System/supabase/migrations/032_platform_admin_dashboard.sql`

This adds platform admin RPCs:

| RPC | Purpose |
|-----|---------|
| `get_platform_dashboard_stats()` | KPIs: restaurants, orders, revenue, drivers, customers, pending apps |
| `list_restaurant_applications(p_status, p_limit)` | Pending/approved/rejected restaurant sign-ups |
| `review_restaurant_application(p_application_id, p_action, p_rejection_reason)` | Approve or reject an application |

All RPCs require the signed-in user to exist in `platform_admins` with `status = 'active'` (`is_platform_admin()`).

### Create a platform admin user

1. Create a user in **Supabase Auth** (email + password).
2. Insert their auth UUID into `platform_admins`:

```sql
INSERT INTO platform_admins (id, email, display_name, role, status)
VALUES (
  'YOUR_AUTH_USER_UUID',
  'admin@example.com',
  'Platform Admin',
  'super_admin',
  'active'
);
```

---

## 2. Deploy Stripe edge function

From `Restaurant_System/`:

```bash
supabase functions deploy create-payment-intent
supabase secrets set STRIPE_SECRET_KEY=sk_test_...
```

The function creates a Stripe PaymentIntent and returns `{ id, client_secret }`.

---

## 3. Customer app — Stripe checkout

### Env (`Customer_App/.env`)

```
STRIPE_PUBLISHABLE_KEY=pk_test_...
```

If the key is missing or still a placeholder, checkout falls back to a mock transaction (dev only).

### Flow

1. Customer selects **Pay now with Stripe** at checkout.
2. App calls `create-payment-intent` edge function.
3. Stripe Payment Sheet opens for secure card entry.
4. On success, order is placed with `payment_method = card`.

### Test card

| Field | Value |
|-------|-------|
| Number | `4242 4242 4242 4242` |
| Expiry | Any future date |
| CVC | Any 3 digits |

---

## 4. Master admin dashboard (`Master_System_Dash/`)

Flutter web/desktop/mobile app for platform operators.

### Setup

```bash
cd Master_System_Dash
flutter pub get
flutter run -d chrome   # or windows / android
```

`.env` uses the same Supabase URL and anon key as other apps.

### Features

- Sign in with a platform admin account
- Dashboard KPI cards (restaurants, orders, revenue, drivers, customers, pending apps)
- Approve / reject pending **restaurant applications**

### Files

| Path | Role |
|------|------|
| `lib/main.dart` | Supabase init |
| `lib/screens/login_screen.dart` | Admin login |
| `lib/screens/dashboard_screen.dart` | Stats + application review |
| `lib/services/admin_service.dart` | RPC wrappers |

---

## Test plan

### Stripe

1. Deploy `create-payment-intent` and set `STRIPE_SECRET_KEY`.
2. Set `STRIPE_PUBLISHABLE_KEY` in Customer app `.env`.
3. Add items → Checkout → **Pay now with Stripe** → pay with test card `4242…`.
4. Confirm order appears in owner dashboard with card payment.

### Master dashboard

1. Apply migration 032.
2. Insert your auth user into `platform_admins`.
3. Run `Master_System_Dash` → sign in → verify stats load.
4. Submit a test restaurant application → approve/reject from dashboard.

---

## Optional next steps

- Restaurant ↔ driver chat thread (separate from customer ↔ driver)
- iOS/Android Stripe manifest tweaks if native build fails
- Driver application review in master dashboard
- Link approved restaurant applications to auto-provision `restaurants` row
