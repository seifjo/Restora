import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:restora_rider/services/background_notification_service.dart';
import 'package:restora_rider/services/fcm_service.dart';
import 'package:restora_rider/services/rider_notification_service.dart';
import 'package:restora_rider/app.dart';
import 'package:restora_rider/config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env').timeout(const Duration(seconds: 2));
  } catch (_) {}

  await Supabase.initialize(
    url: dotenv.env['SUPABASE_URL'] ?? kFallbackUrl,
    publishableKey: dotenv.env['SUPABASE_ANON_KEY'] ?? kFallbackAnonKey,
    authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
  );

  try {
    await FcmService.instance.init();
  } catch (_) {
    // Push is optional — don't block app startup on FCM failures.
  }
  await RiderNotificationService.instance.init();
  await BackgroundNotificationService.instance.configure();

  runApp(const RestoraRiderApp());
}
