import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/locale_service.dart';
import 'package:restora_customer/services/permissions_service.dart';

class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  final _permissions = PermissionsService();
  bool _locationGranted = false;
  bool _notificationGranted = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final loc = await _permissions.checkLocationAccess();
    final notif = await _permissions.isNotificationGranted();
    if (mounted) {
      setState(() {
        _locationGranted = loc == LocationAccess.granted;
        _notificationGranted = notif;
      });
    }
  }

  Future<void> _requestAll() async {
    setState(() => _busy = true);
    final locAccess = await _permissions.requestLocationAccess();
    final notif = await _permissions.requestNotifications();
    if (mounted) {
      setState(() {
        _locationGranted = locAccess == LocationAccess.granted;
        _notificationGranted = notif;
        _busy = false;
      });
    }
    await _finish();
  }

  Future<void> _finish() async {
    await context.read<LocaleService>().markPermissionsDone();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: kLightScaffold,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Icon(Icons.location_on_rounded,
                  size: 72, color: kPrimaryColor.withValues(alpha: 0.85)),
              const SizedBox(height: 24),
              Text(
                l10n.permissionsTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: kTextPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.permissionsBody,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextSecondary, height: 1.4),
              ),
              const SizedBox(height: 32),
              _PermissionTile(
                icon: Icons.my_location_rounded,
                title: l10n.locationPermission,
                subtitle: l10n.locationPermissionSub,
                granted: _locationGranted,
              ),
              const SizedBox(height: 12),
              _PermissionTile(
                icon: Icons.notifications_active_outlined,
                title: l10n.notificationPermission,
                subtitle: l10n.notificationPermissionSub,
                granted: _notificationGranted,
              ),
              const Spacer(),
              FilledButton(
                onPressed: _busy ? null : _requestAll,
                child: _busy
                    ? const SizedBox(
                        height: 22,
                        width: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.continueBtn),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _busy ? null : _finish,
                child: Text(l10n.skipForNow),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  const _PermissionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.granted,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool granted;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: kPrimaryColor),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
        trailing: Icon(
          granted ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
          color: granted ? kAccentGreen : kTextSecondary,
        ),
      ),
    );
  }
}
