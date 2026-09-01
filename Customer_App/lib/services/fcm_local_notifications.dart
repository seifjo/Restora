/// Shows FCM alerts via flutter_local_notifications (foreground + background).
library;

import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FcmLocalNotifications {
  FcmLocalNotifications._();

  static const seenKey = 'push_seen_notification_ids';
  static const channelId = 'restora_orders';
  static const channelName = 'Order updates';

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> ensureInitialized() async {
    if (_ready || kIsWeb) return;

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: ios),
    );

    if (Platform.isAndroid) {
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              channelId,
              channelName,
              description: 'Order status and delivery alerts',
              importance: Importance.high,
            ),
          );
    }

    _ready = true;
  }

  static Future<bool> show(RemoteMessage message) async {
    await ensureInitialized();

    final notificationId =
        message.data['notification_id'] as String? ?? message.messageId;
    if (notificationId != null && await _alreadySeen(notificationId)) {
      return false;
    }

    final title = message.notification?.title ??
        message.data['title'] as String? ??
        'Restora';
    final body = message.notification?.body ??
        message.data['body'] as String? ??
        '';

    if (title.isEmpty && body.isEmpty) return false;

    final id = (notificationId ?? '$title$body').hashCode;
    await _plugin.show(
      id,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );

    if (notificationId != null) {
      await _markSeen(notificationId);
    }
    return true;
  }

  static Future<bool> _alreadySeen(String id) async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(seenKey) ?? const []).contains(id);
  }

  static Future<void> _markSeen(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getStringList(seenKey) ?? [];
    if (seen.contains(id)) return;
    seen.add(id);
    await prefs.setStringList(seenKey, seen.take(200).toList());
  }
}
