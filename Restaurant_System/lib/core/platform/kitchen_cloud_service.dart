/// Fetch kitchen orders directly from Supabase (staff session) and sync to SQLite.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/sync/cloud_sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final kitchenCloudServiceProvider = Provider<KitchenCloudService>((ref) {
  return KitchenCloudService(ref.watch(appDatabaseProvider));
});

class KitchenSyncResult {
  const KitchenSyncResult({
    required this.fetched,
    required this.error,
  });

  final int fetched;
  final String? error;

  bool get ok => error == null;
}

class KitchenCloudService {
  KitchenCloudService(this._db);

  final AppDatabase _db;

  /// Returns kitchen pipeline orders from Supabase for the signed-in staff user.
  Future<List<Map<String, dynamic>>> fetchCloudKitchenOrders(
    String restaurantId,
  ) async {
    if (!AppConfig.isSupabaseConfigured) return [];
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return [];
    return _fetchFromCloud(client, restaurantId);
  }

  /// Pulls cloud orders and upserts into local SQLite.
  Future<KitchenSyncResult> syncKitchenOrders(String restaurantId) async {
    if (!AppConfig.isSupabaseConfigured) {
      return const KitchenSyncResult(fetched: 0, error: 'Offline');
    }

    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) {
      return const KitchenSyncResult(
        fetched: 0,
        error: 'Not signed in to Supabase',
      );
    }

    List<Map<String, dynamic>> rows;
    try {
      rows = await _fetchFromCloud(client, restaurantId);
    } catch (e) {
      AppLogger.instance.warning(
        'Kitchen cloud fetch failed: $e',
        tag: 'KitchenCloud',
      );
      return KitchenSyncResult(fetched: 0, error: '$e');
    }

    if (rows.isNotEmpty) {
      try {
        await CloudSyncService(_db).pullKitchenOrders(restaurantId);
      } catch (e) {
        AppLogger.instance.warning(
          'Kitchen SQLite upsert failed: $e',
          tag: 'KitchenCloud',
        );
      }
    }

    return KitchenSyncResult(fetched: rows.length, error: null);
  }

  Future<List<Map<String, dynamic>>> _fetchFromCloud(
    SupabaseClient client,
    String restaurantId,
  ) async {
    try {
      final rpc = await client.rpc('get_restaurant_kitchen_orders');
      final list = (rpc as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
      AppLogger.instance.info(
        'Kitchen RPC returned ${list.length} orders',
        tag: 'KitchenCloud',
      );
      if (list.isNotEmpty) return list;
    } catch (e) {
      AppLogger.instance.warning(
        'get_restaurant_kitchen_orders RPC failed: $e',
        tag: 'KitchenCloud',
      );
    }

    final direct = await client
        .from('orders')
        .select()
        .eq('restaurant_id', restaurantId)
        .inFilter('status', ['pending', 'confirmed', 'preparing', 'ready'])
        .order('created_at');
    final list = (direct as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
    AppLogger.instance.info(
      'Kitchen direct query returned ${list.length} orders',
      tag: 'KitchenCloud',
    );
    return list;
  }
}

/// Maps a Supabase order row to a Drift [Order] for KDS display.
Order orderFromCloudRow(Map<String, dynamic> row) {
  DateTime parseDate(dynamic v) =>
      DateTime.tryParse(v?.toString() ?? '') ?? DateTime.now();

  return Order(
    id: row['id']?.toString() ?? '',
    restaurantId: row['restaurant_id']?.toString() ?? '',
    branchId: row['branch_id']?.toString(),
    deviceId: row['device_id']?.toString(),
    cashierId: row['cashier_id']?.toString(),
    shiftId: row['shift_id']?.toString(),
    orderNumber: (row['order_number'] as num?)?.toInt() ?? 0,
    orderType: row['order_type']?.toString() ?? 'takeaway',
    tableId: row['table_id']?.toString(),
    riderId: row['rider_id']?.toString(),
    customerId: row['customer_id']?.toString(),
    orderSource: row['order_source']?.toString() ?? 'customer_app',
    customerName: row['customer_name']?.toString(),
    customerPhone: row['customer_phone']?.toString(),
    deliveryAddress: row['delivery_address']?.toString(),
    notes: row['notes']?.toString(),
    subtotal: (row['subtotal'] as num?)?.toDouble() ?? 0,
    discountAmount: (row['discount_amount'] as num?)?.toDouble() ?? 0,
    discountPercent: (row['discount_percent'] as num?)?.toDouble(),
    discountReason: row['discount_reason']?.toString(),
    taxAmount: (row['tax_amount'] as num?)?.toDouble() ?? 0,
    deliveryFee: (row['delivery_fee'] as num?)?.toDouble() ?? 0,
    couponDiscount: (row['coupon_discount'] as num?)?.toDouble() ?? 0,
    couponCode: row['coupon_code']?.toString(),
    total: (row['total'] as num?)?.toDouble() ?? 0,
    status: row['status']?.toString() ?? 'pending',
    cancellationReason: row['cancellation_reason']?.toString(),
    rejectionReason: row['rejection_reason']?.toString(),
    cancelledBy: row['cancelled_by']?.toString(),
    rejectedAt: row['rejected_at'] != null ? parseDate(row['rejected_at']) : null,
    assignedAt: row['assigned_at'] != null ? parseDate(row['assigned_at']) : null,
    pickedUpAt: row['picked_up_at'] != null ? parseDate(row['picked_up_at']) : null,
    deliveredAt: row['delivered_at'] != null ? parseDate(row['delivered_at']) : null,
    syncStatus: row['sync_status']?.toString() ?? 'synced',
    createdAt: parseDate(row['created_at']),
    updatedAt: parseDate(row['updated_at']),
    completedAt:
        row['completed_at'] != null ? parseDate(row['completed_at']) : null,
    cancelledAt:
        row['cancelled_at'] != null ? parseDate(row['cancelled_at']) : null,
  );
}
