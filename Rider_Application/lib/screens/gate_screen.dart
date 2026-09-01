import 'package:flutter/material.dart';
import 'package:restora_rider/screens/shell_screen.dart';
import 'package:restora_rider/screens/welcome_screen.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/services/rider_notification_service.dart';

/// Boots local session → Welcome or main shell.
class GateScreen extends StatefulWidget {
  const GateScreen({super.key});

  @override
  State<GateScreen> createState() => _GateScreenState();
}

class _GateScreenState extends State<GateScreen> {
  bool _loading = true;
  bool _signedIn = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _boot() async {
    await RiderSession.instance.loadLocal();
    if (RiderSession.instance.isSignedIn) {
      // Refresh cloud profile in background; don't block UI.
      // ignore: unawaited_futures
      RiderSession.instance.refreshFromCloud();
      final riderId = RiderSession.instance.riderId;
      if (riderId != null) {
        try {
          await RiderNotificationService.instance.ensurePermission();
          await RiderNotificationService.instance.startForRider(riderId);
        } catch (_) {}
      }
    }
    if (!mounted) return;
    setState(() {
      _signedIn = RiderSession.instance.isSignedIn;
      _loading = false;
    });
  }

  Future<void> _onAuthed() async {
    setState(() => _signedIn = true);
    final riderId = RiderSession.instance.riderId;
    if (riderId == null) return;
    try {
      await RiderNotificationService.instance.ensurePermission();
      await RiderNotificationService.instance.startForRider(riderId);
    } catch (_) {}
  }

  void _onSignedOut() {
    // ignore: unawaited_futures
    RiderNotificationService.instance.stop();
    setState(() => _signedIn = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.delivery_dining, size: 56, color: Color(0xFF2DD4BF)),
              SizedBox(height: 16),
              CircularProgressIndicator(),
            ],
          ),
        ),
      );
    }
    if (!_signedIn) {
      return WelcomeScreen(onAuthed: _onAuthed);
    }
    return ShellScreen(onSignedOut: _onSignedOut);
  }
}
