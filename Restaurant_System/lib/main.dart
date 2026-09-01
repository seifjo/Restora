/// ISIS MARKET — Application Entry Point
///
/// Initializes all core services before launching the UI.
/// Order of initialization matters:
/// 1. Flutter bindings
/// 2. Window configuration
/// 3. Environment config
/// 4. Logger
/// 5. Supabase (if configured)
/// 6. App launch with ProviderScope
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/app.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/settings/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:window_manager/window_manager.dart';

Future<void> main() async {
  // 1. Flutter bindings
  WidgetsFlutterBinding.ensureInitialized();

  // 2. Environment config (before window title)
  try {
    await dotenv.load(fileName: '.env');
  } catch (e) {
    debugPrint('Warning: .env file not found, using defaults');
  }

  // 3. Window configuration (Windows desktop)
  if (Platform.isWindows) {
    await windowManager.ensureInitialized();
    final windowOptions = WindowOptions(
      size: Size(1400, 900),
      minimumSize: Size(1200, 700),
      center: true,
      title: AppConfig.appName,
      backgroundColor: Color(0xFF0F1117),
      titleBarStyle: TitleBarStyle.normal,
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  // 4. Logger
  await AppLogger.instance.initialize();
  AppLogger.instance.info('${AppConfig.appName} starting...', tag: 'Main');
  AppLogger.instance.info('Version: ${AppConfig.appVersion}', tag: 'Main');

  // 5. Global error handling
  FlutterError.onError = (details) {
    AppLogger.instance.error(
      'Flutter framework error',
      tag: 'FlutterError',
      error: details.exception,
      stackTrace: details.stack,
    );
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    AppLogger.instance.fatal(
      'Unhandled platform error',
      tag: 'PlatformError',
      error: error,
      stackTrace: stack,
    );
    return true;
  };

  // 6. Supabase initialization (optional — app works without it)
  if (AppConfig.isSupabaseConfigured) {
    try {
      await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        publishableKey: AppConfig.supabaseAnonKey,
      );
      AppLogger.instance.info('Supabase initialized', tag: 'Main');
    } catch (e) {
      AppLogger.instance.warning(
        'Supabase initialization failed — operating in offline mode: $e',
        tag: 'Main',
      );
    }
  } else {
    AppLogger.instance.info(
      'Supabase not configured — operating in offline mode',
      tag: 'Main',
    );
  }

  // 7. Clean old logs
  await AppLogger.instance.cleanOldLogs(keepDays: 30);

  // 8. Launch application
  AppLogger.instance.info('Launching UI...', tag: 'Main');
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const RestoraApp(),
    ),
  );
}

