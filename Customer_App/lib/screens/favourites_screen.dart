/// The "Liked" list behind the heart icon in the home header.
library;

import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/screens/product_detail_screen.dart';
import 'package:restora_customer/screens/restaurant_detail_screen.dart';
import 'package:restora_customer/services/catalog_service.dart';
import 'package:restora_customer/services/favourites_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/utils/app_images.dart';
import 'package:restora_customer/utils/format.dart';
import 'package:restora_customer/utils/storage_urls.dart';
import 'package:restora_customer/widgets/app_state_view.dart';
import 'package:restora_customer/widgets/favourite_heart.dart';
import 'package:restora_customer/widgets/restaurant_cards.dart';
import 'package:restora_customer/widgets/visual_widgets.dart';

class FavouritesScreen extends StatefulWidget {
  const FavouritesScreen({super.key});

  @override
  State<FavouritesScreen> createState() => _FavouritesScreenState();
}

class _FavouritesScreenState extends State<FavouritesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _catalog = CatalogService();

  @override
  void initState() {
    super.initState();
    // Always refresh on open so a like made on another device shows up.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<FavouritesService>().load(force: true);
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _openRestaurant(RestaurantSummary restaurant) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RestaurantDetailScreen(restaurant: restaurant),
      ),
    );
  }

  /// A liked dish only carries its restaurant id, so fetch the restaurant
  /// before opening the product screen that needs the full object.
  Future<void> _openProduct(FavouriteProduct favourite) async {
    final l10n = AppLocalizations.of(context);
    try {
      final restaurant = await _catalog.fetchRestaurant(favourite.restaurantId);
      if (!mounted) return;
      if (restaurant == null) {
        AppToast.error(
          context,
          l10n.t(
            'This restaurant is no longer available',
            'هذا المطعم غير متاح حاليًا',
          ),
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ProductDetailScreen(
            restaurant: restaurant,
            product: favourite.product,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyAppError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final favourites = context.watch<FavouritesService>();

    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(
        title: Text(l10n.t('Liked', 'المفضلة')),
        bottom: TabBar(
          controller: _tabs,
          labelColor: kPrimaryColor,
          unselectedLabelColor: kTextSecondary,
          indicatorColor: kPrimaryColor,
          tabs: [
            Tab(
              text: '${l10n.t('Restaurants', 'المطاعم')} '
                  '(${favourites.restaurants.length})',
            ),
            Tab(
              text: '${l10n.t('Dishes', 'الأطباق')} '
                  '(${favourites.products.length})',
            ),
          ],
        ),
      ),
      body: Builder(
        builder: (_) {
          if (favourites.loading && !favourites.loaded) {
            return const Center(child: CircularProgressIndicator());
          }
          final error = favourites.error;
          if (error != null && !favourites.loaded) {
            return isOfflineMessage(friendlyAppError(error))
                ? AppStateView.offline(
                    onReload: () => favourites.load(force: true),
                  )
                : AppStateView.error(
                    message: friendlyAppError(error),
                    onAction: () => favourites.load(force: true),
                  );
          }
          return TabBarView(
            controller: _tabs,
            children: [
              _restaurantsTab(favourites, l10n),
              _productsTab(favourites, l10n),
            ],
          );
        },
      ),
    );
  }

  Widget _restaurantsTab(FavouritesService favourites, AppLocalizations l10n) {
    if (favourites.restaurants.isEmpty) {
      return AppStateView.empty(
        title: l10n.t('No liked restaurants yet', 'لا توجد مطاعم مفضلة بعد'),
        message: l10n.t(
          'Tap the heart on any restaurant to save it here.',
          'اضغط على القلب في أي مطعم لحفظه هنا.',
        ),
        icon: Icons.favorite_border_rounded,
        imageAsset: AppImages.heroDelivery,
      );
    }
    return RefreshIndicator(
      color: kPrimaryColor,
      onRefresh: () => favourites.load(force: true),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        itemCount: favourites.restaurants.length,
        itemBuilder: (_, i) {
          final restaurant = favourites.restaurants[i];
          return Stack(
            children: [
              FeedRestaurantCard(
                restaurant: restaurant,
                onTap: () => _openRestaurant(restaurant),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: FavouriteHeart(
                  restaurant: restaurant,
                  onLightBackground: false,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _productsTab(FavouritesService favourites, AppLocalizations l10n) {
    if (favourites.products.isEmpty) {
      return AppStateView.empty(
        title: l10n.t('No liked dishes yet', 'لا توجد أطباق مفضلة بعد'),
        message: l10n.t(
          'Tap the heart on any dish to save it here.',
          'اضغط على القلب في أي طبق لحفظه هنا.',
        ),
        icon: Icons.favorite_border_rounded,
        imageAsset: AppImages.heroOrder,
      );
    }
    return RefreshIndicator(
      color: kPrimaryColor,
      onRefresh: () => favourites.load(force: true),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        itemCount: favourites.products.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) =>
            _LikedDishTile(favourite: favourites.products[i], onTap: _openProduct),
      ),
    );
  }
}

class _LikedDishTile extends StatelessWidget {
  const _LikedDishTile({required this.favourite, required this.onTap});

  final FavouriteProduct favourite;
  final Future<void> Function(FavouriteProduct) onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final product = favourite.product;
    final imageUrl = cacheBustedProductUrl(product.imageUrl);

    return Container(
      decoration: BoxDecoration(
        color: kLightSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kBorderLight),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => onTap(favourite),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 68,
                  height: 68,
                  child: imageUrl.isNotEmpty
                      ? Image.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              LetterAvatar(label: product.name, size: 68, radius: 0),
                        )
                      : LetterAvatar(label: product.name, size: 68, radius: 0),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: kTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      favourite.restaurantName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: kTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          formatMoney(product.effectivePrice),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: kPrimaryColor,
                          ),
                        ),
                        if (!product.isAvailable) ...[
                          const SizedBox(width: 8),
                          Text(
                            l10n.t('Unavailable', 'غير متاح'),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.redAccent,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              FavouriteHeart(
                product: product,
                restaurantName: favourite.restaurantName,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
