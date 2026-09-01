/// Resolve restaurant logo/cover from DB or Supabase Storage.
library;

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RestaurantBrandingService {
  SupabaseClient get _client => Supabase.instance.client;

  String get _storageBase {
    final url = dotenv.env['SUPABASE_URL'] ?? kFallbackUrl;
    return '$url/storage/v1/object/public/restaurant-assets';
  }

  Future<RestaurantSummary> enrich(RestaurantSummary restaurant) async {
    if (restaurant.logo != null && restaurant.coverImage != null) {
      return restaurant;
    }

    final resolved = await _resolveFromStorage(restaurant.id);
    return RestaurantSummary(
      id: restaurant.id,
      name: restaurant.name,
      description: restaurant.description,
      logo: restaurant.logo ?? resolved.logo,
      coverImage: restaurant.coverImage ?? resolved.cover,
      address: restaurant.address,
      deliveryFee: restaurant.deliveryFee,
      minimumOrder: restaurant.minimumOrder,
      averageRating: restaurant.averageRating,
      ratingCount: restaurant.ratingCount,
      isFeatured: restaurant.isFeatured,
      availabilityStatus: restaurant.availabilityStatus,
      updatedAt: restaurant.updatedAt,
    );
  }

  Future<List<RestaurantSummary>> enrichAll(List<RestaurantSummary> list) async {
    return Future.wait(list.map(enrich));
  }

  Future<({String? logo, String? cover})> _resolveFromStorage(
    String restaurantId,
  ) async {
    try {
      final rows = await withTimeout(
        _client.rpc('get_restaurant_branding_urls', params: {
          'p_restaurant_id': restaurantId,
        }),
      );
      if (rows is List && rows.isNotEmpty) {
        final map = Map<String, dynamic>.from(rows.first as Map);
        return (
          logo: map['logo_url'] as String?,
          cover: map['cover_url'] as String?,
        );
      }
    } catch (_) {}

    return _fallbackUrls(restaurantId);
  }

  ({String? logo, String? cover}) _fallbackUrls(String restaurantId) {
    final base = '$_storageBase/$restaurantId';
    return (logo: '$base/logo.png', cover: '$base/cover.jpg');
  }
}
