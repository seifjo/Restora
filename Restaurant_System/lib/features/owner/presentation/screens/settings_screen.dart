/// Restora — Settings Screen (Owner / Manager)
///
/// Restaurant profile, sync preferences, and printing options.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/auth/restaurant_service.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/l10n/restora_localizations.dart';
import 'package:isis_market/core/settings/app_settings.dart';
import 'package:isis_market/core/settings/locale_notifier.dart';
import 'package:isis_market/core/sync/auto_sync_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = RestoraLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final restaurantId =
        authState is Authenticated ? authState.restaurantId : '—';
    final restaurantAsync = ref.watch(currentRestaurantProvider);
    final settings = ref.watch(appSettingsProvider);
    final sync = ref.watch(autoSyncProvider);
    final lastSync = ref.watch(lastSyncAtProvider);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded,
                      color: AppTheme.textPrimary),
                  tooltip: l10n.back,
                  onPressed: () => context.go(AppRoutes.ownerDashboard),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.settings,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        )),
                    const SizedBox(height: 4),
                    Text(l10n.settingsSubtitle,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppTheme.textTertiary,
                        )),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 28),

            _SettingsSection(
              title: l10n.restaurant,
              icon: Icons.storefront_rounded,
              trailing: TextButton.icon(
                onPressed: () => _editRestaurant(context, ref),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: Text(l10n.edit),
              ),
              children: [
                _SettingsItem(
                  label: 'Restaurant ID',
                  value: restaurantId,
                  icon: Icons.fingerprint_rounded,
                ),
                restaurantAsync.when(
                  data: (info) => Column(
                    children: [
                      _SettingsItem(
                        label: 'Name',
                        value: info?.name ?? '—',
                        icon: Icons.badge_outlined,
                      ),
                      _SettingsItem(
                        label: 'Currency',
                        value: info?.currency ?? 'USD',
                        icon: Icons.attach_money_rounded,
                      ),
                      _SettingsItem(
                        label: 'Tax Rate',
                        value:
                            '${((info?.taxRate ?? 0) * 100).toStringAsFixed(1)}%',
                        icon: Icons.percent_rounded,
                      ),
                      _SettingsItem(
                        label: 'Phone',
                        value: (info?.phone?.isNotEmpty == true)
                            ? info!.phone!
                            : '—',
                        icon: Icons.phone_outlined,
                      ),
                      _SettingsItem(
                        label: 'Address',
                        value: (info?.address?.isNotEmpty == true)
                            ? info!.address!
                            : '—',
                        icon: Icons.location_on_outlined,
                      ),
                    ],
                  ),
                  loading: () => const Padding(
                    padding: EdgeInsets.all(16),
                    child: LinearProgressIndicator(),
                  ),
                  error: (_, __) => const _SettingsItem(
                    label: 'Restaurant',
                    value: 'Failed to load',
                    icon: Icons.error_outline,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            _SettingsSection(
              title: l10n.customerApp,
              icon: Icons.phone_android_rounded,
              children: [
                ListTile(
                  leading: const Icon(Icons.delivery_dining_outlined,
                      color: AppTheme.primaryColor),
                  title: Text(l10n.deliveryProfile,
                      style: const TextStyle(color: AppTheme.textPrimary)),
                  subtitle: const Text(
                    'Fees, minimum order, availability',
                    style: TextStyle(fontSize: 12, color: AppTheme.textTertiary),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go(AppRoutes.ownerDeliveryProfile),
                ),
                ListTile(
                  leading: const Icon(Icons.local_offer_outlined,
                      color: AppTheme.primaryColor),
                  title: Text(l10n.coupons,
                      style: const TextStyle(color: AppTheme.textPrimary)),
                  subtitle: const Text(
                    'Promo codes for customer checkout',
                    style: TextStyle(fontSize: 12, color: AppTheme.textTertiary),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go(AppRoutes.ownerCoupons),
                ),
              ],
            ),
            const SizedBox(height: 20),

            _SettingsSection(
              title: 'Sync & Backup',
              icon: Icons.sync_rounded,
              children: [
                _SettingsToggle(
                  label: 'Auto-sync to Supabase',
                  subtitle: 'Pull orders & table status when online',
                  value: sync.enabled,
                  onChanged: (v) async {
                    await settings.setAutoSync(v);
                    sync.setEnabled(v);
                  },
                ),
                _SettingsToggle(
                  label: 'Auto-backup database',
                  subtitle: 'Keep a daily local backup copy',
                  value: settings.autoBackup,
                  onChanged: (v) async {
                    await settings.setAutoBackup(v);
                    ref.invalidate(appSettingsProvider);
                  },
                ),
                _SettingsItem(
                  label: 'Last Sync',
                  value: lastSync == null
                      ? 'Never'
                      : DateFormat('MMM d, HH:mm:ss').format(lastSync),
                  icon: Icons.schedule_rounded,
                ),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: sync.enabled ? () => sync.syncNow() : null,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Sync now'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            _SettingsSection(
              title: 'Printing',
              icon: Icons.print_rounded,
              children: [
                _SettingsToggle(
                  label: 'Auto-print receipts',
                  subtitle: 'Print receipt after payment',
                  value: settings.autoPrintReceipts,
                  onChanged: (v) async {
                    await settings.setAutoPrintReceipts(v);
                    ref.invalidate(appSettingsProvider);
                  },
                ),
                _SettingsToggle(
                  label: 'Auto-print kitchen tickets',
                  subtitle: 'Print order ticket for kitchen',
                  value: settings.autoPrintKitchen,
                  onChanged: (v) async {
                    await settings.setAutoPrintKitchen(v);
                    ref.invalidate(appSettingsProvider);
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),

            _SettingsSection(
              title: l10n.application,
              icon: Icons.settings_rounded,
              children: [
                _LanguagePicker(l10n: l10n),
                _SettingsItem(
                  label: 'Version',
                  value: AppConfig.appVersion,
                  icon: Icons.info_outline_rounded,
                ),
                const _SettingsItem(
                  label: 'Database',
                  value: 'SQLite (Drift)',
                  icon: Icons.storage_rounded,
                ),
                const _SettingsItem(
                  label: 'Platform',
                  value: 'Windows Desktop',
                  icon: Icons.desktop_windows_rounded,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editRestaurant(BuildContext context, WidgetRef ref) async {
    final current = await ref.read(currentRestaurantProvider.future);
    if (current == null || !context.mounted) return;

    final nameCtrl = TextEditingController(text: current.name);
    final currencyCtrl = TextEditingController(text: current.currency);
    final taxCtrl = TextEditingController(
      text: (current.taxRate * 100).toStringAsFixed(1),
    );
    final phoneCtrl = TextEditingController(text: current.phone ?? '');
    final addressCtrl = TextEditingController(text: current.address ?? '');
    final emailCtrl = TextEditingController(text: current.email ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceBg,
        title: const Text('Edit restaurant'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: currencyCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Currency (e.g. USD)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: taxCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'Tax rate (%)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(labelText: 'Phone'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved != true) return;
    final taxPct =
        double.tryParse(taxCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    final updated = current.copyWith(
      name: nameCtrl.text.trim().isEmpty ? current.name : nameCtrl.text.trim(),
      currency: currencyCtrl.text.trim().isEmpty
          ? current.currency
          : currencyCtrl.text.trim().toUpperCase(),
      taxRate: (taxPct / 100).clamp(0, 1),
      phone: phoneCtrl.text.trim(),
      address: addressCtrl.text.trim(),
      email: emailCtrl.text.trim(),
    );
    await ref.read(restaurantServiceProvider).saveRestaurant(updated);
    ref.invalidate(currentRestaurantProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Restaurant settings saved')),
      );
    }
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
    this.trailing,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(icon, size: 20, color: AppTheme.primaryColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      )),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          const Divider(height: 1, color: AppTheme.borderColor),
          ...children,
        ],
      ),
    );
  }
}

class _SettingsItem extends StatelessWidget {
  const _SettingsItem({
    required this.label,
    required this.value,
    required this.icon,
  });
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppTheme.textTertiary),
          const SizedBox(width: 12),
          Text(label,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                color: AppTheme.textSecondary,
              )),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguagePicker extends ConsumerWidget {
  const _LanguagePicker({required this.l10n});

  final RestoraLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeNotifierProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.language_rounded,
              size: 18, color: AppTheme.textTertiary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(l10n.language,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  color: AppTheme.textSecondary,
                )),
          ),
          DropdownButton<String>(
            value: locale.languageCode,
            underline: const SizedBox.shrink(),
            items: [
              DropdownMenuItem(
                value: 'en',
                child: Text(l10n.languageEnglish),
              ),
              DropdownMenuItem(
                value: 'ar',
                child: Text(l10n.languageArabic),
              ),
            ],
            onChanged: (code) {
              if (code == null) return;
              ref.read(localeNotifierProvider.notifier).setLocale(Locale(code));
            },
          ),
        ],
      ),
    );
  }
}

class _SettingsToggle extends StatelessWidget {
  const _SettingsToggle({
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      color: AppTheme.textPrimary,
                    )),
                Text(subtitle,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppTheme.textTertiary,
                    )),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeTrackColor: AppTheme.success,
          ),
        ],
      ),
    );
  }
}
