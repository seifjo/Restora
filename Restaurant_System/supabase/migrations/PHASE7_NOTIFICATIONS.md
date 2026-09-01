# Phase 7 — Background notifications + live map

## What's included

### Background notifications (Customer + Rider)

When you sign in, both apps start a **background monitoring service** that keeps polling Supabase even when the app is minimized or the screen is off.

| App | Foreground (open) | Background (minimized) |
|-----|-------------------|------------------------|
| **Restora (Customer)** | Realtime + 15s poll | Android foreground service polls every 30s |
| **Delivra (Rider)** | Realtime + 12s poll + ready-order alerts | Android foreground service polls every 20s |

**Files**

| App | Service | Background runner |
|-----|---------|-------------------|
| Customer | `lib/services/background_notification_service.dart` | `background_notification_runner.dart` |
| Rider | `lib/services/background_notification_service.dart` | `background_notification_runner.dart` |

On **Android**, you will see a persistent notification while signed in:

- Restora: *"Monitoring your order updates"*
- Delivra: *"Monitoring delivery jobs"*

This is required by Android so the app can keep checking for new notifications in the background. Order/delivery alerts still appear as separate high-priority notifications.

On **iOS**, background execution is limited by the OS. Brief background fetch runs when iOS allows it. For instant alerts when the app is fully closed, configure FCM (see below).

### Embedded live map (Customer)

Order detail now shows an **OpenStreetMap** preview with the driver marker, plus **Open in Maps** for turn-by-turn navigation.

- `Customer_App/lib/widgets/delivery_tracking_card.dart`
- Uses `flutter_map` + `latlong2` (no Google Maps API key required)

---

## Run & test

```bash
# Customer app
cd Customer_App
flutter pub get
flutter run

# Rider app
cd Rider_Application
flutter pub get
flutter run
```

### Test background notifications (Android)

1. Sign in to Restora (customer) or Delivra (rider).
2. Allow **Notifications** when prompted.
3. Press Home or lock the screen — the monitoring notification should stay visible.
4. From Restora owner/kitchen, change an order status (or insert a row in `notifications`).
5. Within ~30s (customer) or ~20s (rider), a **separate alert** should appear on the device.

### Test embedded map

1. Place a delivery order → rider marks **Out for delivery**.
2. Customer opens order detail → map shows driver position with live updates.

---

## Permissions (Android)

Already added to both manifests:

- `POST_NOTIFICATIONS`
- `FOREGROUND_SERVICE` + `FOREGROUND_SERVICE_DATA_SYNC`
- `WAKE_LOCK`
- `RECEIVE_BOOT_COMPLETED`

Rider app also keeps location permissions from Phase 6.

---

## Optional: FCM for killed-app push

When the user **force-stops** or swipes away the app, Android/iOS may stop background polling. For reliable push when the app is fully closed:

1. Create a Firebase project and add Android/iOS apps.
2. Add `google-services.json` (Android) and `GoogleService-Info.plist` (iOS).
3. Add `firebase_core` + `firebase_messaging` to both apps.
4. Store real FCM tokens in `notification_tokens` instead of the local device UUID.
5. Deploy a Supabase Edge Function on `notifications` INSERT → call FCM HTTP v1 API.

The current Phase 7 implementation works **without Firebase** for typical background use (app minimized, screen off).

---

## Next (optional)

- Phase 9: Master admin dashboard, rider payouts, live Stripe/FCM
- See `PHASE8_COMMISSIONS.md` for rider commission + FCM template
