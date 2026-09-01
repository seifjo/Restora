import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:master_system_dash/app.dart';
import 'package:master_system_dash/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {}

  await Supabase.initialize(
    url: dotenv.env['SUPABASE_URL'] ?? kFallbackUrl,
    publishableKey: dotenv.env['SUPABASE_ANON_KEY'] ?? kFallbackAnonKey,
  );

  runApp(const MasterDashApp());
}
