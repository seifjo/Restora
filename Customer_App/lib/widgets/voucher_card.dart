/// Voucher card showing the limits a customer needs before checkout:
/// expiry date, minimum order value, and the discount cap.
library;

import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/voucher_service.dart';
import 'package:restora_customer/utils/format.dart';

String voucherDiscountLabel(CustomerVoucher v) {
  if (v.isPercentage) {
    final value = v.discountValue == v.discountValue.roundToDouble()
        ? v.discountValue.toStringAsFixed(0)
        : v.discountValue.toStringAsFixed(1);
    return '$value% OFF';
  }
  return '${formatMoney(v.discountValue)} OFF';
}

String voucherExpiryLabel(CustomerVoucher v, AppLocalizations l10n) {
  final expiry = v.expiresAt;
  if (expiry == null) return l10n.t('No expiry', 'بدون تاريخ انتهاء');
  if (v.isExpired) return l10n.t('Expired', 'منتهي');

  final days = v.daysUntilExpiry ?? 0;
  if (days == 0) return l10n.t('Expires today', 'ينتهي اليوم');
  if (days == 1) return l10n.t('Expires tomorrow', 'ينتهي غدًا');
  if (days <= 30) {
    return l10n.t('Expires in $days days', 'ينتهي بعد $days يوم');
  }
  return l10n.t(
    'Expires ${formatShortDate(expiry)}',
    'ينتهي ${formatShortDate(expiry)}',
  );
}

String formatShortDate(DateTime date) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final local = date.toLocal();
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

class VoucherCard extends StatelessWidget {
  const VoucherCard({super.key, required this.voucher, this.compact = false});

  final CustomerVoucher voucher;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final usable = voucher.isUsable;
    final accent = usable ? kPrimaryColor : kTextSecondary;

    return Opacity(
      opacity: usable ? 1 : 0.62,
      child: Container(
        decoration: BoxDecoration(
          color: kLightSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: usable
                ? kPrimaryColor.withValues(alpha: 0.35)
                : kBorderLight,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Discount stub, like the tear-off strip on a paper coupon.
            Container(
              width: 92,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
              color: accent.withValues(alpha: 0.10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.local_activity_rounded, size: 20, color: accent),
                  const SizedBox(height: 6),
                  Text(
                    voucherDiscountLabel(voucher),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                      height: 1.15,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            voucher.code,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                              letterSpacing: 0.5,
                              color: kTextPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          tooltip: l10n.t('Copy code', 'نسخ الكود'),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: voucher.code),
                            );
                            if (!context.mounted) return;
                            AppToast.success(
                              context,
                              l10n.t('Code copied', 'تم نسخ الكود'),
                            );
                          },
                          icon: const Icon(
                            Icons.copy_rounded,
                            size: 16,
                            color: kTextSecondary,
                          ),
                        ),
                      ],
                    ),
                    if (voucher.description != null &&
                        voucher.description!.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        voucher.description!,
                        maxLines: compact ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: kTextSecondary,
                          height: 1.3,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _Chip(
                          icon: Icons.event_busy_rounded,
                          label: voucherExpiryLabel(voucher, l10n),
                          danger: voucher.isExpired || voucher.isExpiringSoon,
                        ),
                        if (voucher.minOrderAmount > 0)
                          _Chip(
                            icon: Icons.shopping_basket_outlined,
                            label: l10n.t(
                              'Min order ${formatMoney(voucher.minOrderAmount)}',
                              'أقل طلب ${formatMoney(voucher.minOrderAmount)}',
                            ),
                          ),
                        if (voucher.maxDiscountAmount != null)
                          _Chip(
                            icon: Icons.trending_down_rounded,
                            label: l10n.t(
                              'Max discount ${formatMoney(voucher.maxDiscountAmount!)}',
                              'أقصى خصم ${formatMoney(voucher.maxDiscountAmount!)}',
                            ),
                          ),
                        if (voucher.usesLeftForCustomer != null)
                          _Chip(
                            icon: Icons.confirmation_number_outlined,
                            label: l10n.t(
                              '${voucher.usesLeftForCustomer} use(s) left',
                              'متبقي ${voucher.usesLeftForCustomer} استخدام',
                            ),
                          ),
                        _Chip(
                          icon: voucher.isPlatformWide
                              ? Icons.public_rounded
                              : Icons.storefront_rounded,
                          label: voucher.isPlatformWide
                              ? l10n.t('All restaurants', 'كل المطاعم')
                              : (voucher.restaurantName ??
                                  l10n.t('One restaurant', 'مطعم واحد')),
                        ),
                      ],
                    ),
                    if (!usable) ...[
                      const SizedBox(height: 8),
                      Text(
                        voucher.isExpired
                            ? l10n.t(
                                'This voucher has expired.',
                                'انتهت صلاحية هذا الكوبون.',
                              )
                            : voucher.isScheduled
                                ? l10n.t(
                                    'Not active yet.',
                                    'لم يبدأ بعد.',
                                  )
                                : l10n.t(
                                    'You have used this voucher already.',
                                    'لقد استخدمت هذا الكوبون بالفعل.',
                                  ),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.redAccent,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, this.danger = false});

  final IconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? Colors.deepOrange : kTextSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
