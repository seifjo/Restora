/// Background isolate entry points for customer order notifications.
library;

import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:restora_customer/services/background_notification_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _channelId = 'restora_orders';
const _channelName = 'Order updates';

@pragma('vm:entry-point')
Future<bool> onCustomerIosBackground(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await _runCustomerPollCycle();
  return true;
}

@pragma('vm:entry-point')
void onCustomerBackgroundStart(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  final local = FlutterLocalNotificationsPlugin();
  await _initLocalNotifications(local);

  service.on('stopService').listen((_) {
    service.stopSelf();
  });

  while (true) {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(BackgroundNotificationPrefs.shouldRun) ?? false)) {
      break;
    }

    await _runCustomerPollCycle(local: local);

    await Future<void>.delayed(const Duration(seconds: 30));
  }

  service.stopSelf();
}

Future<void> _initLocalNotifications(FlutterLocalNotificationsPlugin local) async {
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  const ios = DarwinInitializationSettings();
  await local.initialize(const InitializationSettings(android: android, iOS: ios));

  await local
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: 'Order status and delivery alerts',
          importance: Importance.high,
        ),
      );
}

Future<void> _runCustomerPollCycle({FlutterLocalNotificationsPlugin? local}) async {
  final prefs = await SharedPreferences.getInstance();
  final url = prefs.getString(BackgroundNotificationPrefs.supabaseUrl);
  final anonKey = prefs.getString(BackgroundNotificationPrefs.supabaseAnonKey);
  final recipientId = prefs.getString(BackgroundNotificationPrefs.recipientId);
  final recipientType =
      prefs.getString(BackgroundNotificationPrefs.recipientType) ?? 'customer';

  if (url == null || anonKey == null || recipientId == null) return;

  try {
    if (!Supabase.instance.isInitialized) {
      await Supabase.initialize(
        url: url,
        publishableKey: anonKey,
        authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false,
        ),
      );
    }

    final rows = await Supabase.instance.client
        .from('notifications')
        .select()
        .eq('recipient_type', recipientType)
        .eq('recipient_id', recipientId)
        .eq('is_read', false)
        .order('created_at', ascending: false)
        .limit(20);

    const seenKey = 'push_seen_notification_ids';
    final seen = prefs.getStringList(seenKey) ?? [];
    final seenSet = seen.toSet();
    final notifier = local ?? FlutterLocalNotificationsPlugin();

    for (final row in rows as List) {
      final map = Map<String, dynamic>.from(row as Map);
      final id = map['id'] as String?;
      if (id == null || seenSet.contains(id)) continue;

      seenSet.add(id);
      final title = map['title'] as String? ?? 'Restora';
      final body = map['body'] as String? ?? '';

      await notifier.show(
        id.hashCode,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    }

    await prefs.setStringList(seenKey, seenSet.take(200).toList());
  } catch (_) {}
}
