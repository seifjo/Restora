# Phase 12 — Onboarding + restaurant↔driver chat

## Apply migration

Run in Supabase SQL Editor:

`Restaurant_System/supabase/migrations/033_admin_onboarding_driver_chat.sql`

Requires migrations **032** (platform admin RPCs) and **031** (order chat) already applied.

---

## What's included

### Backend (migration 033)

| RPC | Purpose |
|-----|---------|
| `review_restaurant_application` (updated) | On **approve**: creates `restaurants` row, default `branches` row, owner `profiles` row, restaurant wallet |
| `list_driver_applications` | Pending driver sign-ups |
| `review_driver_application` | On **approve**: creates/links `riders` row + driver wallet |
| `get_restaurant_driver_chat` | Load/create `restaurant_driver` thread |
| `send_restaurant_driver_chat` | Send message + push notify other party |
| `get_platform_dashboard_stats` (updated) | Adds `pending_driver_apps` |

### Master admin dashboard

- **Restaurants** tab — approve/reject restaurant applications (now provisions restaurant on approve)
- **Drivers** tab — approve/reject driver applications

### Owner app (kitchen)

- **Chat with driver** button on kitchen order cards when a rider is assigned
- Uses Supabase staff session + `get_restaurant_driver_chat` RPCs

### Rider app (Delivra)

- **Chat with restaurant** card on order detail (alongside customer chat)
- Uses `restaurant_driver` thread type

---

## Test plan

### Restaurant onboarding

1. Insert a test `restaurant_applications` row (status `pending`).
2. Master dashboard → **Restaurants** tab → Approve.
3. Verify new row in `restaurants`, `branches`, `profiles` (if applicant UUID set), `wallets`.

### Driver onboarding

1. Insert a test `driver_applications` row.
2. Master dashboard → **Drivers** tab → Approve.
3. Verify `riders` row + driver wallet created.

### Restaurant ↔ driver chat

1. Place delivery order → assign rider.
2. Kitchen display → open order card → **Chat with driver** → send message.
3. Rider opens order detail → **Chat with restaurant** → reply.
4. Both sides see messages in realtime; push notification fires for other party.

---

## Sample SQL — test restaurant application

```sql
INSERT INTO restaurant_applications (
  restaurant_name, owner_name, email, phone, address, city, status
) VALUES (
  'Test Bistro', 'Jane Owner', 'jane@example.com', '+1234567890',
  '123 Main St', 'Cairo', 'pending'
);
```

## Sample SQL — test driver application

```sql
INSERT INTO driver_applications (
  full_name, email, phone, vehicle_type, status
) VALUES (
  'Ahmed Driver', 'ahmed@example.com', '+1234567891', 'motorcycle', 'pending'
);
```
