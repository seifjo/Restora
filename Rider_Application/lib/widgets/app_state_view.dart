import 'package:flutter/material.dart';
import 'package:restora_rider/utils/app_images.dart';

const _kAccent = Color(0xFF2DD4BF);

/// Friendly empty / error / loading states — never shows raw exceptions.
class AppStateView extends StatelessWidget {
  const AppStateView.loading({super.key, this.message = 'Loading…'})
      : icon = Icons.hourglass_top_rounded,
        title = null,
        actionLabel = null,
        onAction = null,
        imageAsset = null,
        isError = false;

  /// Empty lists. Defaults to the delivery illustration; pass [imageAsset] to
  /// pick different artwork, or `null` to fall back to the icon.
  const AppStateView.empty({
    super.key,
    required this.title,
    this.message = '',
    this.icon = Icons.inbox_outlined,
    this.imageAsset = AppImages.heroDelivery,
  }) : actionLabel = null,
       onAction = null,
       isError = false;

  AppStateView.error({
    super.key,
    required this.message,
    String? actionLabel,
    this.onAction,
    this.icon = Icons.cloud_off_outlined,
  }) : title = 'Something went wrong',
       isError = true,
       imageAsset = AppImages.heroScooter,
       actionLabel =
           actionLabel ??
           (message.contains('internet') || message.contains('connection')
               ? 'Reload'
               : 'Try again');

  /// Shown when the device has no internet.
  const AppStateView.offline({super.key, required VoidCallback onReload})
    : icon = Icons.wifi_off_rounded,
      title = 'You are offline',
      message =
          'We could not reach the server. Check your Wi-Fi or mobile '
          'data, then tap Reload.',
      actionLabel = 'Reload',
      onAction = onReload,
      imageAsset = AppImages.heroScooter,
      isError = true;

  final IconData icon;
  final String? title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? imageAsset;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final accent = isError ? Colors.orangeAccent : _kAccent;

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
                title!,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            if (title != null) const SizedBox(height: 8),
            if (message.isNotEmpty)
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, height: 1.45),
              ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _kAccent),
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Flat illustration on a white plate.
///
/// The bundled artwork sits on a white background, so it needs its own light
/// surface on this dark theme — fading it into the background makes it vanish.
/// Degrades to an icon if the asset is missing.
class HeroIllustration extends StatelessWidget {
  const HeroIllustration({
    super.key,
    required this.asset,
    this.fallbackIcon = Icons.image_outlined,
    this.accent = _kAccent,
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
