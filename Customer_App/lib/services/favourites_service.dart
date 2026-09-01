/// The customer's "Liked" list — favourite restaurants and dishes.
library;

import 'package:flutter/foundation.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FavouriteProduct {
  const FavouriteProduct({
    required this.product,
    required this.restaurantId,
    required this.restaurantName,
  });

  final ProductSummary product;
  final String restaurantId;
  final String restaurantName;
}

/// Kept app-wide so a heart tapped on one screen updates every other screen
/// showing the same restaurant or dish.
class FavouritesService extends ChangeNotifier {
  SupabaseClient get _client => Supabase.instance.client;

  final Set<String> _restaurantIds = {};
  final Set<String> _productIds = {};

  List<RestaurantSummary> _restaurants = [];
  List<FavouriteProduct> _products = [];
  bool _loading = false;
  bool _loaded = false;
  String? _error;

  Set<String> get restaurantIds => _restaurantIds;
  Set<String> get productIds => _productIds;
  List<RestaurantSummary> get restaurants => _restaurants;
  List<FavouriteProduct> get products => _products;
  bool get loading => _loading;
  bool get loaded => _loaded;
  String? get error => _error;
  int get count => _restaurants.length + _products.length;
  bool get isEmpty => count == 0;

  bool isRestaurantFavourite(String id) => _restaurantIds.contains(id);
  bool isProductFavourite(String id) => _productIds.contains(id);

  /// Drops cached state on sign-out so the next customer starts clean.
  void clear() {
    _restaurantIds.clear();
    _productIds.clear();
    _restaurants = [];
    _products = [];
    _loaded = false;
    _error = null;
    notifyListeners();
  }

  Future<void> load({bool force = false}) async {
    if (_loading) return;
    if (_loaded && !force) return;
    if (_client.auth.currentUser == null) {
      _loaded = true;
      notifyListeners();
      return;
    }

    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final result = await withTimeout(
        _client.rpc('list_customer_favourites'),
      );
      final map = Map<String, dynamic>.from(result as Map);

      final restaurants = <RestaurantSummary>[];
      for (final row in (map['restaurants'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(row as Map);
        // The RPC keys the restaurant by restaurant_id; the shared model
        // expects `id`.
        m['id'] = m['restaurant_id'];
        restaurants.add(RestaurantSummary.fromMap(m));
      }

      final products = <FavouriteProduct>[];
      for (final row in (map['products'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(row as Map);
        m['id'] = m['product_id'];
        // Liked dishes are listed outside a category context.
        m['category_id'] = m['category_id'] ?? '';
        products.add(
          FavouriteProduct(
            product: ProductSummary.fromMap(m),
            restaurantId: m['restaurant_id'] as String? ?? '',
            restaurantName: m['restaurant_name'] as String? ?? '',
          ),
        );
      }

      _restaurants = restaurants;
      _products = products;
      _restaurantIds
        ..clear()
        ..addAll(restaurants.map((r) => r.id));
      _productIds
        ..clear()
        ..addAll(products.map((p) => p.product.id));
      _loaded = true;
    } catch (e) {
      _error = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Flips the heart optimistically, then reconciles with the server. Returns
  /// the resulting state so callers can show the right confirmation.
  Future<bool> toggleRestaurant(RestaurantSummary restaurant) async {
    final wasFavourite = _restaurantIds.contains(restaurant.id);
    _applyRestaurant(restaurant, !wasFavourite);

    try {
      final result = await withTimeout(
        _client.rpc('toggle_customer_favourite', params: {
          'p_restaurant_id': restaurant.id,
        }),
      );
      final isFavourite =
          Map<String, dynamic>.from(result as Map)['is_favourite'] as bool? ??
              !wasFavourite;
      if (isFavourite != !wasFavourite) _applyRestaurant(restaurant, isFavourite);
      return isFavourite;
    } catch (_) {
      _applyRestaurant(restaurant, wasFavourite);
      rethrow;
    }
  }

  Future<bool> toggleProduct(
    ProductSummary product, {
    String restaurantName = '',
  }) async {
    final wasFavourite = _productIds.contains(product.id);
    _applyProduct(product, !wasFavourite, restaurantName);

    try {
      final result = await withTimeout(
        _client.rpc('toggle_customer_favourite', params: {
          'p_product_id': product.id,
        }),
      );
      final isFavourite =
          Map<String, dynamic>.from(result as Map)['is_favourite'] as bool? ??
              !wasFavourite;
      if (isFavourite != !wasFavourite) {
        _applyProduct(product, isFavourite, restaurantName);
      }
      return isFavourite;
    } catch (_) {
      _applyProduct(product, wasFavourite, restaurantName);
      rethrow;
    }
  }

  void _applyRestaurant(RestaurantSummary restaurant, bool isFavourite) {
    if (isFavourite) {
      _restaurantIds.add(restaurant.id);
      if (!_restaurants.any((r) => r.id == restaurant.id)) {
        _restaurants = [restaurant, ..._restaurants];
      }
    } else {
      _restaurantIds.remove(restaurant.id);
      _restaurants =
          _restaurants.where((r) => r.id != restaurant.id).toList();
    }
    notifyListeners();
  }

  void _applyProduct(
    ProductSummary product,
    bool isFavourite,
    String restaurantName,
  ) {
    if (isFavourite) {
      _productIds.add(product.id);
      if (!_products.any((p) => p.product.id == product.id)) {
        _products = [
          FavouriteProduct(
            product: product,
            restaurantId: product.restaurantId,
            restaurantName: restaurantName,
          ),
          ..._products,
        ];
      }
    } else {
      _productIds.remove(product.id);
      _products =
          _products.where((p) => p.product.id != product.id).toList();
    }
    notifyListeners();
  }
}
