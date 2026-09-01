/// Owner — driver commission rate for delivery earnings.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/platform/commission_settings_service.dart';

final commissionSettingsServiceProvider =
    Provider((_) => CommissionSettingsService());

final commissionSettingsProvider =
    FutureProvider.autoDispose<CommissionSettings?>((ref) async {
  final auth = ref.watch(authStateProvider);
  if (auth is! Authenticated) return null;
  return ref
      .read(commissionSettingsServiceProvider)
      .fetch(auth.restaurantId);
});

class CommissionSettingsScreen extends ConsumerStatefulWidget {
  const CommissionSettingsScreen({super.key});

  @override
  ConsumerState<CommissionSettingsScreen> createState() =>
      _CommissionSettingsScreenState();
}

class _CommissionSettingsScreenState
    extends ConsumerState<CommissionSettingsScreen> {
  final _driverRateCtrl = TextEditingController();
  bool _loaded = false;
  bool _saving = false;

  @override
  void dispose() {
    _driverRateCtrl.dispose();
    super.dispose();
  }

  void _loadFields(CommissionSettings settings) {
    if (_loaded) return;
    _driverRateCtrl.text = settings.driverCommissionRate.toStringAsFixed(0);
    _loaded = true;
  }

  Future<void> _save(String restaurantId) async {
    final rate = double.tryParse(_driverRateCtrl.text.trim());
    if (rate == null || rate < 0 || rate > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a driver rate between 0 and 100')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(commissionSettingsServiceProvider).save(
            restaurantId: restaurantId,
            driverCommissionRate: rate,
          );
      ref.invalidate(commissionSettingsProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Commission settings saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(commissionSettingsProvider);
    final auth = ref.watch(authStateProvider);
    final restaurantId =
        auth is Authenticated ? auth.restaurantId : null;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (settings) {
          if (settings == null || restaurantId == null) {
            return const Center(child: Text('Sign in as owner to manage commissions'));
          }
          _loadFields(settings);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => context.go(AppRoutes.ownerDashboard),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Driver commission',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Set how much of each delivery fee your riders earn when they complete a delivery.',
                  style: TextStyle(color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 24),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _driverRateCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Driver share of delivery fee (%)',
                            helperText:
                                'Platform default: ${settings.platformDefaultDriverRate.toStringAsFixed(0)}%',
                            suffixText: '%',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.elevatedBg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'How it works',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'If delivery fee is \$5.00 and driver rate is ${settings.driverCommissionRate.toStringAsFixed(0)}%, '
                                'the rider earns \$${(5 * settings.driverCommissionRate / 100).toStringAsFixed(2)} per delivery.',
                                style: const TextStyle(
                                  color: AppTheme.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                              if (settings.hasRestaurantOverride) ...[
                                const SizedBox(height: 8),
                                const Text(
                                  'Using your restaurant override.',
                                  style: TextStyle(
                                    color: AppTheme.accentColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _saving
                              ? null
                              : () => _save(restaurantId),
                          icon: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.save_outlined),
                          label: Text(_saving ? 'Saving…' : 'Save settings'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
