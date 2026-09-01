import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/screens/app_shell.dart';
import 'package:restora_customer/screens/login_screen.dart';
import 'package:restora_customer/screens/permissions_screen.dart';
import 'package:restora_customer/services/auth_service.dart';
import 'package:restora_customer/services/cart_service.dart';
import 'package:restora_customer/services/locale_service.dart';
import 'package:restora_customer/services/push_notification_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class GateScreen extends StatefulWidget {
  const GateScreen({super.key});

  @override
  State<GateScreen> createState() => _GateScreenState();
}

class _GateScreenState extends State<GateScreen> {
  @override
  void initState() {
    super.initState();
    Supabase.instance.client.auth.onAuthStateChange.listen((_) async {
      if (!mounted) return;
      try {
        await context.read<CartService>().reloadForUser();
      } catch (_) {}
      try {
        await _syncNotifications();
      } catch (_) {}
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await _syncNotifications();
      } catch (_) {}
    });
  }

  Future<void> _syncNotifications() async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid != null) {
      await PushNotificationService.instance.startForCustomer(uid);
    } else {
      await PushNotificationService.instance.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = context.watch<LocaleService>();
    final auth = context.watch<AuthService>();

    if (!locale.permissionsPromptDone) {
      return PermissionsScreen(
        onDone: () {
          if (mounted) setState(() {});
        },
      );
    }

    if (auth.isSignedIn) {
      return const AppShell();
    }
    return const LoginScreen();
  }
}
