# Phase 6 — Delivra (Rider + live tracking)

## Prerequisites

- Phase 3 applied (`upsert_rider_location` RPC)
- Phase 5 complete (customer orders flow working)
- Rider app built with location permissions

## What's included

### Delivra (Rider app)

| Feature | File |
|---------|------|
| GPS push while online | `Rider_Application/lib/services/rider_location_service.dart` |
| Active order linked on delivery | `home_tab.dart` → `setActiveOrder` when `out_for_delivery` |
| Earnings summary | `history_tab.dart` — delivery count + order value |
| Notifications for new READY orders | `rider_notification_service.dart` |

### Customer app

| Feature | File |
|---------|------|
| Live driver location card | `widgets/delivery_tracking_card.dart` |
| Poll rider position on order detail | `order_service.dart` → `fetchRiderLocation` |
| Open driver location in Google Maps | `url_launcher` |

## How GPS works

```
Rider goes Online → RiderLocationService starts
       ↓
Every GPS update + 20s heartbeat → upsert_rider_location RPC
       ↓
Customer order (out_for_delivery) → reads rider_locations → shows map link
```

## Run Delivra

```bash
cd Rider_Application
flutter pub get
flutter run
```

Allow **location** when prompted (required while online).

## Test plan

1. Customer places delivery order → Restora accepts → Kitchen marks **Ready**
2. Rider goes **Online** → accepts order → **Mark picked up** (out_for_delivery)
3. Customer opens order detail → sees **Driver on the way** + **Open in Maps**
4. Rider completes delivery → **Delivered** tab shows earnings summary

## Next: Phase 7 ✅

See `PHASE7_NOTIFICATIONS.md` — background notifications + embedded live map.
