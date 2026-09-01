import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/screens/addresses_screen.dart';
import 'package:restora_customer/screens/cart_screen.dart';
import 'package:restora_customer/screens/favourites_screen.dart';
import 'package:restora_customer/screens/restaurant_detail_screen.dart';
import 'package:restora_customer/services/address_service.dart';
import 'package:restora_customer/services/cart_service.dart';
import 'package:restora_customer/services/catalog_service.dart';
import 'package:restora_customer/services/favourites_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/utils/app_images.dart';
import 'package:restora_customer/widgets/app_state_view.dart';
import 'package:restora_customer/widgets/favourite_heart.dart';
import 'package:restora_customer/widgets/restaurant_cards.dart';
import 'package:restora_customer/widgets/visual_widgets.dart';

enum _HomeFilter { all, topRated, offers, rating4, fastDelivery }

/// Values match the tag keys returned by `get_restaurant_discovery_tags`.
///
/// [nameHints] are only used as a fallback for restaurants the tag RPC has no
/// entry for, so a well-named place such as "Burger King" still appears under
/// Burgers even if its menu has not been tagged yet.
enum _FoodCategory {
  all(null, []),
  pizza('pizza', ['pizza', 'بيتزا']),
  burgers('burgers', ['burger', 'برجر', 'برغر']),
  desserts('desserts', ['dessert', 'sweet', 'cake', 'bakery', 'حلو', 'كيك']),
  grills('grills', ['grill', 'bbq', 'kebab', 'shawarma', 'مشاو', 'كباب']),
  drinks('drinks', ['coffee', 'cafe', 'juice', 'tea', 'قهوة', 'عصير', 'شاي']),
  breakfast('breakfast', ['breakfast', 'فطار', 'إفطار', 'فول']),
  lunch('lunch', ['lunch', 'غداء']),
  dinner('dinner', ['dinner', 'عشاء']);

  const _FoodCategory(this.tag, this.nameHints);

  final String? tag;
  final List<String> nameHints;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _catalog = CatalogService();
  final _addressService = AddressService();
  final _search = TextEditingController();

  List<RestaurantSummary> _all = [];
  CustomerAddress? _defaultAddress;

  /// restaurant id -> cuisine/meal tags derived from that restaurant's menu.
  Map<String, Set<String>> _tags = {};

  bool _loading = true;
  String? _error;
  _HomeFilter _filter = _HomeFilter.all;
  _FoodCategory _category = _FoodCategory.all;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<FavouritesService>().load();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _catalog.fetchRestaurants(),
        _addressService.fetchAddresses(),
      ]);
      if (!mounted) return;
      final addresses = results[1] as List<CustomerAddress>;
      setState(() {
        _all = results[0] as List<RestaurantSummary>;
        _defaultAddress = addresses.where((a) => a.isDefault).firstOrNull ??
            addresses.firstOrNull;
        _loading = false;
      });

      // Tags only drive an optional filter rail, so a failure here must not
      // take down the whole feed.
      try {
        final tags = await _catalog.fetchDiscoveryTags();
        if (!mounted) return;
        setState(() => _tags = tags);
      } catch (_) {}
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyAppError(e);
      });
    }
  }

  List<RestaurantSummary> get _filtered {
    var list = [..._all];
    final q = _search.text.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where((r) =>
              r.name.toLowerCase().contains(q) ||
              (r.description?.toLowerCase().contains(q) ?? false))
          .toList();
    }
    final tag = _category.tag;
    if (tag != null) {
      // Tags are derived from each restaurant's real menu. A restaurant with
      // no tags at all is one the RPC could not classify (or the RPC has not
      // loaded), so fall back to matching its name instead of hiding it.
      list = list.where((r) {
        final tags = _tags[r.id];
        if (tags != null && tags.isNotEmpty) return tags.contains(tag);
        final name = r.name.toLowerCase();
        return _category.nameHints.any(name.contains);
      }).toList();
    }
    switch (_filter) {
      case _HomeFilter.topRated:
        list.sort((a, b) => b.averageRating.compareTo(a.averageRating));
      case _HomeFilter.offers:
        list = list.where((r) => r.isFeatured || r.deliveryFee == 0).toList();
      case _HomeFilter.rating4:
        list = list.where((r) => r.averageRating >= 4).toList();
      case _HomeFilter.fastDelivery:
        list.sort((a, b) => a.deliveryFee.compareTo(b.deliveryFee));
      case _HomeFilter.all:
        break;
    }
    return list;
  }

  List<RestaurantSummary> get _topRated {
    final sorted = [..._all]
      ..sort((a, b) => b.averageRating.compareTo(a.averageRating));
    return sorted.take(6).toList();
  }

  void _openRestaurant(RestaurantSummary r) {
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (_, a, __) => RestaurantDetailScreen(restaurant: r),
        transitionsBuilder: (_, a, __, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 280),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartService>();

    return Scaffold(
      backgroundColor: kLightScaffold,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          color: kPrimaryColor,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _buildHeader(cart)),
              if (_loading)
                const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                SliverFillRemaining(
                  child: isOfflineMessage(_error!)
                      ? AppStateView.offline(onReload: _load)
                      : AppStateView.error(
                          message: _error!,
                          onAction: _load,
                        ),
                )
              else ...[
                if (_topRated.isNotEmpty) _buildTopRatedSection(),
                SliverToBoxAdapter(child: _buildCategories()),
                SliverToBoxAdapter(child: _buildFilters()),
                _buildFeed(),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(CartService cart) {
    final l10n = AppLocalizations.of(context);
    final favourites = context.watch<FavouritesService>();
    final locationLabel =
        _defaultAddress?.label ?? l10n.t('Add address', 'أضف عنوان');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const AddressesScreen()),
                    );
                    _load();
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.t('Deliver to', 'التوصيل إلى'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: kTextSecondary,
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            locationLabel,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: kTextPrimary,
                            ),
                          ),
                          const Icon(Icons.keyboard_arrow_down_rounded,
                              color: kTextPrimary),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    tooltip: l10n.t('Liked', 'المفضلة'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const FavouritesScreen(),
                        ),
                      );
                    },
                    icon: Icon(
                      favourites.isEmpty
                          ? Icons.favorite_border_rounded
                          : Icons.favorite_rounded,
                      color: favourites.isEmpty ? null : kPrimaryColor,
                    ),
                  ),
                  if (favourites.count > 0)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: kPrimaryColor,
                          shape: BoxShape.circle,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 18,
                          minHeight: 18,
                        ),
                        child: Text(
                          '${favourites.count}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const CartScreen()),
                      );
                    },
                    icon: const Icon(Icons.shopping_bag_outlined),
                  ),
                  if (cart.itemCount > 0)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: kAccentOrange,
                          shape: BoxShape.circle,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 18,
                          minHeight: 18,
                        ),
                        child: Text(
                          '${cart.itemCount}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: l10n.t(
                'Search restaurants, cuisines…',
                'ابحث عن مطاعم أو أنواع أكل…',
              ),
              prefixIcon: const Icon(Icons.search_rounded, color: kTextSecondary),
              suffixIcon: _search.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _search.clear();
                        setState(() {});
                      },
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopRatedSection() {
    final l10n = AppLocalizations.of(context);
    return SliverToBoxAdapter(
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(16, 16, 0, 16),
        decoration: const BoxDecoration(
          color: kLightCream,
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.t('Top rated restaurants', 'أعلى المطاعم تقييمًا'),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: kTextPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.t(
                "Here's what everyone loves near you",
                'دي المطاعم اللي الكل بيحبها جانبك',
              ),
              style: const TextStyle(color: kTextSecondary, fontSize: 13),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 96,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _topRated.length,
                itemBuilder: (_, i) => TopRatedRestaurantCard(
                  restaurant: _topRated[i],
                  onTap: () => _openRestaurant(_topRated[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategories() {
    final l10n = AppLocalizations.of(context);

    // Cuisines first, then meal times, matching how people actually browse.
    final items = <(_FoodCategory, String, String)>[
      (_FoodCategory.all, l10n.t('All', 'الكل'), '🍽️'),
      (_FoodCategory.pizza, l10n.t('Pizza', 'بيتزا'), '🍕'),
      (_FoodCategory.burgers, l10n.t('Burgers', 'برجر'), '🍔'),
      (_FoodCategory.desserts, l10n.t('Desserts', 'حلويات'), '🍰'),
      (_FoodCategory.grills, l10n.t('Grills', 'مشاوي'), '🥩'),
      (_FoodCategory.drinks, l10n.t('Drinks', 'مشروبات'), '☕'),
      (_FoodCategory.breakfast, l10n.t('Breakfast', 'فطار'), '🍳'),
      (_FoodCategory.lunch, l10n.t('Lunch', 'غداء'), '🍛'),
      (_FoodCategory.dinner, l10n.t('Dinner', 'عشاء'), '🌙'),
    ];

    final selectedLabel = items
        .firstWhere((i) => i.$1 == _category, orElse: () => items.first)
        .$2;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _category == _FoodCategory.all
                      ? l10n.t('All restaurants', 'كل المطاعم')
                      : selectedLabel,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: kTextPrimary,
                  ),
                ),
              ),
              if (_category != _FoodCategory.all)
                TextButton(
                  onPressed: () =>
                      setState(() => _category = _FoodCategory.all),
                  child: Text(l10n.t('Clear', 'مسح')),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 82,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 4),
              itemBuilder: (_, i) {
                final (cat, label, emoji) = items[i];
                return EmojiCategoryChip(
                  emoji: emoji,
                  label: label,
                  selected: _category == cat,
                  onTap: () => setState(() => _category = cat),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters() {
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        children: [
          HomeFilterChip(
            label: l10n.t('Top rated', 'الأعلى تقييمًا'),
            selected: _filter == _HomeFilter.topRated,
            onTap: () => setState(() {
              _filter = _filter == _HomeFilter.topRated
                  ? _HomeFilter.all
                  : _HomeFilter.topRated;
            }),
          ),
          HomeFilterChip(
            label: l10n.t('Offers', 'عروض'),
            selected: _filter == _HomeFilter.offers,
            onTap: () => setState(() {
              _filter = _filter == _HomeFilter.offers
                  ? _HomeFilter.all
                  : _HomeFilter.offers;
            }),
          ),
          HomeFilterChip(
            label: l10n.t('Rating 4.0+', 'تقييم 4.0+'),
            selected: _filter == _HomeFilter.rating4,
            onTap: () => setState(() {
              _filter = _filter == _HomeFilter.rating4
                  ? _HomeFilter.all
                  : _HomeFilter.rating4;
            }),
          ),
          HomeFilterChip(
            label: l10n.t('Fast delivery', 'توصيل سريع'),
            selected: _filter == _HomeFilter.fastDelivery,
            icon: Icons.bolt_rounded,
            onTap: () => setState(() {
              _filter = _filter == _HomeFilter.fastDelivery
                  ? _HomeFilter.all
                  : _HomeFilter.fastDelivery;
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildFeed() {
    final l10n = AppLocalizations.of(context);
    final list = _filtered;
    if (list.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: AppStateView.empty(
          title: l10n.t('No restaurants found', 'لا توجد مطاعم'),
          message: l10n.t(
            'Try a different filter or search.',
            'جرّب فلتر أو بحث مختلف.',
          ),
          icon: Icons.search_off_rounded,
          imageAsset: AppImages.heroDelivery,
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (_, i) => Stack(
            children: [
              FeedRestaurantCard(
                restaurant: list[i],
                onTap: () => _openRestaurant(list[i]),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: FavouriteHeart(
                  restaurant: list[i],
                  onLightBackground: false,
                ),
              ),
            ],
          ),
          childCount: list.length,
        ),
      ),
    );
  }
}

extension _FirstOrNull<E> on Iterable<E> {
  E? get firstOrNull {
    final it = iterator;
    if (it.moveNext()) return it.current;
    return null;
  }
}
