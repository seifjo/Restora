/// ISIS MARKET — Push local catalog and completed orders to Supabase.
library;

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/activity_log_dao.dart';
import 'package:isis_market/core/database/daos/order_dao.dart';
import 'package:isis_market/core/database/daos/product_dao.dart';
import 'package:isis_market/core/database/daos/rider_dao.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class CloudSyncService {
  CloudSyncService(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool isUuid(String value) => _uuidPattern.hasMatch(value);

  /// Stable UUID for local IDs that are not already UUIDs (seeded categories/tables).
  static String toCloudUuid(String id) {
    if (isUuid(id)) return id.toLowerCase();
    return _uuid.v5(Namespace.url.value, id);
  }

  Future<void> syncCatalog(String restaurantId) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) {
      AppLogger.instance.warning(
        'Skip catalog sync — no Supabase session',
        tag: 'CloudSync',
      );
      return;
    }

    final productDao = ProductDao(_db);
    final categories =
        await productDao.getCategoriesForManagement(restaurantId);
    final products = await productDao.getProductsForManagement(restaurantId);
    final tables = await productDao.getAllTables(restaurantId);

    if (categories.isNotEmpty) {
      await client.from('categories').upsert(
        categories
            .map((c) => {
                  'id': toCloudUuid(c.id),
                  'restaurant_id': restaurantId,
                  'name': c.name,
                  'description': c.description,
                  'image_url': c.imageUrl,
                  'color': c.color,
                  'sort_order': c.sortOrder,
                  'is_active': c.isActive,
                })
            .toList(),
      );
    }

    if (products.isNotEmpty) {
      await client.from('products').upsert(
        products
            .map((p) => {
                  'id': toCloudUuid(p.id),
                  'restaurant_id': restaurantId,
                  'category_id': toCloudUuid(p.categoryId),
                  'name': p.name,
                  'description': p.description,
                  'sku': p.sku,
                  'price': p.price,
                  'cost': p.cost,
                  'image_url': p.imageUrl,
                  'tax_rate': p.taxRate,
                  'tax_inclusive': p.taxInclusive,
                  'is_active': p.isActive,
                  'is_available': p.isAvailable,
                  'track_inventory': p.trackInventory,
                  'stock_quantity': p.stockQuantity,
                  'sort_order': p.sortOrder,
                  'version': p.version,
                })
            .toList(),
      );
    }

    if (tables.isNotEmpty) {
      await client.from('restaurant_tables').upsert(
        tables
            .map((t) => {
                  'id': toCloudUuid(t.id),
                  'restaurant_id': restaurantId,
                  'name': t.name,
                  'capacity': t.capacity,
                  'section': t.section,
                  'status': t.status,
                  'sort_order': t.sortOrder,
                  'is_active': t.isActive,
                })
            .toList(),
      );
    }

    AppLogger.instance.info(
      'Catalog synced to Supabase '
      '(${categories.length} categories, ${products.length} products, '
      '${tables.length} tables)',
      tag: 'CloudSync',
    );
  }

  /// Pull restaurant table statuses from Supabase into local SQLite.
  Future<void> pullTables(String restaurantId) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;

    try {
      final rows = await client
          .from('restaurant_tables')
          .select()
          .eq('restaurant_id', restaurantId);
      final list = (rows as List).cast<dynamic>();
      if (list.isEmpty) return;

      for (final raw in list) {
        final r = Map<String, dynamic>.from(raw as Map);
        final id = r['id']?.toString();
        if (id == null) continue;
        final localId = await _resolveLocalTableId(restaurantId, id, r);
        await _db.into(_db.restaurantTables).insertOnConflictUpdate(
              RestaurantTablesCompanion.insert(
                id: localId,
                restaurantId: restaurantId,
                name: r['name'] as String? ?? 'Table',
                capacity: Value((r['capacity'] as num?)?.toInt() ?? 4),
                section: Value(r['section'] as String?),
                status: Value(r['status'] as String? ?? 'available'),
                sortOrder: Value((r['sort_order'] as num?)?.toInt() ?? 0),
                isActive: Value(r['is_active'] as bool? ?? true),
                updatedAt: Value(DateTime.now()),
              ),
            );
      }
    } catch (e) {
      AppLogger.instance.warning('pullTables failed: $e', tag: 'CloudSync');
    }
  }

  Future<String> _resolveLocalTableId(
    String restaurantId,
    String cloudId,
    Map<String, dynamic> row,
  ) async {
    final byId = await (_db.select(_db.restaurantTables)
          ..where((t) => t.id.equals(cloudId)))
        .getSingleOrNull();
    if (byId != null) return byId.id;

    final name = row['name'] as String?;
    if (name != null) {
      final byName = await (_db.select(_db.restaurantTables)
            ..where((t) =>
                t.restaurantId.equals(restaurantId) & t.name.equals(name)))
          .getSingleOrNull();
      if (byName != null) return byName.id;
    }
    return cloudId;
  }

  /// Push a single table's status to Supabase (after occupy/free).
  Future<void> pushTableStatus({
    required String restaurantId,
    required String tableId,
    required String status,
  }) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;
    try {
      final table = await (_db.select(_db.restaurantTables)
            ..where((t) => t.id.equals(tableId)))
          .getSingleOrNull();
      if (table == null) return;
      await client.from('restaurant_tables').upsert({
        'id': toCloudUuid(table.id),
        'restaurant_id': restaurantId,
        'name': table.name,
        'capacity': table.capacity,
        'section': table.section,
        'status': status,
        'sort_order': table.sortOrder,
        'is_active': table.isActive,
      });
    } catch (e) {
      AppLogger.instance.warning('pushTableStatus failed: $e', tag: 'CloudSync');
    }
  }

  /// Permanently delete a product in Supabase (falls back to disable if FK blocks).
  Future<void> deleteProductRemote(String productId) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;
    final id = toCloudUuid(productId);
    try {
      try {
        await client
            .from('order_items')
            .update({'product_id': null}).eq('product_id', id);
      } catch (_) {}
      await client.from('products').delete().eq('id', id);
    } catch (e) {
      AppLogger.instance.warning(
        'Hard delete product in cloud failed, disabling: $e',
        tag: 'CloudSync',
      );
      try {
        await client.from('products').update({
          'is_active': false,
          'is_available': false,
        }).eq('id', id);
      } catch (_) {}
    }
  }

  Future<void> syncCompletedOrder({
    required Order order,
    required List<OrderItem> items,
    required Payment payment,
  }) async {
    if (!AppConfig.isSupabaseConfigured) {
      AppLogger.instance.info(
        'Order ${order.orderNumber} saved locally only (Supabase not configured)',
        tag: 'CloudSync',
      );
      return;
    }

    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) {
      throw Exception(
        'Not signed in to Supabase. Sign in online so the order can sync.',
      );
    }

    try {
      await syncCatalog(order.restaurantId);
    } catch (e) {
      AppLogger.instance.warning(
        'Catalog sync before order failed (continuing): $e',
        tag: 'CloudSync',
      );
    }

    final cashierId = order.cashierId != null
        ? await _resolveCloudCashierId(order.cashierId!)
        : client.auth.currentSession?.user.id;
    final tableId = order.tableId;

    final orderPayload = <String, dynamic>{
      'id': order.id,
      'restaurant_id': order.restaurantId,
      'branch_id': order.branchId,
      'device_id': order.deviceId != null ? toCloudUuid(order.deviceId!) : null,
      'cashier_id': cashierId,
      'shift_id': order.shiftId,
      'order_number': order.orderNumber,
      'order_type': order.orderType,
      'table_id': tableId == null ? null : toCloudUuid(tableId),
      'rider_id': order.riderId,
      'customer_id': order.customerId,
      'order_source': order.orderSource,
      'customer_name': order.customerName,
      'customer_phone': order.customerPhone,
      'delivery_address': order.deliveryAddress,
      'notes': order.notes,
      'subtotal': order.subtotal,
      'discount_amount': order.discountAmount,
      'discount_percent': order.discountPercent,
      'discount_reason': order.discountReason,
      'tax_amount': order.taxAmount,
      'delivery_fee': order.deliveryFee,
      'coupon_discount': order.couponDiscount,
      'coupon_code': order.couponCode,
      'total': order.total,
      'status': order.status,
      'assigned_at': order.assignedAt?.toUtc().toIso8601String(),
      'picked_up_at': order.pickedUpAt?.toUtc().toIso8601String(),
      'delivered_at': order.deliveredAt?.toUtc().toIso8601String(),
      'sync_status': 'synced',
      'created_at': order.createdAt.toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    try {
      await client.from('orders').upsert(orderPayload);
    } catch (e) {
      AppLogger.instance.warning(
        'Order upsert with table failed, retrying without table: $e',
        tag: 'CloudSync',
      );
      await client.from('orders').upsert({
        ...orderPayload,
        'table_id': null,
      });
    }

    if (items.isNotEmpty) {
      await client.from('order_items').upsert(
        items
            .map((item) => {
                  'id': item.id,
                  'order_id': order.id,
                  'product_id': toCloudUuid(item.productId),
                  'product_name': item.productName,
                  'unit_price': item.unitPrice,
                  'quantity': item.quantity,
                  'total_price': item.totalPrice,
                  'modifiers': _decodeModifiers(item.modifiers),
                  'modifier_total': item.modifierTotal,
                  'notes': item.notes,
                  'status': item.status,
                  'created_at': item.createdAt.toUtc().toIso8601String(),
                })
            .toList(),
      );
    }

    await client.from('payments').upsert({
      'id': payment.id,
      'order_id': payment.orderId,
      'shift_id': payment.shiftId,
      'cashier_id': cashierId,
      'method': payment.method,
      'amount': payment.amount,
      'change': payment.change,
      'reference': payment.reference,
      'status': payment.status,
      'sync_status': 'synced',
      'created_at': payment.createdAt.toUtc().toIso8601String(),
    });

    final orderDao = OrderDao(_db);
    await orderDao.markOrderSynced(order.id);

    AppLogger.instance.info(
      'Order #${order.orderNumber} synced to Supabase',
      tag: 'CloudSync',
    );
  }

  /// Push only status/timestamps after kitchen updates.
  Future<void> syncOrderStatus(Order order) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;

    await client.from('orders').update({
      'status': order.status,
      'rider_id': order.riderId,
      'assigned_at': order.assignedAt?.toUtc().toIso8601String(),
      'picked_up_at': order.pickedUpAt?.toUtc().toIso8601String(),
      'delivered_at': order.deliveredAt?.toUtc().toIso8601String(),
      'sync_status': 'synced',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'completed_at': order.completedAt?.toUtc().toIso8601String(),
    }).eq('id', order.id);

    await OrderDao(_db).markOrderSynced(order.id);
  }

  Future<void> syncRiderRegistration(Rider rider) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    await client.from('riders').upsert({
      'id': rider.id,
      'name': rider.name,
      'restaurant_id': rider.restaurantId,
      'status': rider.status,
      'is_online': rider.isOnline,
      'online_at': rider.onlineAt?.toUtc().toIso8601String(),
      'phone': rider.phone,
      'device_id': rider.deviceId,
      'created_at': rider.createdAt.toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'assigned_at': rider.assignedAt?.toUtc().toIso8601String(),
    });
  }

  Future<void> syncRiderAssignment({
    required String riderId,
    required String restaurantId,
  }) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;
    await client.from('riders').update({
      'restaurant_id': restaurantId,
      'status': 'ACTIVE',
      'assigned_at': DateTime.now().toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', riderId);
  }

  Future<void> syncRiderStatus({
    required String riderId,
    required String status,
    String? restaurantId,
  }) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;
    final patch = <String, dynamic>{
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (restaurantId != null) {
      patch['restaurant_id'] = restaurantId;
    }
    if (status == 'UNASSIGNED') {
      patch['restaurant_id'] = null;
      patch['assigned_at'] = null;
    }
    await client.from('riders').update(patch).eq('id', riderId);
  }

  /// Ensures [cashierId] exists in cloud `profiles`. Falls back to session user.
  Future<String> _resolveCloudCashierId(String cashierId) async {
    final client = Supabase.instance.client;
    final sessionUserId = client.auth.currentSession?.user.id;

    Future<bool> exists(String id) async {
      final row = await client
          .from('profiles')
          .select('id')
          .eq('id', id)
          .maybeSingle();
      return row != null;
    }

    if (await exists(cashierId)) return cashierId;

    // Try push local profile row (only works if id exists in auth.users).
    final local = await (_db.select(_db.profiles)
          ..where((p) => p.id.equals(cashierId)))
        .getSingleOrNull();
    if (local != null) {
      try {
        await client.from('profiles').upsert({
          'id': local.id,
          'restaurant_id': local.restaurantId,
          'branch_id': local.branchId,
          'email': local.email,
          'display_name': local.displayName,
          'phone': local.phone,
          'role': local.role,
          'status': local.status,
        });
        if (await exists(cashierId)) return cashierId;
      } catch (e) {
        AppLogger.instance.warning(
          'Could not upsert cashier profile $cashierId: $e',
          tag: 'CloudSync',
        );
      }
    }

    if (sessionUserId != null && sessionUserId != cashierId) {
      AppLogger.instance.warning(
        'Remapping cashier_id $cashierId → session user $sessionUserId for cloud sync',
        tag: 'CloudSync',
      );
      if (await exists(sessionUserId)) return sessionUserId;
    }

    if (sessionUserId != null) return sessionUserId;
    return cashierId;
  }

  Future<void> pullRiderById(String riderId) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    final row = await client
        .from('riders')
        .select()
        .eq('id', riderId)
        .maybeSingle();
    if (row == null) return;
    await RiderDao(_db).upsertRider(
      RidersCompanion(
        id: Value(row['id'] as String),
        name: Value(row['name'] as String),
        restaurantId: Value(row['restaurant_id'] as String?),
        status: Value(row['status'] as String? ?? 'UNASSIGNED'),
        isOnline: Value(row['is_online'] as bool? ?? false),
        onlineAt: Value(row['online_at'] != null
            ? DateTime.parse(row['online_at'] as String)
            : null),
        phone: Value(row['phone'] as String?),
        deviceId: Value(row['device_id'] as String?),
        assignedAt: Value(row['assigned_at'] != null
            ? DateTime.parse(row['assigned_at'] as String)
            : null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> syncRiderOnline({
    required String riderId,
    required bool online,
  }) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    await client.from('riders').update({
      'is_online': online,
      'online_at': online ? DateTime.now().toUtc().toIso8601String() : null,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', riderId);
  }

  /// Pull ready/out_for_delivery delivery orders for a restaurant.
  Future<void> pullDeliveryOrders(String restaurantId) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;

    final rows = await client
        .from('orders')
        .select()
        .eq('restaurant_id', restaurantId)
        .eq('order_type', 'delivery')
        .inFilter('status', ['ready', 'out_for_delivery', 'delivered']);

    final dao = OrderDao(_db);
    await _db.customStatement('PRAGMA foreign_keys = OFF');
    try {
      for (final row in rows as List) {
        final map = Map<String, dynamic>.from(row as Map);
        await dao.upsertOrderFromCloud(
          _companionFromCloudRow(map, restaurantId),
        );
      }
    } finally {
      await _db.customStatement('PRAGMA foreign_keys = ON');
    }
  }

  Future<void> syncPendingOrders() async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;

    final dao = OrderDao(_db);
    final pending = await dao.getUnsyncedOrders();
    for (final order in pending) {
      try {
        final items = await dao.getOrderItems(order.id);
        final payment = await dao.getPaymentForOrder(order.id);
        if (payment != null) {
          await syncCompletedOrder(
            order: order,
            items: items,
            payment: payment,
          );
        } else {
          await syncOrderStatus(order);
        }
      } catch (e) {
        AppLogger.instance.warning(
          'Pending order #${order.orderNumber} sync failed: $e',
          tag: 'CloudSync',
        );
      }
    }
  }

  Future<void> syncActivityLogs() async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;

    final dao = ActivityLogDao(_db);
    final logs = await dao.getUnsyncedLogs();
    if (logs.isEmpty) return;

    try {
      await client.from('activity_logs').upsert(
        logs
            .map((l) => {
                  'id': l.id,
                  'restaurant_id': l.restaurantId,
                  'user_id': client.auth.currentSession?.user.id ?? l.userId,
                  'device_id': toCloudUuid(l.deviceId),
                  'action': l.action,
                  'entity_type': l.entityType,
                  'entity_id': l.entityId,
                  'description': l.description,
                  'shift_id': l.shiftId,
                  'created_at': l.createdAt.toUtc().toIso8601String(),
                })
            .toList(),
      );
      for (final log in logs) {
        await dao.markLogSynced(log.id);
      }
    } catch (e) {
      AppLogger.instance.warning(
        'Activity log cloud sync skipped: $e',
        tag: 'CloudSync',
      );
    }
  }

  /// Pull kitchen-active orders from Supabase into local SQLite.
  Future<void> pullKitchenOrders(String restaurantId) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;

    await _ensureRestaurantExists(restaurantId, client);

    List<dynamic> list;
    try {
      final rows = await client.rpc('get_restaurant_kitchen_orders');
      list = (rows as List).cast<dynamic>();
      AppLogger.instance.info(
        'Pulled ${list.length} kitchen orders via RPC',
        tag: 'CloudSync',
      );
    } catch (e) {
      AppLogger.instance.warning(
        'Kitchen orders RPC failed, falling back to direct query: $e',
        tag: 'CloudSync',
      );
      try {
        final rows = await client
            .from('orders')
            .select()
            .eq('restaurant_id', restaurantId)
            .inFilter('status', ['pending', 'confirmed', 'preparing', 'ready']);
        list = (rows as List).cast<dynamic>();
      } catch (e2) {
        AppLogger.instance.warning(
          'pullKitchenOrders query failed: $e2',
          tag: 'CloudSync',
        );
        rethrow;
      }
    }

    if (list.isEmpty) return;

    final dao = OrderDao(_db);
    await _db.customStatement('PRAGMA foreign_keys = OFF');
    try {
      final orderIds = <String>[];
      for (final raw in list) {
        final row = Map<String, dynamic>.from(raw as Map);
        final id = row['id']?.toString();
        if (id == null) continue;
        orderIds.add(id);

        try {
          await dao.upsertOrderFromCloud(
            _companionFromCloudRow(row, restaurantId),
          );
        } catch (e) {
          AppLogger.instance.warning(
            'Failed to upsert order $id: $e',
            tag: 'CloudSync',
          );
        }
      }

      if (orderIds.isEmpty) return;
      List<dynamic> itemRows;
      try {
        itemRows = await client
            .from('order_items')
            .select()
            .inFilter('order_id', orderIds) as List;
      } catch (e) {
        AppLogger.instance.warning(
          'pullKitchenOrders order_items query failed: $e',
          tag: 'CloudSync',
        );
        return;
      }

      for (final raw in itemRows) {
        final row = Map<String, dynamic>.from(raw as Map);
        final id = row['id']?.toString();
        final orderId = row['order_id']?.toString();
        if (id == null || orderId == null) continue;

        try {
          await _ensureLocalProductForOrderItem(
            client,
            row,
            restaurantId,
          );
          final modifiers = row['modifiers'];
          await dao.upsertOrderItemFromCloud(
            OrderItemsCompanion.insert(
              id: id,
              orderId: orderId,
              productId: row['product_id']?.toString() ?? id,
              productName: row['product_name']?.toString() ?? 'Item',
              unitPrice: (row['unit_price'] as num?)?.toDouble() ?? 0,
              quantity: Value((row['quantity'] as num?)?.toInt() ?? 1),
              totalPrice: (row['total_price'] as num?)?.toDouble() ?? 0,
              modifiers: Value(
                modifiers is String ? modifiers : jsonEncode(modifiers ?? []),
              ),
              modifierTotal:
                  Value((row['modifier_total'] as num?)?.toDouble() ?? 0),
              notes: Value(row['notes']?.toString()),
              status: Value(row['status']?.toString() ?? 'active'),
            ),
          );
        } catch (e) {
          AppLogger.instance.warning(
            'Failed to upsert order item $id: $e',
            tag: 'CloudSync',
          );
        }
      }
    } finally {
      await _db.customStatement('PRAGMA foreign_keys = ON');
    }
  }

  /// Ensures a product row exists locally before inserting order_items (FK).
  Future<void> _ensureRestaurantExists(
    String restaurantId,
    SupabaseClient client,
  ) async {
    final existing = await (_db.select(_db.restaurants)
          ..where((r) => r.id.equals(restaurantId)))
        .getSingleOrNull();
    if (existing != null) return;

    try {
      final row = await client
          .from('restaurants')
          .select()
          .eq('id', restaurantId)
          .maybeSingle();
      if (row == null) return;
      final map = Map<String, dynamic>.from(row);
      await _db.into(_db.restaurants).insertOnConflictUpdate(
            RestaurantsCompanion.insert(
              id: restaurantId,
              name: map['name']?.toString() ?? 'Restaurant',
              address: Value(map['address']?.toString()),
              phone: Value(map['phone']?.toString()),
              email: Value(map['email']?.toString()),
              currency: Value(map['currency']?.toString() ?? 'USD'),
              taxRate: Value((map['tax_rate'] as num?)?.toDouble() ?? 0),
              status: Value(map['status']?.toString() ?? 'active'),
              updatedAt: Value(DateTime.now()),
            ),
          );
    } catch (e) {
      AppLogger.instance.warning(
        'Could not ensure local restaurant $restaurantId: $e',
        tag: 'CloudSync',
      );
    }
  }

  /// Ensures a product row exists locally before inserting order_items (FK).
  Future<void> _ensureLocalProductForOrderItem(
    SupabaseClient client,
    Map<String, dynamic> itemRow,
    String restaurantId,
  ) async {
    final productId = itemRow['product_id']?.toString();
    if (productId == null) return;

    final productDao = ProductDao(_db);
    if (await productDao.getProductById(productId) != null) return;

    Map<String, dynamic>? cloudProduct;
    try {
      final row = await client
          .from('products')
          .select()
          .eq('id', productId)
          .maybeSingle();
      if (row != null) {
        cloudProduct = Map<String, dynamic>.from(row);
      }
    } catch (e) {
      AppLogger.instance.warning(
        'Could not fetch cloud product $productId: $e',
        tag: 'CloudSync',
      );
    }

    await productDao.ensureDefaultCatalog(restaurantId);
    final categories = await productDao.getAllCategories(restaurantId);
    if (categories.isEmpty) return;

    var categoryId = categories.first.id;
    if (cloudProduct != null) {
      final cloudCatId = cloudProduct['category_id']?.toString();
      if (cloudCatId != null) {
        final catRow = await (_db.select(_db.categories)
              ..where((c) => c.id.equals(cloudCatId)))
            .getSingleOrNull();
        if (catRow == null) {
          try {
            final cloudCat = await client
                .from('categories')
                .select()
                .eq('id', cloudCatId)
                .maybeSingle();
            if (cloudCat != null) {
              final cm = Map<String, dynamic>.from(cloudCat);
              await _db.into(_db.categories).insert(
                    CategoriesCompanion.insert(
                      id: cloudCatId,
                      restaurantId: restaurantId,
                      name: cm['name']?.toString() ?? 'Menu',
                      color: Value(cm['color']?.toString()),
                      sortOrder: Value((cm['sort_order'] as num?)?.toInt() ?? 0),
                    ),
                    mode: InsertMode.insertOrIgnore,
                  );
            }
          } catch (_) {}
        }
        categoryId = cloudCatId;
      }
    }

    final name = cloudProduct?['name']?.toString() ??
        itemRow['product_name']?.toString() ??
        'Item';
    final price = (cloudProduct?['price'] as num?)?.toDouble() ??
        (itemRow['unit_price'] as num?)?.toDouble() ??
        0;

    await _db.into(_db.products).insert(
          ProductsCompanion.insert(
            id: productId,
            restaurantId: restaurantId,
            categoryId: categoryId,
            name: name,
            price: price,
            imageUrl: Value(cloudProduct?['image_url']?.toString()),
            isAvailable: const Value(true),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  OrdersCompanion _companionFromCloudRow(
    Map<String, dynamic> row,
    String fallbackRestaurantId,
  ) {
    final id = row['id']?.toString() ?? '';
    return OrdersCompanion.insert(
      id: id,
      restaurantId: row['restaurant_id']?.toString() ?? fallbackRestaurantId,
      branchId: Value(row['branch_id']?.toString()),
      deviceId: Value(row['device_id']?.toString()),
      cashierId: Value(row['cashier_id']?.toString()),
      shiftId: Value(row['shift_id']?.toString()),
      orderNumber: (row['order_number'] as num?)?.toInt() ?? 0,
      orderType: row['order_type']?.toString() ?? 'dine_in',
      tableId: Value(row['table_id']?.toString()),
      riderId: Value(row['rider_id']?.toString()),
      customerId: Value(row['customer_id']?.toString()),
      orderSource: Value(row['order_source']?.toString() ?? 'pos'),
      customerName: Value(row['customer_name']?.toString()),
      customerPhone: Value(row['customer_phone']?.toString()),
      deliveryAddress: Value(row['delivery_address']?.toString()),
      notes: Value(row['notes']?.toString()),
      subtotal: Value((row['subtotal'] as num?)?.toDouble() ?? 0),
      discountAmount: Value((row['discount_amount'] as num?)?.toDouble() ?? 0),
      discountPercent: Value((row['discount_percent'] as num?)?.toDouble()),
      discountReason: Value(row['discount_reason']?.toString()),
      taxAmount: Value((row['tax_amount'] as num?)?.toDouble() ?? 0),
      deliveryFee: Value((row['delivery_fee'] as num?)?.toDouble() ?? 0),
      couponDiscount: Value((row['coupon_discount'] as num?)?.toDouble() ?? 0),
      couponCode: Value(row['coupon_code']?.toString()),
      total: Value((row['total'] as num?)?.toDouble() ?? 0),
      status: Value(row['status']?.toString() ?? 'confirmed'),
      rejectionReason: Value(row['rejection_reason']?.toString()),
      rejectedAt: Value(_parseDateOrNull(row['rejected_at'])),
      assignedAt: Value(_parseDateOrNull(row['assigned_at'])),
      pickedUpAt: Value(_parseDateOrNull(row['picked_up_at'])),
      deliveredAt: Value(_parseDateOrNull(row['delivered_at'])),
      syncStatus: const Value('synced'),
      createdAt: Value(_parseDate(row['created_at'])),
      updatedAt: Value(_parseDate(row['updated_at'])),
      completedAt: Value(_parseDateOrNull(row['completed_at'])),
      cancelledAt: Value(_parseDateOrNull(row['cancelled_at'])),
    );
  }

  DateTime _parseDate(dynamic value) {
    return _parseDateOrNull(value) ?? DateTime.now();
  }

  DateTime? _parseDateOrNull(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  dynamic _decodeModifiers(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return [];
    }
  }
}
