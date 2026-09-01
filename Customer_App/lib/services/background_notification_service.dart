/// Starts/stops the Android foreground service that polls order notifications.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/services/background_notification_prefs.dart';
import 'package:restora_customer/services/background_notification_runner.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BackgroundNotificationService {
  BackgroundNotificationService._();
  static final instance = BackgroundNotificationService._();

  bool _configured = false;

  Future<void> configure() async {
    if (_configured || kIsWeb) return;
    _configured = true;

    final service = FlutterBackgroundService();
    await service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onCustomerBackgroundStart,
        autoStart: false,
        isForegroundMode: true,
        foregroundServiceNotificationId: 8888,
        initialNotificationTitle: 'Restora',
        initialNotificationContent: 'Monitoring your order updates',
        foregroundServiceTypes: [AndroidForegroundType.dataSync],
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: onCustomerBackgroundStart,
        onBackground: onCustomerIosBackground,
      ),
    );
  }

  Future<void> start({
    required String recipientId,
    required String recipientType,
  }) async {
    if (kIsWeb) return;
    await configure();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(BackgroundNotificationPrefs.shouldRun, true);
    await prefs.setString(BackgroundNotificationPrefs.recipientId, recipientId);
    await prefs.setString(BackgroundNotificationPrefs.recipientType, recipientType);
    await prefs.setString(BackgroundNotificationPrefs.appMode, 'customer');
    await prefs.setString(
      BackgroundNotificationPrefs.supabaseUrl,
      dotenv.env['SUPABASE_URL'] ?? kFallbackUrl,
    );
    await prefs.setString(
      BackgroundNotificationPrefs.supabaseAnonKey,
      dotenv.env['SUPABASE_ANON_KEY'] ?? kFallbackAnonKey,
    );

    final service = FlutterBackgroundService();
    final running = await service.isRunning();
    if (!running) {
      await service.startService();
    } else {
      service.invoke('refresh');
    }
  }

  Future<void> stop() async {
    if (kIsWeb) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(BackgroundNotificationPrefs.shouldRun, false);

    final service = FlutterBackgroundService();
    if (await service.isRunning()) {
      service.invoke('stopService');
    }
  }
}
