/// Load and sync restaurant details from Supabase into local SQLite.
library;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RestaurantInfo {
  const RestaurantInfo({
    required this.id,
    required this.name,
    this.status = 'active',
    this.currency = 'USD',
    this.taxRate = 0,
    this.address,
    this.phone,
    this.email,
  });

  final String id;
  final String name;
  final String status;
  final String currency;
  final double taxRate;
  final String? address;
  final String? phone;
  final String? email;

  factory RestaurantInfo.fromMap(Map<String, dynamic> row) {
    return RestaurantInfo(
      id: row['id']?.toString() ?? '',
      name: row['name']?.toString() ?? 'Restaurant',
      status: row['status']?.toString() ?? 'active',
      currency: row['currency']?.toString() ?? 'USD',
      taxRate: (row['tax_rate'] as num?)?.toDouble() ?? 0,
      address: row['address']?.toString(),
      phone: row['phone']?.toString(),
      email: row['email']?.toString(),
    );
  }

  RestaurantInfo copyWith({
    String? name,
    String? currency,
    double? taxRate,
    String? address,
    String? phone,
    String? email,
  }) {
    return RestaurantInfo(
      id: id,
      name: name ?? this.name,
      status: status,
      currency: currency ?? this.currency,
      taxRate: taxRate ?? this.taxRate,
      address: address ?? this.address,
      phone: phone ?? this.phone,
      email: email ?? this.email,
    );
  }
}

class RestaurantService {
  RestaurantService(this._db);

  final AppDatabase _db;

  Future<RestaurantInfo?> fetchFromCloud(String restaurantId) async {
    if (!AppConfig.isSupabaseConfigured) return null;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return null;

    try {
      final row = await client
          .from('restaurants')
          .select()
          .eq('id', restaurantId)
          .maybeSingle();
      if (row == null) return null;
      return RestaurantInfo.fromMap(Map<String, dynamic>.from(row));
    } catch (e) {
      AppLogger.instance.warning(
        'Failed to fetch restaurant from cloud: $e',
        tag: 'RestaurantService',
      );
      return null;
    }
  }

  Future<RestaurantInfo?> fetchLocal(String restaurantId) async {
    final row = await (_db.select(_db.restaurants)
          ..where((r) => r.id.equals(restaurantId)))
        .getSingleOrNull();
    if (row == null) return null;
    return RestaurantInfo(
      id: row.id,
      name: row.name,
      status: row.status,
      currency: row.currency,
      taxRate: row.taxRate,
      address: row.address,
      phone: row.phone,
      email: row.email,
    );
  }

  Future<RestaurantInfo> syncToLocal(RestaurantInfo info) async {
    await _db.into(_db.restaurants).insertOnConflictUpdate(
          RestaurantsCompanion.insert(
            id: info.id,
            name: info.name,
            address: Value(info.address),
            phone: Value(info.phone),
            email: Value(info.email),
            currency: Value(info.currency),
            taxRate: Value(info.taxRate),
            status: Value(info.status),
            updatedAt: Value(DateTime.now()),
          ),
        );
    return info;
  }

  /// Persist restaurant profile locally and to Supabase when online.
  Future<RestaurantInfo> saveRestaurant(RestaurantInfo info) async {
    await syncToLocal(info);
    if (AppConfig.isSupabaseConfigured) {
      final client = Supabase.instance.client;
      if (client.auth.currentSession != null) {
        try {
          await client.from('restaurants').update({
            'name': info.name,
            'currency': info.currency,
            'tax_rate': info.taxRate,
            'address': info.address,
            'phone': info.phone,
            'email': info.email,
          }).eq('id', info.id);
        } catch (e) {
          AppLogger.instance.warning(
            'Failed to update restaurant in cloud: $e',
            tag: 'RestaurantService',
          );
        }
      }
    }
    return info;
  }

  /// Cloud first, then local cache.
  Future<RestaurantInfo?> resolve(String restaurantId) async {
    final cloud = await fetchFromCloud(restaurantId);
    if (cloud != null) return syncToLocal(cloud);
    return fetchLocal(restaurantId);
  }
}

final restaurantServiceProvider = Provider<RestaurantService>((ref) {
  return RestaurantService(ref.watch(appDatabaseProvider));
});

/// Current restaurant name/details — refreshed from Supabase when online.
final currentRestaurantProvider = FutureProvider<RestaurantInfo?>((ref) async {
  final auth = ref.watch(authStateProvider);
  if (auth is! Authenticated) return null;

  final service = ref.watch(restaurantServiceProvider);
  final fromAuth = auth.restaurantName;
  if (fromAuth != null && fromAuth.isNotEmpty) {
    final cloud = await service.fetchFromCloud(auth.restaurantId);
    if (cloud != null) return service.syncToLocal(cloud);
    return RestaurantInfo(id: auth.restaurantId, name: fromAuth);
  }
  return service.resolve(auth.restaurantId);
});
