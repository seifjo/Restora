/// The customer's vouchers, with the limits that decide whether each one
/// can be used at checkout.
library;

import 'package:flutter/material.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/voucher_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/utils/app_images.dart';
import 'package:restora_customer/widgets/app_state_view.dart';
import 'package:restora_customer/widgets/voucher_card.dart';

class VouchersScreen extends StatefulWidget {
  const VouchersScreen({super.key});

  @override
  State<VouchersScreen> createState() => _VouchersScreenState();
}

class _VouchersScreenState extends State<VouchersScreen> {
  final _service = VoucherService();

  List<CustomerVoucher> _vouchers = [];
  bool _loading = true;
  bool _includeExpired = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final vouchers = await _service.fetchVouchers(
        includeExpired: _includeExpired,
      );
      if (!mounted) return;
      setState(() {
        _vouchers = vouchers;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyAppError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final usable = _vouchers.where((v) => v.isUsable).toList();
    final unusable = _vouchers.where((v) => !v.isUsable).toList();

    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(
        title: Text(l10n.t('My vouchers', 'كوبوناتي')),
        actions: [
          IconButton(
            tooltip: _includeExpired
                ? l10n.t('Hide expired', 'إخفاء المنتهية')
                : l10n.t('Show expired', 'عرض المنتهية'),
            onPressed: () {
              setState(() => _includeExpired = !_includeExpired);
              _load();
            },
            icon: Icon(
              _includeExpired
                  ? Icons.history_toggle_off_rounded
                  : Icons.history_rounded,
            ),
          ),
        ],
      ),
      body: Builder(
        builder: (_) {
          if (_loading) {
            return const Center(child: CircularProgressIndicator());
          }
          final error = _error;
          if (error != null) {
            return isOfflineMessage(error)
                ? AppStateView.offline(onReload: _load)
                : AppStateView.error(message: error, onAction: _load);
          }
          if (_vouchers.isEmpty) {
            return AppStateView.empty(
              title: l10n.t('No vouchers yet', 'لا توجد كوبونات بعد'),
              message: l10n.t(
                'Offers you can use will appear here.',
                'العروض المتاحة لك ستظهر هنا.',
              ),
              icon: Icons.local_activity_outlined,
              imageAsset: AppImages.heroOrder,
            );
          }

          return RefreshIndicator(
            color: kPrimaryColor,
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                if (usable.isNotEmpty) ...[
                  _sectionLabel(
                    l10n.t(
                      'Ready to use (${usable.length})',
                      'جاهزة للاستخدام (${usable.length})',
                    ),
                  ),
                  for (final v in usable) ...[
                    VoucherCard(voucher: v),
                    const SizedBox(height: 12),
                  ],
                ],
                if (unusable.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _sectionLabel(
                    l10n.t(
                      'Unavailable (${unusable.length})',
                      'غير متاحة (${unusable.length})',
                    ),
                  ),
                  for (final v in unusable) ...[
                    VoucherCard(voucher: v),
                    const SizedBox(height: 12),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Text(
        text,
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 13,
          color: kTextSecondary,
        ),
      ),
    );
  }
}
