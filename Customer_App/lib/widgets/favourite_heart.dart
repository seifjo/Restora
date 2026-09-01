/// Heart toggle used on restaurant cards, dish tiles and detail headers.
library;

import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/services/favourites_service.dart';
import 'package:restora_customer/utils/app_errors.dart';

class FavouriteHeart extends StatefulWidget {
  const FavouriteHeart({
    super.key,
    this.restaurant,
    this.product,
    this.restaurantName = '',
    this.size = 20,
    this.onLightBackground = true,
  }) : assert(
          (restaurant == null) != (product == null),
          'Pass exactly one of restaurant or product',
        );

  final RestaurantSummary? restaurant;
  final ProductSummary? product;

  /// Shown in the confirmation toast when a dish is liked.
  final String restaurantName;

  final double size;

  /// Cards place the heart over photography, where a translucent dark plate
  /// reads better than the light one used on plain surfaces.
  final bool onLightBackground;

  @override
  State<FavouriteHeart> createState() => _FavouriteHeartState();
}

class _FavouriteHeartState extends State<FavouriteHeart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    lowerBound: 0.85,
    upperBound: 1.15,
  )..value = 1;

  bool _busy = false;

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);

    final favourites = context.read<FavouritesService>();
    final l10n = AppLocalizations.of(context);

    try {
      final bool nowFavourite;
      if (widget.restaurant != null) {
        nowFavourite = await favourites.toggleRestaurant(widget.restaurant!);
      } else {
        nowFavourite = await favourites.toggleProduct(
          widget.product!,
          restaurantName: widget.restaurantName,
        );
      }

      if (nowFavourite) {
        _pop
          ..value = 0.85
          ..forward();
      }
      if (!mounted) return;

      if (nowFavourite) {
        AppToast.success(
          context,
          l10n.t('Added to your liked list', 'تمت الإضافة لقائمة المفضلة'),
        );
      } else {
        AppToast.info(
          context,
          l10n.t('Removed from your liked list', 'تم الحذف من قائمة المفضلة'),
        );
      }
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyAppError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final favourites = context.watch<FavouritesService>();
    final isFavourite = widget.restaurant != null
        ? favourites.isRestaurantFavourite(widget.restaurant!.id)
        : favourites.isProductFavourite(widget.product!.id);

    final l10n = AppLocalizations.of(context);
    final plate = widget.onLightBackground
        ? kLightSurface.withValues(alpha: 0.92)
        : Colors.black.withValues(alpha: 0.35);
    final idleColor =
        widget.onLightBackground ? kTextSecondary : Colors.white;

    return Semantics(
      button: true,
      label: isFavourite
          ? l10n.t('Remove from liked', 'حذف من المفضلة')
          : l10n.t('Add to liked', 'إضافة للمفضلة'),
      child: Material(
        color: plate,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _toggle,
          child: Padding(
            padding: EdgeInsets.all(widget.size * 0.35),
            child: ScaleTransition(
              scale: _pop,
              child: Icon(
                isFavourite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: widget.size,
                color: isFavourite ? kPrimaryColor : idleColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
