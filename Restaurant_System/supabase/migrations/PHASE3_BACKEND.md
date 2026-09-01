# Phase 3 — Backend Services

Apply migration **`022_checkout_backend.sql`** via Supabase SQL Editor (or `npx supabase db push`).

## What's included

### Supabase RPCs (`022_checkout_backend.sql`)

| Function | Purpose |
|----------|---------|
| `create_customer_order(...)` | Validated customer checkout with coupon, idempotency, notifications |
| `restaurant_accept_order(order_id)` | Staff accepts pending → `confirmed` |
| `restaurant_reject_order(order_id, reason)` | Staff rejects → `rejected` |
| `staff_update_order_status(order_id, status)` | Status change + customer notification + financials |
| `upsert_rider_location(...)` | Live GPS for Delivra (anon + auth) |
| `enqueue_notification(...)` | In-app notification helper |
| `notify_restaurant_staff(...)` | Alert all staff at restaurant |

Also relaxes `payments.shift_id` / `payments.cashier_id` NOT NULL for customer orders.

### Restora (Flutter) integration

| File | Change |
|------|--------|
| `lib/core/platform/order_platform_service.dart` | Accept/reject via RPC |
| `lib/core/platform/notification_service.dart` | Staff notification feed |
| `lib/core/sync/cloud_sync_service.dart` | Pull `pending` orders, sync platform order fields |
| `lib/core/database/` schema v5 | `customerId`, `orderSource`, `deliveryFee`, coupons, etc. |
| `order_history_screen.dart` | Accept/Reject buttons on pending orders |

### Customer signup (for Phase 4)

```dart
await supabase.auth.signUp(
  email: email,
  password: password,
  data: {'user_type': 'customer', 'display_name': name, 'phone': phone},
);
```

### Customer checkout (for Phase 4)

```dart
final result = await supabase.rpc('create_customer_order', params: {
  'p_restaurant_id': restaurantId,
  'p_order_type': 'delivery',
  'p_items': [
    {
      'product_id': productId,
      'quantity': 2,
      'modifier_total': 1.50,
      'modifiers': [...],
    },
  ],
  'p_address_id': addressId,
  'p_payment_method': 'cash',
  'p_coupon_code': 'SAVE10',
  'p_idempotency_key': uuid.v4(),
});
```

## Workflow

```
Customer app → create_customer_order → status: pending
       ↓
Restora sync pulls pending orders (auto-sync every 6s)
       ↓
Owner/Manager → Accept → confirmed → Kitchen
            or Reject → rejected → customer notified
```

## Next: Phase 4 — Customer App

Scaffold `Customer_App/` using these RPCs and public RLS catalog policies from Phase 2.
