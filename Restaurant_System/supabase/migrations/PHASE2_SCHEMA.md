# Phase 2 — Database Foundation

Supabase migrations `012`–`021` extend the existing Restora schema for a full
delivery platform. **No existing tables were dropped.** All changes are additive
or extend constraints/columns safely.

## Apply migrations

```bash
cd Restaurant_System
supabase db push
# or run each file in order via Supabase Dashboard → SQL Editor
```

## Migration index

| File | Purpose |
|------|---------|
| `012_customer_platform.sql` | `customers`, `customer_addresses`, `customer_favorites` |
| `013_restaurant_delivery_profile.sql` | Restaurant delivery fields, product discounts, `product_option_groups`, rider profile fields |
| `014_order_platform_extensions.sql` | Order customer/checkout fields, full status enum, `order_status_events` + auto-log trigger |
| `015_coupons_offers_ads.sql` | `coupons`, `coupon_redemptions`, `offers`, `advertisements` |
| `016_wallets_financials.sql` | `wallets`, `wallet_transactions`, `order_financials`, `commission_settings`, `apply_wallet_transaction()` |
| `017_reviews_rider_tracking.sql` | `reviews`, `rider_locations`, `rider_location_history`, rating aggregates |
| `018_chat_notifications.sql` | `chat_threads`, `chat_messages`, `notification_tokens`, `notifications` |
| `019_platform_admin.sql` | `platform_admins`, `restaurant_applications`, `driver_applications`, helper functions, customer auth hook |
| `020_rls_platform_tables.sql` | RLS for all new tables + public catalog read + customer order policies |
| `021_platform_rpcs.sql` | `validate_coupon()`, `calculate_order_financials()`, `redeem_coupon()` |

## New tables (22)

### Customer app
- **customers** — linked to `auth.users` (`user_type: customer` in signup metadata)
- **customer_addresses** — saved delivery locations with lat/lng
- **customer_favorites** — restaurant or product favorites

### Orders & tracking
- **order_status_events** — immutable status timeline (auto-populated by trigger)
- Extended **orders** columns: `customer_id`, `delivery_fee`, `coupon_*`, scheduling, refund fields, GPS, proof of delivery

### Marketing
- **coupons** / **coupon_redemptions**
- **offers** / **advertisements**
- **product_option_groups** — structured add-on rules (backfilled from existing `group_name`)

### Financial
- **wallets** / **wallet_transactions** — customer, restaurant, driver, platform balances
- **order_financials** — persisted commission/revenue split per order
- **commission_settings** — platform default + per-restaurant overrides

### Delivery & social
- **reviews** — restaurant / order / driver ratings
- **rider_locations** / **rider_location_history** — live GPS tracking
- **chat_threads** / **chat_messages** — order-scoped messaging
- **notification_tokens** / **notifications**

### Platform admin
- **platform_admins** — super_admin / admin roles
- **restaurant_applications** / **driver_applications** — onboarding workflow

## Order status lifecycle

Existing Restora/Delivra values are **preserved**. New values added:

```
draft → pending → confirmed → rejected
              → preparing → ready
              → driver_assigned → driver_arrived_at_restaurant
              → out_for_delivery / picked_up → on_the_way
              → driver_arrived → delivered → completed
              → cancelled / refunded
```

Legacy mapping for apps not yet updated:
- `out_for_delivery` = picked up / en route (Delivra today)
- `completed` = dine-in/takeaway done

## Key RPC functions

| Function | Purpose |
|----------|---------|
| `validate_coupon(code, restaurant_id, customer_id, subtotal)` | Server-side coupon validation |
| `redeem_coupon(coupon_id, order_id, customer_id, amount)` | Atomic redemption + usage count |
| `calculate_order_financials(order_id)` | Persist commission/earnings split |
| `apply_wallet_transaction(...)` | Atomic wallet credit/debit with idempotency |

## Customer signup

Register with Supabase Auth metadata:

```json
{ "user_type": "customer", "display_name": "Jane Doe", "phone": "+1234567890" }
```

Trigger `handle_new_user()` creates `customers` row + `wallets` row automatically.

## Backward compatibility

- **Restora POS**: unchanged — `order_source` defaults to `'pos'`, existing statuses work
- **Delivra rider**: unchanged — `out_for_delivery` / `delivered` still valid
- **Orders NOT NULL relaxed**: `cashier_id`, `shift_id`, `device_id` now nullable for customer-app orders only

## Local Drift (Restora desktop)

Phase 2 is **Supabase-only**. Restora's local SQLite schema is unchanged.
Phase 3 will extend Drift + `cloud_sync_service.dart` to sync new order fields.

## Security notes

- Public read policies added for restaurant/product catalog (customer discovery)
- Rider location upsert remains open for anon rider IDs — **tighten in Phase 3** when drivers use Supabase Auth
- Financial writes go through `SECURITY DEFINER` RPCs — never trust UI-only calculations

## Next: Phase 3 — Backend

1. Edge Functions or RPC wrappers for customer checkout
2. Tighten rider RLS with auth migration
3. Extend Restora sync for new order columns
4. Notification dispatch service (FCM)
