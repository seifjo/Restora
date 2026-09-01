/// Firebase Cloud Messaging — token registration + foreground display.
library;

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:restora_rider/firebase_messaging_background.dart';
import 'package:restora_rider/firebase_options.dart';
import 'package:restora_rider/services/fcm_local_notifications.dart';

class FcmService {
  FcmService._();
  static final instance = FcmService._();

  StreamSubscription<String>? _tokenRefreshSub;
  String? _token;
  bool _initialized = false;

  String? get token => _token;

  Future<void> init() async {
    if (_initialized || kIsWeb) return;

    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    final messaging = FirebaseMessaging.instance;

    await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    await messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    await FcmLocalNotifications.ensureInitialized();

    FirebaseMessaging.onMessage.listen((message) async {
      await FcmLocalNotifications.show(message);
    });

    FirebaseMessaging.onMessageOpenedApp.listen((_) {});

    try {
      _token = await messaging.getToken();
    } catch (_) {
      // Emulators often fail with SERVICE_NOT_AVAILABLE — app still runs.
    }
    _tokenRefreshSub ??= messaging.onTokenRefresh.listen((token) {
      _token = token;
    });

    _initialized = true;
  }

  Future<void> dispose() async {
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
  }
}
