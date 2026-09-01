# Phase 10 — Order chat (customer ↔ driver)

## Apply migration

Run in Supabase SQL Editor:

`Restaurant_System/supabase/migrations/031_order_chat_rpc.sql`

---

## What's included

### Backend RPCs

| RPC | Purpose |
|-----|---------|
| `get_order_chat(order_id, participant_type, participant_id)` | Load/create thread + messages |
| `send_order_chat(order_id, participant_type, participant_id, body)` | Send message + push notify other party |

Participant types: `customer` (authenticated) or `driver` (Delivra anon + rider id).

New messages trigger `enqueue_notification` → FCM push (Phase 9 trigger).

### Customer app (Restora)

- **Chat with driver** card on order detail when a rider is assigned
- Realtime updates via Supabase `chat_messages` subscription
- Files: `order_chat_service.dart`, `widgets/order_chat_card.dart`

### Rider app (Delivra)

- **Chat with customer** on order detail screen
- Same RPCs with `participant_type = driver`
- Files: `order_chat_service.dart`, `widgets/order_chat_card.dart`

---

## Test plan

1. Customer places delivery order → rider accepts.
2. Customer opens order detail → **Chat with driver** → send message.
3. Rider gets push notification → opens order → sees message → replies.
4. Customer sees reply in realtime (or within poll refresh).

---

## Next (Phase 11 ideas)

- Master admin dashboard (`Master_System_Dash`)
- Stripe PaymentIntent in Customer checkout
- Restaurant ↔ driver chat thread
