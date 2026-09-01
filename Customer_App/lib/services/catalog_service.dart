/// Restaurant & product catalog from Supabase (public RLS).
library;

import 'package:restora_customer/config.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/services/restaurant_branding_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CatalogService {
  SupabaseClient get _client => Supabase.instance.client;
  final _branding = RestaurantBrandingService();

  Future<List<RestaurantSummary>> fetchRestaurants({String? query}) async {
    var q = _client
        .from('restaurants')
        .select()
        .eq('status', 'active')
        .order('is_featured', ascending: false)
        .order('name');

    final rows = await withTimeout(q);
    var list = (rows as List)
        .map((r) => RestaurantSummary.fromMap(Map<String, dynamic>.from(r)))
        .where((r) => r.isOpen)
        .toList();

    if (query != null && query.trim().isNotEmpty) {
      final qLower = query.toLowerCase();
      list = list
          .where((r) =>
              r.name.toLowerCase().contains(qLower) ||
              (r.description?.toLowerCase().contains(qLower) ?? false))
          .toList();
    }
    return _branding.enrichAll(list);
  }

  Future<RestaurantSummary?> fetchRestaurant(String id) async {
    final row = await withTimeout(
      _client.from('restaurants').select().eq('id', id).maybeSingle(),
    );
    if (row == null) return null;
    final restaurant =
        RestaurantSummary.fromMap(Map<String, dynamic>.from(row));
    return _branding.enrich(restaurant);
  }

  Future<List<CategorySummary>> fetchCategories(String restaurantId) async {
    final rows = await withTimeout(
      _client
          .from('categories')
          .select()
          .eq('restaurant_id', restaurantId)
          .eq('is_active', true)
          .order('sort_order'),
    );
    return (rows as List)
        .map((r) => CategorySummary.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<List<ProductSummary>> fetchProducts(String restaurantId) async {
    final rows = await withTimeout(
      _client
          .from('products')
          .select()
          .eq('restaurant_id', restaurantId)
          .eq('is_active', true)
          .eq('is_available', true)
          .order('sort_order'),
    );
    return (rows as List)
        .map((r) => ProductSummary.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<List<ProductOption>> fetchProductOptions(String productId) async {
    final rows = await withTimeout(
      _client
          .from('product_options')
          .select()
          .eq('product_id', productId)
          .eq('is_active', true)
          .order('sort_order'),
    );
    return (rows as List)
        .map((r) => ProductOption.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<List<RestaurantSummary>> fetchFeatured() async {
    final all = await fetchRestaurants();
    return all.where((r) => r.isFeatured).toList();
  }

  /// Cuisine and meal-time tags the backend derives from each restaurant's
  /// live menu, keyed by restaurant id. Powers the home category rail.
  Future<Map<String, Set<String>>> fetchDiscoveryTags() async {
    final result = await withTimeout(
      _client.rpc('get_restaurant_discovery_tags'),
    );
    final map = Map<String, dynamic>.from(result as Map);
    final tags = <String, Set<String>>{};
    for (final row in (map['restaurants'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(row as Map);
      final id = m['restaurant_id'] as String?;
      if (id == null) continue;
      tags[id] = ((m['tags'] as List?) ?? const [])
          .map((t) => t.toString())
          .toSet();
    }
    return tags;
  }

  /// Menu for one restaurant, including the genuinely most-ordered items so
  /// the detail screen can lead with them.
  Future<RestaurantStorefront> fetchStorefront(String restaurantId) async {
    final result = await withTimeout(
      _client.rpc('get_restaurant_storefront', params: {
        'p_restaurant_id': restaurantId,
      }),
    );
    return RestaurantStorefront.fromMap(
      Map<String, dynamic>.from(result as Map),
    );
  }
}

class RestaurantStorefront {
  const RestaurantStorefront({
    required this.restaurant,
    required this.categories,
    required this.products,
    required this.popular,
  });

  factory RestaurantStorefront.fromMap(Map<String, dynamic> m) {
    List<T> parse<T>(String key, T Function(Map<String, dynamic>) build) {
      return ((m[key] as List?) ?? const [])
          .map((r) => build(Map<String, dynamic>.from(r as Map)))
          .toList();
    }

    return RestaurantStorefront(
      restaurant: RestaurantSummary.fromMap(
        Map<String, dynamic>.from(m['restaurant'] as Map),
      ),
      categories: parse('categories', CategorySummary.fromMap),
      products: parse('products', ProductSummary.fromMap),
      popular: parse('popular', PopularProduct.fromMap),
    );
  }

  final RestaurantSummary restaurant;
  final List<CategorySummary> categories;
  final List<ProductSummary> products;
  final List<PopularProduct> popular;

  RestaurantStorefront withRestaurant(RestaurantSummary value) {
    return RestaurantStorefront(
      restaurant: value,
      categories: categories,
      products: products,
      popular: popular,
    );
  }

  /// Only worth surfacing a "most ordered" rail once there is real history.
  List<PopularProduct> get orderedPopular =>
      popular.where((p) => p.unitsSold > 0).toList();
}

class PopularProduct {
  const PopularProduct({
    required this.product,
    required this.orderCount,
    required this.unitsSold,
  });

  factory PopularProduct.fromMap(Map<String, dynamic> m) {
    return PopularProduct(
      product: ProductSummary.fromMap(m),
      orderCount: (m['order_count'] as num?)?.toInt() ?? 0,
      unitsSold: (m['units_sold'] as num?)?.toInt() ?? 0,
    );
  }

  final ProductSummary product;
  final int orderCount;
  final int unitsSold;
}
