# Firebase Cloud Messaging — setup & verification

Firebase project: **restora-3d91c**

Both apps now register **real FCM tokens** in Supabase `notification_tokens` and show notifications in foreground + background.

---

## App-side (done)

| Layer | Customer (Restora) | Rider (Delivra) |
|-------|-------------------|-----------------|
| Firebase init | `lib/services/fcm_service.dart` | same |
| Background handler | `lib/firebase_messaging_background.dart` | same |
| Local display | `lib/services/fcm_local_notifications.dart` | channel `restora_rider` |
| Token → Supabase | `push_notification_service.dart` | `rider_notification_service.dart` |
| Fallback polling | background service + Supabase realtime | same |

**Android channels**

- Customer: `restora_orders`
- Rider: `restora_rider`

---

## Supabase (required for server push)

### 1. Run migration 029

```sql
-- Restaurant_System/supabase/migrations/029_fcm_push_tokens.sql
```

Deactivates old UUID placeholder tokens when a real FCM token is registered.

### 2. Deploy edge function

```bash
cd Restaurant_System
supabase secrets set FCM_PROJECT_ID=restora-3d91c
supabase secrets set FCM_SERVICE_ACCOUNT_JSON='{"type":"service_account",...}'
supabase functions deploy send-push-notification
```

Get service account JSON: Firebase Console → Project settings → Service accounts → Generate new private key.

### 3. Enable automatic push trigger (migration 030)

After deploying the edge function, store your service role key in Supabase Vault:

```sql
SELECT vault.create_secret(
  '<YOUR_SERVICE_ROLE_KEY>',
  'service_role_key',
  'FCM push trigger auth'
);
```

Migration `030_rider_payouts_fcm_trigger.sql` adds a trigger on `notifications` INSERT that calls the edge function automatically.

**Alternative:** Supabase Dashboard → Database Webhooks (works without Vault).

---

## Verify tokens in Supabase

After signing in on a device:

```sql
SELECT user_type, user_id, left(token, 40) AS token_prefix, char_length(token) AS len, platform, is_active
FROM notification_tokens
WHERE is_active = TRUE
ORDER BY last_used_at DESC;
```

Real FCM tokens are **80+ characters**. Short UUIDs are legacy placeholders (deactivated by migration 029).

---

## Test push

1. Install app on physical Android device (emulator FCM can be flaky).
2. Sign in → allow notifications.
3. Confirm FCM token row exists in `notification_tokens`.
4. Insert test notification:

```sql
INSERT INTO notifications (recipient_type, recipient_id, title, body, notification_type)
VALUES ('customer', '<your-user-uuid>', 'Test push', 'Background notification works!', 'order_status');
```

5. **Background test**: press Home, wait ~5s — alert should appear.
6. **Killed app test**: swipe app away, run SQL again — FCM should still deliver if webhook + edge function are deployed.

---

## Troubleshooting

| Issue | Fix |
|-------|-----|
| No push when app closed | Deploy edge function + database webhook |
| Token is short UUID | Sign out/in after rebuild; check FCM init in logs |
| Duplicate alerts | Shared `seen` IDs prevent poll + FCM duplicates |
| Android build manifest error | Removed duplicate `BackgroundService` entry (plugin provides it) |
| iOS no push | Add `GoogleService-Info.plist` to `ios/Runner/` + enable Push in Xcode |

---

## Notification flow

```
Order status change → enqueue_notification() → notifications INSERT
       ↓
Database webhook → send-push-notification edge function
       ↓
FCM HTTP v1 → device token
       ↓
App background → system tray notification
App foreground → FcmLocalNotifications.show()
App killed → FCM only (needs webhook)
       ↓
Fallback: background polling service still runs when signed in
```
