/// Customer-facing delivery profile for a restaurant.
library;

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DeliveryProfile {
  const DeliveryProfile({
    required this.id,
    required this.name,
    this.description,
    this.logo,
    this.coverImage,
    this.deliveryFee = 0,
    this.minimumOrder = 0,
    this.availabilityStatus = 'open',
    this.isFeatured = false,
    this.deliveryRadiusKm,
  });

  factory DeliveryProfile.fromMap(Map<String, dynamic> row) {
    return DeliveryProfile(
      id: row['id'] as String,
      name: row['name'] as String? ?? '',
      description: row['description'] as String?,
      logo: row['logo'] as String?,
      coverImage: row['cover_image'] as String?,
      deliveryFee: (row['delivery_fee'] as num?)?.toDouble() ?? 0,
      minimumOrder: (row['minimum_order'] as num?)?.toDouble() ?? 0,
      availabilityStatus: row['availability_status'] as String? ?? 'open',
      isFeatured: row['is_featured'] as bool? ?? false,
      deliveryRadiusKm: (row['delivery_radius_km'] as num?)?.toDouble(),
    );
  }

  final String id;
  final String name;
  final String? description;
  final String? logo;
  final String? coverImage;
  final double deliveryFee;
  final double minimumOrder;
  final String availabilityStatus;
  final bool isFeatured;
  final double? deliveryRadiusKm;

  DeliveryProfile copyWith({
    String? description,
    String? logo,
    String? coverImage,
    double? deliveryFee,
    double? minimumOrder,
    String? availabilityStatus,
    bool? isFeatured,
    double? deliveryRadiusKm,
  }) {
    return DeliveryProfile(
      id: id,
      name: name,
      description: description ?? this.description,
      logo: logo ?? this.logo,
      coverImage: coverImage ?? this.coverImage,
      deliveryFee: deliveryFee ?? this.deliveryFee,
      minimumOrder: minimumOrder ?? this.minimumOrder,
      availabilityStatus: availabilityStatus ?? this.availabilityStatus,
      isFeatured: isFeatured ?? this.isFeatured,
      deliveryRadiusKm: deliveryRadiusKm ?? this.deliveryRadiusKm,
    );
  }

  Map<String, dynamic> toCloudUpdate() => {
        'description': description,
        'logo': logo,
        'cover_image': coverImage,
        'delivery_fee': deliveryFee,
        'minimum_order': minimumOrder,
        'availability_status': availabilityStatus,
        'is_featured': isFeatured,
        'delivery_radius_km': deliveryRadiusKm,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
}

class DeliveryProfileService {
  SupabaseClient? get _client =>
      AppConfig.isSupabaseConfigured ? Supabase.instance.client : null;

  Future<DeliveryProfile?> fetch(String restaurantId) async {
    final client = _client;
    if (client == null) return null;
    final row = await client
        .from('restaurants')
        .select()
        .eq('id', restaurantId)
        .maybeSingle();
    if (row == null) return null;
    var profile = DeliveryProfile.fromMap(Map<String, dynamic>.from(row));
    profile = await _enrichBranding(client, profile);
    return profile;
  }

  Future<DeliveryProfile> _enrichBranding(
    SupabaseClient client,
    DeliveryProfile profile,
  ) async {
    if (profile.logo != null && profile.coverImage != null) return profile;

    String? logo = profile.logo;
    String? cover = profile.coverImage;

    try {
      final rows = await client.rpc('get_restaurant_branding_urls', params: {
        'p_restaurant_id': profile.id,
      });
      if (rows is List && rows.isNotEmpty) {
        final map = Map<String, dynamic>.from(rows.first as Map);
        logo ??= map['logo_url'] as String?;
        cover ??= map['cover_url'] as String?;
      }
    } catch (_) {}

    final baseUrl = dotenv.env['SUPABASE_URL'] ?? AppConfig.supabaseUrl;
    final storageBase =
        '$baseUrl/storage/v1/object/public/restaurant-assets/${profile.id}';
    logo ??= '$storageBase/logo.png';
    cover ??= '$storageBase/cover.jpg';

    return profile.copyWith(logo: logo, coverImage: cover);
  }

  Future<void> save(DeliveryProfile profile) async {
    final client = _client;
    if (client == null) return;
    await client
        .from('restaurants')
        .update(profile.toCloudUpdate())
        .eq('id', profile.id);
  }

  /// After upload, persist branding URLs even when other fields were unchanged.
  Future<void> saveBranding({
    required String restaurantId,
    String? logo,
    String? coverImage,
  }) async {
    final client = _client;
    if (client == null) return;
    await client.from('restaurants').update({
      if (logo != null) 'logo': logo,
      if (coverImage != null) 'cover_image': coverImage,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', restaurantId);
  }
}
