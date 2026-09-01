/// Restaurant commission settings for owner dashboard.
library;

import 'package:isis_market/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CommissionSettings {
  const CommissionSettings({
    required this.restaurantId,
    required this.driverCommissionRate,
    required this.restaurantCommissionRate,
    required this.platformFeeRate,
    required this.hasRestaurantOverride,
    required this.platformDefaultDriverRate,
  });

  factory CommissionSettings.fromJson(Map<String, dynamic> json) {
    return CommissionSettings(
      restaurantId: json['restaurant_id'] as String? ?? '',
      driverCommissionRate:
          (json['driver_commission_rate'] as num?)?.toDouble() ?? 80,
      restaurantCommissionRate:
          (json['restaurant_commission_rate'] as num?)?.toDouble() ?? 10,
      platformFeeRate: (json['platform_fee_rate'] as num?)?.toDouble() ?? 5,
      hasRestaurantOverride: json['has_restaurant_override'] as bool? ?? false,
      platformDefaultDriverRate:
          (json['platform_default_driver_rate'] as num?)?.toDouble() ?? 80,
    );
  }

  final String restaurantId;
  final double driverCommissionRate;
  final double restaurantCommissionRate;
  final double platformFeeRate;
  final bool hasRestaurantOverride;
  final double platformDefaultDriverRate;
}

class CommissionSettingsService {
  SupabaseClient? get _client =>
      AppConfig.isSupabaseConfigured ? Supabase.instance.client : null;

  Future<CommissionSettings?> fetch(String restaurantId) async {
    final client = _client;
    if (client == null) return null;
    final row = await client.rpc('get_owner_commission_settings', params: {
      'p_restaurant_id': restaurantId,
    });
    return CommissionSettings.fromJson(Map<String, dynamic>.from(row as Map));
  }

  Future<void> save({
    required String restaurantId,
    required double driverCommissionRate,
  }) async {
    final client = _client;
    if (client == null) return;
    await client.rpc('upsert_owner_commission_settings', params: {
      'p_restaurant_id': restaurantId,
      'p_driver_commission_rate': driverCommissionRate,
    });
  }
}
