import 'package:flutter/material.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/settings_service.dart';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends State<NotificationSettingsScreen> {
  final _settings = SettingsService();
  bool _orderUpdates = true;
  bool _promotions = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final order = await _settings.orderUpdates;
    final promo = await _settings.promotions;
    if (mounted) {
      setState(() {
        _orderUpdates = order;
        _promotions = promo;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(title: Text(l10n.notifications)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _SettingsCard(
                  children: [
                    SwitchListTile(
                      title: Text(l10n.t('Order updates', 'تحديثات الطلب')),
                      subtitle: Text(
                        l10n.t(
                          'Status changes, delivery alerts',
                          'تغيّر الحالة وتنبيهات التوصيل',
                        ),
                        style: const TextStyle(
                          fontSize: 13,
                          color: kTextSecondary,
                        ),
                      ),
                      value: _orderUpdates,
                      activeTrackColor: kPrimaryColor.withValues(alpha: 0.5),
                      thumbColor: WidgetStateProperty.resolveWith((s) {
                        if (s.contains(WidgetState.selected)) return kPrimaryColor;
                        return null;
                      }),
                      onChanged: (v) async {
                        setState(() => _orderUpdates = v);
                        await _settings.setOrderUpdates(v);
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: Text(l10n.t('Offers & promotions', 'العروض والخصومات')),
                      subtitle: Text(
                        l10n.t(
                          'Deals from your favourite restaurants',
                          'عروض من مطاعمك المفضلة',
                        ),
                        style: const TextStyle(
                          fontSize: 13,
                          color: kTextSecondary,
                        ),
                      ),
                      value: _promotions,
                      activeTrackColor: kPrimaryColor.withValues(alpha: 0.5),
                      thumbColor: WidgetStateProperty.resolveWith((s) {
                        if (s.contains(WidgetState.selected)) return kPrimaryColor;
                        return null;
                      }),
                      onChanged: (v) async {
                        setState(() => _promotions = v);
                        await _settings.setPromotions(v);
                      },
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(children: children),
    );
  }
}
