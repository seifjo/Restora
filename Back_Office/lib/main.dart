import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var configError = '';
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    configError = 'Could not read .env. Copy .env.example to .env and fill it in.';
  }

  if (configError.isEmpty && !isSupabaseConfigured) {
    configError = 'SUPABASE_URL and SUPABASE_ANON_KEY are missing from .env.';
  }

  if (configError.isEmpty) {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabaseAnonKey,
    );
  }

  runApp(BackOfficeApp(configError: configError.isEmpty ? null : configError));
}
