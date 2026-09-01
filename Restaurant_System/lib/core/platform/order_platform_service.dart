/// Server-side order operations via Supabase RPC (Phase 3 backend).
library;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/order_dao.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/sync/cloud_sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final orderPlatformServiceProvider = Provider<OrderPlatformService>((ref) {
  return OrderPlatformService(ref.watch(appDatabaseProvider));
});

class OrderPlatformService {
  OrderPlatformService(this._db);

  final AppDatabase _db;

  SupabaseClient? get _client {
    if (!AppConfig.isSupabaseConfigured) return null;
    return Supabase.instance.client;
  }

  /// Accept a pending customer-app order → confirmed (kitchen queue).
  Future<void> acceptOrder(String orderId, {int? preparationMinutes}) async {
    final client = _client;
    if (client?.auth.currentSession == null) {
      throw Exception('Sign in online to accept customer orders.');
    }

    await client!.rpc('restaurant_accept_order', params: {
      'p_order_id': orderId,
      'p_preparation_minutes': preparationMinutes,
    });

    await OrderDao(_db).updateOrderStatus(orderId, 'confirmed');

    final order = await OrderDao(_db).getOrderById(orderId);
    if (order != null) {
      await CloudSyncService(_db).pullKitchenOrders(order.restaurantId);
    }

    AppLogger.instance.info('Accepted customer order $orderId', tag: 'OrderPlatform');
  }

  /// Reject a pending customer-app order.
  Future<void> rejectOrder(String orderId, {String? reason}) async {
    final client = _client;
    if (client?.auth.currentSession == null) {
      throw Exception('Sign in online to reject customer orders.');
    }

    final rejectionReason = reason ?? 'Rejected by restaurant';

    await client!.rpc('restaurant_reject_order', params: {
      'p_order_id': orderId,
      'p_reason': rejectionReason,
    });

    await (_db.update(_db.orders)..where((o) => o.id.equals(orderId))).write(
      OrdersCompanion(
        status: const Value('rejected'),
        rejectionReason: Value(rejectionReason),
        rejectedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Kitchen / staff status change — uses Supabase RPC then mirrors to SQLite.
  Future<void> updateKitchenStatus(
    String orderId,
    String newStatus, {
    String? note,
  }) async {
    final client = _client;
    if (client == null || client.auth.currentSession == null) {
      throw Exception('Sign in online to update order status.');
    }

    try {
      await client.rpc('staff_update_order_status', params: {
        'p_order_id': orderId,
        'p_new_status': newStatus,
        'p_note': note,
      });
    } catch (e) {
      AppLogger.instance.warning(
        'staff_update_order_status RPC failed, trying direct update: $e',
        tag: 'OrderPlatform',
      );
      await client.from('orders').update({
        'status': newStatus,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', orderId);
    }

    await OrderDao(_db).updateOrderStatus(orderId, newStatus);
    await OrderDao(_db).markOrderSynced(orderId);

    AppLogger.instance.info(
      'Order $orderId → $newStatus',
      tag: 'OrderPlatform',
    );
  }
}
