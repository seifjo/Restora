import 'package:flutter/material.dart';
import 'package:master_system_dash/screens/dashboard_screen.dart';
import 'package:master_system_dash/screens/login_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MasterDashApp extends StatefulWidget {
  const MasterDashApp({super.key});

  @override
  State<MasterDashApp> createState() => _MasterDashAppState();
}

class _MasterDashAppState extends State<MasterDashApp> {
  @override
  void initState() {
    super.initState();
    Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = Supabase.instance.client.auth.currentSession;

    return MaterialApp(
      title: 'Restora Master',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6366F1),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0F1117),
      ),
      home: session == null ? const LoginScreen() : const DashboardScreen(),
    );
  }
}
