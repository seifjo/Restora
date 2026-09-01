/// In-app + local notifications via Supabase `notifications` table.
library;

import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/services/background_notification_service.dart';
import 'package:restora_customer/services/fcm_service.dart';
import 'package:restora_customer/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class PushNotificationService {
  PushNotificationService._();
  static final instance = PushNotificationService._();

  static const _deviceIdKey = 'push_device_id';
  static const _seenKey = 'push_seen_notification_ids';

  final _local = FlutterLocalNotificationsPlugin();
  final _settings = SettingsService();
  Timer? _pollTimer;
  RealtimeChannel? _channel;
  StreamSubscription<String>? _tokenRefreshSub;
  String? _activeRecipientType;
  String? _activeRecipientId;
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
              'restora_orders',
              'Order updates',
              description: 'Order status and delivery alerts',
              importance: Importance.high,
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

  Future<void> startForCustomer(String customerId) async {
    await init();
    await _start(recipientType: 'customer', recipientId: customerId);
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
    _activeRecipientType = null;
    _activeRecipientId = null;
  }

  Future<void> _start({
    required String recipientType,
    required String recipientId,
  }) async {
    if (_activeRecipientType == recipientType &&
        _activeRecipientId == recipientId) {
      return;
    }
    await stop();

    _activeRecipientType = recipientType;
    _activeRecipientId = recipientId;

    try {
      if (Firebase.apps.isNotEmpty) {
        _tokenRefreshSub?.cancel();
        _tokenRefreshSub =
            FirebaseMessaging.instance.onTokenRefresh.listen((_) async {
          try {
            await _registerDevice(
              recipientType: recipientType,
              recipientId: recipientId,
            );
          } catch (_) {}
        });
      }
    } catch (_) {}

    try {
      await _registerDevice(
        recipientType: recipientType,
        recipientId: recipientId,
      );
    } catch (_) {}

    try {
      await BackgroundNotificationService.instance.start(
        recipientId: recipientId,
        recipientType: recipientType,
      );
    } catch (_) {}

    await _poll();
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) => _poll());

    try {
      _channel = Supabase.instance.client
          .channel('notifications-$recipientType-$recipientId')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'recipient_id',
              value: recipientId,
            ),
            callback: (payload) {
              final row = payload.newRecord;
              if (row['recipient_type'] == recipientType) {
                _handleRow(Map<String, dynamic>.from(row));
              }
            },
          )
          .subscribe();
    } catch (_) {}
  }

  Future<void> _registerDevice({
    required String recipientType,
    required String recipientId,
  }) async {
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
      Supabase.instance.client.from('notification_tokens').upsert(
        {
          'user_type': recipientType == 'customer' ? 'customer' : 'driver',
          'user_id': recipientId,
          'token': token,
          'platform': platform,
          'is_active': true,
          'last_used_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'user_type,user_id,token',
      ),
    );

    if (token.length > 80) {
      try {
        await withTimeout(
          Supabase.instance.client.rpc('deactivate_legacy_notification_tokens', params: {
            'p_user_type': recipientType == 'customer' ? 'customer' : 'driver',
            'p_user_id': recipientId,
            'p_keep_token': token,
          }),
        );
      } catch (_) {}
    }
  }

  Future<void> _poll() async {
    final type = _activeRecipientType;
    final id = _activeRecipientId;
    if (type == null || id == null) return;

    try {
      final rows = await withTimeout(
        Supabase.instance.client
            .from('notifications')
            .select()
            .eq('recipient_type', type)
            .eq('recipient_id', id)
            .eq('is_read', false)
            .order('created_at', ascending: false)
            .limit(20),
      );

      for (final row in rows as List) {
        await _handleRow(Map<String, dynamic>.from(row as Map));
      }
    } catch (_) {}
  }

  Future<void> _handleRow(Map<String, dynamic> row) async {
    final id = row['id'] as String?;
    if (id == null || _seenIds.contains(id)) return;

    final notificationType = row['notification_type'] as String? ?? '';
    if (notificationType.contains('promo') ||
        notificationType.contains('offer')) {
      if (!await _settings.promotions) return;
    } else if (!await _settings.orderUpdates) {
      return;
    }

    _seenIds.add(id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_seenKey, _seenIds.take(200).toList());

    final title = row['title'] as String? ?? 'Restora';
    final body = row['body'] as String? ?? '';

    if (await ensurePermission()) {
      await _local.show(
        id.hashCode,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'restora_orders',
            'Order updates',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    }
  }
}
