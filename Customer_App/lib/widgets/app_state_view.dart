import 'package:flutter/material.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/utils/app_images.dart';

enum _StateKind { loading, empty, error, offline }

/// Friendly empty / error / loading states — never shows raw exceptions.
///
/// Wording that the caller does not supply is resolved from [AppLocalizations]
/// at build time rather than baked into the constructor, so these states
/// follow the app language.
class AppStateView extends StatelessWidget {
  const AppStateView.loading({super.key, this.message})
    : icon = Icons.hourglass_top_rounded,
      title = null,
      actionLabel = null,
      onAction = null,
      imageAsset = null,
      isError = false,
      _kind = _StateKind.loading;

  /// Empty lists. Defaults to the ordering illustration; pass [imageAsset] to
  /// pick different artwork, or `null` to fall back to the icon.
  const AppStateView.empty({
    super.key,
    required this.title,
    this.message = '',
    this.icon = Icons.inbox_outlined,
    this.imageAsset = AppImages.heroOrder,
    this.actionLabel,
    this.onAction,
  }) : isError = false,
       _kind = _StateKind.empty;

  const AppStateView.error({
    super.key,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.icon = Icons.cloud_off_outlined,
  }) : title = null,
       isError = true,
       imageAsset = AppImages.heroScooter,
       _kind = _StateKind.error;

  /// Shown when the device has no internet.
  const AppStateView.offline({super.key, required VoidCallback onReload})
    : icon = Icons.wifi_off_rounded,
      title = null,
      message = null,
      actionLabel = null,
      onAction = onReload,
      imageAsset = AppImages.heroScooter,
      isError = true,
      _kind = _StateKind.offline;

  final IconData icon;
  final String? title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? imageAsset;
  final bool isError;
  final _StateKind _kind;

  @override
  Widget build(BuildContext context) {
    final accent = isError ? Colors.redAccent : kPrimaryColor;
    final l10n = AppLocalizations.of(context);

    final title = switch (_kind) {
      _StateKind.error =>
        this.title ?? l10n.t('Something went wrong', 'حصلت مشكلة'),
      _StateKind.offline =>
        this.title ?? l10n.t('You are offline', 'أنت غير متصل بالإنترنت'),
      _ => this.title,
    };

    final message = switch (_kind) {
      _StateKind.loading => this.message ?? l10n.loading,
      _StateKind.offline =>
        this.message ??
            l10n.t(
              'We could not reach Restora. Check your Wi-Fi or mobile data, '
                  'then tap Reload.',
              'مش قادرين نوصل لريستورا. اتأكد من الواي فاي أو بيانات الموبايل، '
                  'وبعدين اضغط تحديث.',
            ),
      _ => this.message ?? '',
    };

    // Network failures get "Reload"; anything else gets "Try again".
    final actionLabel = switch (_kind) {
      _StateKind.offline => this.actionLabel ?? l10n.t('Reload', 'تحديث'),
      _StateKind.error => this.actionLabel ??
          ((this.message ?? '').contains('internet') ||
                  (this.message ?? '').contains('connection')
              ? l10n.t('Reload', 'تحديث')
              : l10n.t('Try again', 'حاول تاني')),
      _ => this.actionLabel,
    };

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (imageAsset != null)
              HeroIllustration(
                asset: imageAsset!,
                fallbackIcon: icon,
                accent: accent,
              )
            else
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 36, color: accent),
              ),
            const SizedBox(height: 22),
            if (title != null)
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: kTextPrimary,
                ),
              ),
            if (title != null) const SizedBox(height: 8),
            if (message.isNotEmpty)
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextSecondary, height: 1.45),
              ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 24),
              FilledButton(onPressed: onAction, child: Text(actionLabel)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Flat illustration on a soft rounded plate.
///
/// The bundled artwork sits on a white background, so it is drawn at full
/// opacity on a light surface — fading it into a dark background makes it
/// vanish. Degrades to an icon if the asset is missing.
class HeroIllustration extends StatelessWidget {
  const HeroIllustration({
    super.key,
    required this.asset,
    this.fallbackIcon = Icons.image_outlined,
    this.accent = kPrimaryColor,
    this.height = 170,
  });

  final String asset;
  final IconData fallbackIcon;
  final Color accent;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: kBorderLight),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.asset(
          asset,
          height: height,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(fallbackIcon, size: 36, color: accent),
          ),
        ),
      ),
    );
  }
}
