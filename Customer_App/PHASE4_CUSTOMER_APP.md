# Phase 4 — Customer App (Restora)

Flutter customer app at `Customer_App/` (`restora_customer`).

## Prerequisites

1. Phase 2 schema applied (`APPLY_PHASE2_ONLY.sql`)
2. Phase 3 backend applied (`APPLY_PHASE3_ONLY.sql` or `022_checkout_backend.sql`)
3. **Customer signup fix** (required if sign-up shows a database error):
   run `Restaurant_System/supabase/migrations/FIX_CUSTOMER_SIGNUP.sql`
   in Supabase → SQL Editor
4. **Email confirmation deep link** — see `AUTH_EMAIL_SETUP.md`
   (add redirect URL in Supabase Dashboard, then rebuild the app)

## Run

```bash
cd Customer_App
flutter pub get
flutter run
```

Configure `.env` with your Supabase URL and anon key (same project as Restora/Delivra).

## Features

| Screen | Description |
|--------|-------------|
| Login / Signup | Supabase Auth with `user_type: customer` metadata |
| Home | Browse active restaurants, search |
| Restaurant detail | Categories + products |
| Product detail | Modifiers, quantity, add to cart |
| Cart | Edit quantities, proceed to checkout |
| Checkout | Delivery/pickup, address, coupon, `create_customer_order` RPC |
| Orders | Realtime order list |
| Order detail | Status timeline + items |
| Profile | Account info, addresses, sign out |

## Customer signup

Creates `customers` + `wallets` rows via `handle_new_user()` trigger when metadata includes `user_type: customer`.

## Checkout RPC

```dart
await supabase.rpc('create_customer_order', params: {
  'p_restaurant_id': restaurantId,
  'p_order_type': 'delivery',
  'p_items': cart.toCheckoutItems(),
  'p_address_id': addressId,
  'p_payment_method': 'cash',
  'p_coupon_code': couponCode,
  'p_idempotency_key': uuid.v4(),
});
```

## End-to-end flow

```
Customer app → create_customer_order → pending
       ↓
Restora auto-sync → Accept/Reject in Orders screen
       ↓
Kitchen / Delivra → status updates → customer sees timeline
```

## Next: Phase 5

Extend Restora dashboard (restaurant profile, coupons UI) and Delivra (GPS + live tracking).
