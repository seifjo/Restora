/// In-app + local notifications for riders via Supabase.
library;

import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:restora_rider/config.dart';
import 'package:restora_rider/services/fcm_service.dart';
import 'package:restora_rider/services/background_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class RiderNotificationService {
  RiderNotificationService._();
  static final instance = RiderNotificationService._();

  static const _deviceIdKey = 'rider_push_device_id';
  static const _seenKey = 'rider_push_seen_ids';

  final _local = FlutterLocalNotificationsPlugin();
  Timer? _pollTimer;
  RealtimeChannel? _channel;
  StreamSubscription<String>? _tokenRefreshSub;
  String? _riderId;
  final _seenIds = <String>{};
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _local.initialize(
      const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (_) {},
    );

    if (Platform.isAndroid) {
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              'restora_rider',
              'Delivery jobs',
              description: 'New delivery assignments and updates',
              importance: Importance.max,
            ),
          );
    }

    final prefs = await SharedPreferences.getInstance();
    _seenIds.addAll(prefs.getStringList(_seenKey) ?? const []);
  }

  Future<bool> ensurePermission() async {
    if (kIsWeb) return false;
    final status = await Permission.notification.status;
    if (status.isGranted || status.isLimited) return true;
    final result = await Permission.notification.request();
    return result.isGranted || result.isLimited;
  }

  Future<void> startForRider(String riderId) async {
    await init();
    if (_riderId == riderId && _pollTimer != null) return;

    await stop();
    _riderId = riderId;

    try {
      if (Firebase.apps.isNotEmpty) {
        _tokenRefreshSub?.cancel();
        _tokenRefreshSub =
            FirebaseMessaging.instance.onTokenRefresh.listen((_) async {
          try {
            await _registerDevice(riderId);
          } catch (_) {}
        });
      }
    } catch (_) {}

    try {
      await _registerDevice(riderId);
    } catch (_) {}

    try {
      await BackgroundNotificationService.instance.start(riderId: riderId);
    } catch (_) {}

    try {
      await ensurePermission();
    } catch (_) {}

    await _poll();
    _pollTimer = Timer.periodic(const Duration(seconds: 12), (_) => _poll());

    try {
      _channel = Supabase.instance.client
          .channel('rider-notifications-$riderId')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'recipient_id',
              value: riderId,
            ),
            callback: (payload) {
              final row = payload.newRecord;
              if (row['recipient_type'] == 'driver') {
                _handleRow(Map<String, dynamic>.from(row));
              }
            },
          )
          .subscribe();
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await BackgroundNotificationService.instance.stop();
    } catch (_) {}
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_channel != null) {
      try {
        await Supabase.instance.client.removeChannel(_channel!);
      } catch (_) {}
      _channel = null;
    }
    _riderId = null;
  }

  Future<void> _registerDevice(String riderId) async {
    final platform = Platform.isAndroid
        ? 'android'
        : Platform.isIOS
            ? 'ios'
            : 'desktop';

    var token = FcmService.instance.token;
    if (token == null || token.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      token = FcmService.instance.token;
    }

    if (token == null || token.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      token = prefs.getString(_deviceIdKey);
      token ??= const Uuid().v4();
      await prefs.setString(_deviceIdKey, token);
    }

    await withTimeout(
      Supabase.instance.client.rpc('register_driver_notification_token', params: {
        'p_rider_id': riderId,
        'p_token': token,
        'p_platform': platform,
      }),
    );
  }

  Future<void> showLocal({
    required String title,
    required String body,
  }) async {
    await init();
    if (!await ensurePermission()) return;
    await _local.show(
      title.hashCode ^ body.hashCode,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'restora_rider',
          'Delivery jobs',
          importance: Importance.max,
          priority: Priority.max,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<void> _poll() async {
    final id = _riderId;
    if (id == null) return;

    try {
      final rows = await withTimeout(
        Supabase.instance.client.rpc('get_driver_notifications', params: {
          'p_rider_id': id,
          'p_limit': 20,
        }),
      );

      for (final row in rows as List) {
        await _handleRow(Map<String, dynamic>.from(row as Map));
      }
    } catch (_) {}
  }

  Future<void> _handleRow(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null || _seenIds.contains(id)) return;

    _seenIds.add(id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_seenKey, _seenIds.take(200).toList());

    if (!await ensurePermission()) return;

    await _local.show(
      id.hashCode,
      row['title'] as String? ?? 'New delivery',
      row['body'] as String? ?? '',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'restora_rider',
          'Delivery jobs',
          importance: Importance.max,
          priority: Priority.max,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }
}
