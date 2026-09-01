import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'screens/login_screen.dart';
import 'screens/shell_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var configError = '';
  try {
    await dotenv.load();
  } catch (_) {
    configError = 'Could not read .env. Copy .env.example and fill it in.';
  }

  if (configError.isEmpty && !isSupabaseConfigured) {
    configError = 'SUPABASE_URL and SUPABASE_ANON_KEY must be set in .env.';
  }

  if (configError.isEmpty) {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseAnonKey,
      );
    } catch (e) {
      configError = friendlyError(e);
    }
  }

  runApp(SupportCenterApp(configError: configError));
}

class SupportCenterApp extends StatelessWidget {
  const SupportCenterApp({super.key, this.configError = ''});

  final String configError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Restora Support Center',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(),
      home: configError.isEmpty
          ? const GateScreen()
          : _ConfigErrorScreen(message: configError),
    );
  }
}

/// Swaps between login and the workspace as the Supabase session changes.
class GateScreen extends StatelessWidget {
  const GateScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = snapshot.data?.session ??
            Supabase.instance.client.auth.currentSession;
        if (session == null) return const LoginScreen();
        // Rebuild the shell from scratch per session so bootstrap re-runs.
        return ShellScreen(key: ValueKey(session.user.id));
      },
    );
  }
}

class _ConfigErrorScreen extends StatelessWidget {
  const _ConfigErrorScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.settings_outlined,
                  size: 40,
                  color: AppTheme.warning,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Support Center is not configured',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
