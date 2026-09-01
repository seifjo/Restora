/// Background isolate entry points for rider delivery notifications.
library;

import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:restora_rider/services/background_notification_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _channelId = 'restora_rider';
const _channelName = 'Delivery jobs';

@pragma('vm:entry-point')
Future<bool> onRiderIosBackground(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await _runRiderPollCycle();
  return true;
}

@pragma('vm:entry-point')
void onRiderBackgroundStart(ServiceInstance service) async {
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

    await _runRiderPollCycle(local: local);

    await Future<void>.delayed(const Duration(seconds: 20));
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
          description: 'New delivery assignments and updates',
          importance: Importance.max,
        ),
      );
}

Future<void> _runRiderPollCycle({FlutterLocalNotificationsPlugin? local}) async {
  final prefs = await SharedPreferences.getInstance();
  final url = prefs.getString(BackgroundNotificationPrefs.supabaseUrl);
  final anonKey = prefs.getString(BackgroundNotificationPrefs.supabaseAnonKey);
  final riderId = prefs.getString(BackgroundNotificationPrefs.recipientId);

  if (url == null || anonKey == null || riderId == null) return;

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

    final client = Supabase.instance.client;
    final notifier = local ?? FlutterLocalNotificationsPlugin();
    const seenKey = 'rider_push_seen_ids';
    final seen = prefs.getStringList(seenKey) ?? [];
    final seenSet = seen.toSet();

    final rows = await client.rpc('get_driver_notifications', params: {
      'p_rider_id': riderId,
      'p_limit': 20,
    });

    for (final row in rows as List) {
      final map = Map<String, dynamic>.from(row as Map);
      final id = map['id'] as String?;
      if (id == null || seenSet.contains(id)) continue;

      seenSet.add(id);
      await notifier.show(
        id.hashCode,
        map['title'] as String? ?? 'New delivery',
        map['body'] as String? ?? '',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            importance: Importance.max,
            priority: Priority.max,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    }

    // Ready orders when rider is online.
    final riderRow = await client
        .from('riders')
        .select('restaurant_id, is_online, status')
        .eq('id', riderId)
        .maybeSingle();

    if (riderRow != null &&
        riderRow['is_online'] == true &&
        riderRow['status'] == 'ACTIVE') {
      final restaurantId = riderRow['restaurant_id'] as String?;
      if (restaurantId != null) {
        final orders = await client
            .from('orders')
            .select('id, order_number')
            .eq('restaurant_id', restaurantId)
            .eq('order_type', 'delivery')
            .eq('status', 'ready')
            .isFilter('rider_id', null)
            .order('created_at')
            .limit(10);

        final seenOrders =
            prefs.getStringList(BackgroundNotificationPrefs.seenOrderIds) ??
                [];
        final seenOrderSet = seenOrders.toSet();

        for (final order in orders as List) {
          final map = Map<String, dynamic>.from(order as Map);
          final orderId = map['id'] as String?;
          if (orderId == null || seenOrderSet.contains(orderId)) continue;

          seenOrderSet.add(orderId);
          final number = map['order_number'];
          await notifier.show(
            orderId.hashCode,
            'New delivery ready',
            'Order #$number is available for pickup',
            const NotificationDetails(
              android: AndroidNotificationDetails(
                _channelId,
                _channelName,
                importance: Importance.max,
                priority: Priority.max,
              ),
              iOS: DarwinNotificationDetails(),
            ),
          );
        }

        await prefs.setStringList(
          BackgroundNotificationPrefs.seenOrderIds,
          seenOrderSet.take(200).toList(),
        );
      }
    }

    await prefs.setStringList(seenKey, seenSet.take(200).toList());
  } catch (_) {}
}
