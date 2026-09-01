import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/screens/cart_screen.dart';
import 'package:restora_customer/screens/product_detail_screen.dart';
import 'package:restora_customer/services/cart_service.dart';
import 'package:restora_customer/services/catalog_service.dart';
import 'package:restora_customer/services/restaurant_branding_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/utils/format.dart';
import 'package:restora_customer/widgets/app_state_view.dart';
import 'package:restora_customer/utils/storage_urls.dart';
import 'package:restora_customer/widgets/favourite_heart.dart';
import 'package:restora_customer/widgets/restaurant_cards.dart';
import 'package:restora_customer/widgets/visual_widgets.dart';

class RestaurantDetailScreen extends StatefulWidget {
  const RestaurantDetailScreen({super.key, required this.restaurant});

  final RestaurantSummary restaurant;

  @override
  State<RestaurantDetailScreen> createState() => _RestaurantDetailScreenState();
}

class _RestaurantDetailScreenState extends State<RestaurantDetailScreen> {
  final _catalog = CatalogService();
  final _branding = RestaurantBrandingService();
  late Future<RestaurantStorefront> _future;

  /// Null means "Most ordered" is showing; otherwise a category is selected.
  String? _selectedCategoryId;

  @override
  void initState() {
    super.initState();
    _future = _loadStorefront();
  }

  void _load() {
    setState(() {
      _future = _loadStorefront();
    });
  }

  /// The storefront RPC returns the raw restaurant columns, while the listing
  /// screens pass their rows through branding resolution first. Without the
  /// same step here the header falls back to a plain gradient even though the
  /// restaurant card on the previous screen showed a real cover photo.
  Future<RestaurantStorefront> _loadStorefront() async {
    final data = await _catalog.fetchStorefront(widget.restaurant.id);
    final incoming = widget.restaurant;
    final merged = data.restaurant.withBranding(
      logo: data.restaurant.logo ?? incoming.logo,
      coverImage: data.restaurant.coverImage ?? incoming.coverImage,
    );
    return data.withRestaurant(await _branding.enrich(merged));
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartService>();
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: kLightScaffold,
      // Visible from any restaurant, including one the cart's items did not
      // come from, so a part-filled cart is never lost while browsing.
      bottomNavigationBar: cart.isEmpty ? null : _CartBar(cart: cart),
      body: FutureBuilder<RestaurantStorefront>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            final message = friendlyAppError(snap.error!);
            return isOfflineMessage(message)
                ? AppStateView.offline(onReload: _load)
                : AppStateView.error(message: message, onAction: _load);
          }

          final data = snap.data!;
          final restaurant = data.restaurant;
          final popular = data.orderedPopular;

          final byCategory = <String, List<ProductSummary>>{};
          for (final p in data.products) {
            byCategory.putIfAbsent(p.categoryId, () => []).add(p);
          }
          // Only offer categories that actually have items to show.
          final categories = data.categories
              .where((c) => (byCategory[c.id] ?? const []).isNotEmpty)
              .toList();

          return CustomScrollView(
            slivers: [
              _header(restaurant),
              _infoBar(restaurant, l10n),
              if (categories.isEmpty && data.products.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: AppStateView.empty(
                    title: l10n.noItems,
                    message: l10n.t(
                      'This restaurant has not published a menu yet.',
                      'هذا المطعم لم ينشر قائمة طعام بعد.',
                    ),
                    icon: Icons.restaurant_menu_rounded,
                  ),
                )
              else ...[
                // Main items lead the page, so the first thing a customer
                // sees is what people actually order here.
                if (popular.isNotEmpty) _popularSection(popular, restaurant, cart, l10n),
                if (categories.isNotEmpty)
                  _categoryRail(categories, popular.isNotEmpty, l10n),
                ..._menuSlivers(
                  categories: categories,
                  byCategory: byCategory,
                  allProducts: data.products,
                  restaurant: restaurant,
                  cart: cart,
                ),
              ],
              const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------------

  Widget _header(RestaurantSummary restaurant) {
    final coverUrl = cacheBustedUrl(
      restaurant.coverImage,
      updatedAt: restaurant.updatedAt,
    );
    final logoUrl = cacheBustedUrl(
      restaurant.logo,
      updatedAt: restaurant.updatedAt,
    );

    return SliverAppBar(
      expandedHeight: 220,
      pinned: true,
      backgroundColor: kLightScaffold,
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12, top: 4, bottom: 4),
          child: FavouriteHeart(
            restaurant: restaurant,
            onLightBackground: false,
            size: 22,
          ),
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (coverUrl.isNotEmpty)
              Image.network(
                coverUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _coverFallback(),
              )
            else
              _coverFallback(),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.05),
                    Colors.black.withValues(alpha: 0.60),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 16,
              bottom: 16,
              right: 16,
              child: Row(
                children: [
                  LetterAvatar(
                    label: restaurant.name,
                    size: 56,
                    radius: 14,
                    imageUrl: logoUrl.isEmpty ? null : logoUrl,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          restaurant.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            shadows: [
                              Shadow(blurRadius: 8, color: Colors.black45),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        RatingBadge(
                          rating: restaurant.averageRating,
                          count: restaurant.ratingCount,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoBar(RestaurantSummary restaurant, AppLocalizations l10n) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (restaurant.description != null &&
                restaurant.description!.isNotEmpty) ...[
              Text(
                restaurant.description!,
                style: const TextStyle(color: kTextSecondary, height: 1.35),
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: kLightSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kBorderLight),
              ),
              child: Row(
                children: [
                  _infoCell(
                    icon: Icons.delivery_dining_rounded,
                    label: l10n.deliveryFee,
                    value: restaurant.deliveryFee == 0
                        ? l10n.t('Free', 'مجاني')
                        : formatMoney(restaurant.deliveryFee),
                  ),
                  _infoDivider(),
                  _infoCell(
                    icon: Icons.shopping_basket_outlined,
                    label: l10n.minOrder,
                    value: formatMoney(restaurant.minimumOrder),
                  ),
                  _infoDivider(),
                  _infoCell(
                    icon: Icons.schedule_rounded,
                    label: l10n.t('Delivery', 'التوصيل'),
                    value: deliveryEtaLabel(restaurant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoCell({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, size: 18, color: kPrimaryColor),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: kTextPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: kTextSecondary),
          ),
        ],
      ),
    );
  }

  Widget _infoDivider() => Container(
        width: 1,
        height: 36,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: kBorderLight,
      );

  // ---------------------------------------------------------------------------
  // Main items
  // ---------------------------------------------------------------------------

  Widget _popularSection(
    List<PopularProduct> popular,
    RestaurantSummary restaurant,
    CartService cart,
    AppLocalizations l10n,
  ) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
              child: Row(
                children: [
                  const Icon(Icons.local_fire_department_rounded,
                      size: 20, color: kAccentOrange),
                  const SizedBox(width: 6),
                  Text(
                    l10n.t('Main items', 'الأطباق الرئيسية'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: kTextPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                l10n.t(
                  'The most ordered dishes here',
                  'أكثر الأطباق طلبًا في هذا المطعم',
                ),
                style: const TextStyle(fontSize: 12.5, color: kTextSecondary),
              ),
            ),
            SizedBox(
              height: 214,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: popular.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) => _PopularCard(
                  popular: popular[i],
                  restaurantName: restaurant.name,
                  onTap: () => _openProduct(
                    context,
                    cart,
                    restaurant,
                    popular[i].product,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Sticky category selector; tapping a category filters the menu below.
  Widget _categoryRail(
    List<CategorySummary> categories,
    bool hasPopular,
    AppLocalizations l10n,
  ) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(0, hasPopular ? 22 : 14, 0, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                l10n.t('Full menu', 'القائمة الكاملة'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: kTextPrimary,
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  HomeFilterChip(
                    label: l10n.t('All', 'الكل'),
                    selected: _selectedCategoryId == null,
                    onTap: () => setState(() => _selectedCategoryId = null),
                  ),
                  for (final c in categories)
                    HomeFilterChip(
                      label: c.name,
                      selected: _selectedCategoryId == c.id,
                      onTap: () => setState(() => _selectedCategoryId = c.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _menuSlivers({
    required List<CategorySummary> categories,
    required Map<String, List<ProductSummary>> byCategory,
    required List<ProductSummary> allProducts,
    required RestaurantSummary restaurant,
    required CartService cart,
  }) {
    // No categories at all: fall back to a flat product list.
    if (categories.isEmpty) {
      return [
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _ProductTile(
                product: allProducts[i],
                restaurantName: restaurant.name,
                onTap: () =>
                    _openProduct(context, cart, restaurant, allProducts[i]),
              ),
            ),
            childCount: allProducts.length,
          ),
        ),
      ];
    }

    final visible = _selectedCategoryId == null
        ? categories
        : categories.where((c) => c.id == _selectedCategoryId).toList();

    final slivers = <Widget>[];
    for (final cat in visible) {
      final items = byCategory[cat.id] ?? const <ProductSummary>[];
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    cat.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: kTextPrimary,
                    ),
                  ),
                ),
                Text(
                  '${items.length}',
                  style: const TextStyle(fontSize: 12.5, color: kTextSecondary),
                ),
              ],
            ),
          ),
        ),
      );
      slivers.add(
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _ProductTile(
                product: items[i],
                restaurantName: restaurant.name,
                onTap: () => _openProduct(context, cart, restaurant, items[i]),
              ),
            ),
            childCount: items.length,
          ),
        ),
      );
    }
    return slivers;
  }

  Widget _coverFallback() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            kPrimaryColor.withValues(alpha: 0.35),
            kPrimaryColor.withValues(alpha: 0.75),
          ],
        ),
      ),
      child: Center(
        child: RestaurantLogo(restaurant: widget.restaurant, size: 72),
      ),
    );
  }

  Future<void> _openProduct(
    BuildContext context,
    CartService cart,
    RestaurantSummary restaurant,
    ProductSummary p,
  ) async {
    try {
      cart.setRestaurant(restaurant);
    } catch (_) {}
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProductDetailScreen(
          restaurant: restaurant,
          product: p,
        ),
      ),
    );
  }
}

/// Tall card used in the horizontal "Main items" rail.
class _PopularCard extends StatelessWidget {
  const _PopularCard({
    required this.popular,
    required this.restaurantName,
    required this.onTap,
  });

  final PopularProduct popular;
  final String restaurantName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final product = popular.product;
    final imageUrl = cacheBustedProductUrl(product.imageUrl);

    return SizedBox(
      width: 168,
      child: Container(
        decoration: BoxDecoration(
          color: kLightSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kBorderLight),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  SizedBox(
                    height: 108,
                    width: double.infinity,
                    child: imageUrl.isNotEmpty
                        ? Image.network(
                            imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => LetterAvatar(
                              label: product.name,
                              size: 108,
                              radius: 0,
                            ),
                          )
                        : LetterAvatar(
                            label: product.name,
                            size: 108,
                            radius: 0,
                          ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: FavouriteHeart(
                      product: product,
                      restaurantName: restaurantName,
                      size: 18,
                      onLightBackground: false,
                    ),
                  ),
                ],
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          height: 1.25,
                          color: kTextPrimary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        l10n.t(
                          'Ordered ${popular.orderCount}x',
                          'اتطلب ${popular.orderCount} مرة',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: kTextSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        formatMoney(product.effectivePrice),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: kPrimaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Persistent summary of the current cart, shown above the system nav bar.
class _CartBar extends StatelessWidget {
  const _CartBar({required this.cart});

  final CartService cart;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final count = cart.itemCount;

    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Material(
        color: kPrimaryColor,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const CartScreen()),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.shopping_bag_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        count == 1
                            ? l10n.t('1 item in cart', 'عنصر واحد في السلة')
                            : l10n.t(
                                '$count items in cart',
                                '$count عناصر في السلة',
                              ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                      if (cart.restaurantName != null)
                        Text(
                          cart.restaurantName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  formatMoney(cart.subtotal),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.restaurantName,
    required this.onTap,
  });

  final ProductSummary product;
  final String restaurantName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final imageUrl = cacheBustedProductUrl(product.imageUrl);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kLightSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorderLight),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 68,
                  height: 68,
                  child: imageUrl.isNotEmpty
                      ? Image.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => LetterAvatar(
                            label: product.name,
                            size: 68,
                            radius: 0,
                          ),
                        )
                      : LetterAvatar(
                          label: product.name,
                          size: 68,
                          radius: 0,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        color: kTextPrimary,
                      ),
                    ),
                    if (product.description != null &&
                        product.description!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        product.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: kTextSecondary,
                          height: 1.3,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      formatMoney(product.effectivePrice),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: kPrimaryColor,
                      ),
                    ),
                  ],
                ),
              ),
              FavouriteHeart(
                product: product,
                restaurantName: restaurantName,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
