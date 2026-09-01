/// ISIS MARKET — Order DAO
///
/// Data Access Object for orders, order items, and payments.
/// Handles the critical atomic order transaction.
///
/// Reference: PDF Sections 5 (Step 4), 6, 7
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/tables/order_tables.dart';

part 'order_dao.g.dart';

@DriftAccessor(tables: [Orders, OrderItems, Payments])
class OrderDao extends DatabaseAccessor<AppDatabase> with _$OrderDaoMixin {
  OrderDao(super.db);

  // ---------------------------------------------------------------------------
  // Orders
  // ---------------------------------------------------------------------------

  Stream<List<Order>> watchRecentOrders(String restaurantId,
      {int limit = 100}) {
    return (select(orders)
          ..where((o) => o.restaurantId.equals(restaurantId))
          ..orderBy([(o) => OrderingTerm.desc(o.createdAt)])
          ..limit(limit))
        .watch();
  }

  /// Get all orders for a restaurant, newest first.
  Future<List<Order>> getAllOrders(String restaurantId, {int? limit}) {
    final query = select(orders)
      ..where((o) => o.restaurantId.equals(restaurantId))
      ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Get recent orders (convenience alias).
  Future<List<Order>> getRecentOrders(String restaurantId,
      {int limit = 50}) {
    return getAllOrders(restaurantId, limit: limit);
  }

  /// Get orders by status.
  Future<List<Order>> getOrdersByStatus(
      String restaurantId, String status) {
    return (select(orders)
          ..where((o) =>
              o.restaurantId.equals(restaurantId) &
              o.status.equals(status))
          ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
        .get();
  }

  /// Get orders for a specific shift.
  Future<List<Order>> getOrdersByShift(String shiftId) {
    return (select(orders)
          ..where((o) => o.shiftId.equals(shiftId))
          ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
        .get();
  }

  /// Get a single order by ID.
  Future<Order?> getOrderById(String orderId) {
    return (select(orders)..where((o) => o.id.equals(orderId)))
        .getSingleOrNull();
  }

  /// Watch a single order for realtime updates.
  Stream<Order?> watchOrder(String orderId) {
    return (select(orders)..where((o) => o.id.equals(orderId)))
        .watchSingleOrNull();
  }

  /// Watch kitchen pipeline orders including customer-app pending queue.
  Stream<List<Order>> watchKitchenOrders(String restaurantId) {
    return (select(orders)
          ..where((o) =>
              o.restaurantId.equals(restaurantId) &
              o.status.isIn(['pending', 'confirmed', 'preparing', 'ready']))
          ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
        .watch();
  }

  /// Pending customer-app orders waiting for restaurant accept/reject.
  Stream<List<Order>> watchPendingCustomerOrders(String restaurantId) {
    return (select(orders)
          ..where((o) =>
              o.restaurantId.equals(restaurantId) &
              o.status.equals('pending') &
              o.orderSource.equals('customer_app'))
          ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
        .watch();
  }

  Future<int> countPendingCustomerOrders(String restaurantId) async {
    final rows = await (select(orders)
          ..where((o) =>
              o.restaurantId.equals(restaurantId) &
              o.status.equals('pending') &
              o.orderSource.equals('customer_app')))
        .get();
    return rows.length;
  }

  /// Delivery orders ready for riders (READY, unassigned) or assigned to a rider.
  Stream<List<Order>> watchDeliveryOrdersForRestaurant(String restaurantId) {
    return (select(orders)
          ..where((o) =>
              o.restaurantId.equals(restaurantId) &
              o.orderType.equals('delivery') &
              o.status.isIn(
                  ['ready', 'out_for_delivery', 'delivered']))
          ..orderBy([(o) => OrderingTerm.desc(o.updatedAt)]))
        .watch();
  }

  /// Available READY delivery orders with no rider yet.
  Future<List<Order>> getAvailableDeliveryOrders(String restaurantId) {
    return (select(orders)
          ..where((o) =>
              o.restaurantId.equals(restaurantId) &
              o.orderType.equals('delivery') &
              o.status.equals('ready') &
              o.riderId.isNull())
          ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
        .get();
  }

  Stream<List<Order>> watchAvailableDeliveryOrders(String restaurantId) {
    return (select(orders)
          ..where((o) =>
              o.restaurantId.equals(restaurantId) &
              o.orderType.equals('delivery') &
              o.status.equals('ready') &
              o.riderId.isNull())
          ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
        .watch();
  }

  Stream<List<Order>> watchRiderOrders(String riderId) {
    return (select(orders)
          ..where((o) =>
              o.riderId.equals(riderId) &
              o.status.isIn(['ready', 'out_for_delivery', 'delivered']))
          ..orderBy([(o) => OrderingTerm.desc(o.updatedAt)]))
        .watch();
  }

  /// Get the next order number.
  Future<int> getNextOrderNumber(String restaurantId) async {
    final result = await customSelect(
      'SELECT COALESCE(MAX(order_number), 0) + 1 AS next_num FROM orders WHERE restaurant_id = ?',
      variables: [Variable.withString(restaurantId)],
    ).getSingle();
    return result.read<int>('next_num');
  }

  /// Insert a new order.
  Future<void> insertOrder(OrdersCompanion order) {
    return into(orders).insert(order);
  }

  /// Update order status (unified for all order types).
  /// Frees dine-in tables when an order is completed or cancelled.
  Future<void> updateOrderStatus(String orderId, String newStatus) async {
    final now = DateTime.now();
    final existing = await (select(orders)..where((o) => o.id.equals(orderId)))
        .getSingleOrNull();

    await (update(orders)..where((o) => o.id.equals(orderId))).write(
      OrdersCompanion(
        status: Value(newStatus),
        updatedAt: Value(now),
        completedAt: (newStatus == 'completed' || newStatus == 'delivered')
            ? Value(now)
            : const Value.absent(),
        cancelledAt: newStatus == 'cancelled'
            ? Value(now)
            : const Value.absent(),
        pickedUpAt: newStatus == 'out_for_delivery'
            ? Value(now)
            : const Value.absent(),
        deliveredAt:
            newStatus == 'delivered' ? Value(now) : const Value.absent(),
      ),
    );

    final freeTable = newStatus == 'completed' ||
        newStatus == 'cancelled' ||
        newStatus == 'delivered';
    if (freeTable &&
        existing != null &&
        existing.orderType == 'dine_in' &&
        existing.tableId != null) {
      await customStatement(
        'UPDATE restaurant_tables SET status = ?, '
        "updated_at = CAST(strftime('%s', 'now') AS INTEGER) WHERE id = ?",
        [Variable.withString('available'), Variable.withString(existing.tableId!)],
      );
    }
  }

  Future<void> assignOrderToRider({
    required String orderId,
    required String riderId,
  }) {
    return (update(orders)..where((o) => o.id.equals(orderId))).write(
      OrdersCompanion(
        riderId: Value(riderId),
        assignedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
        syncStatus: const Value('pending'),
      ),
    );
  }

  /// Cancel an order with reason.
  Future<void> cancelOrder(
      String orderId, String reason, String cancelledBy) async {
    final existing = await (select(orders)..where((o) => o.id.equals(orderId)))
        .getSingleOrNull();
    await (update(orders)..where((o) => o.id.equals(orderId))).write(
      OrdersCompanion(
        status: const Value('cancelled'),
        cancellationReason: Value(reason),
        cancelledBy: Value(cancelledBy),
        cancelledAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
    if (existing != null &&
        existing.orderType == 'dine_in' &&
        existing.tableId != null) {
      await customStatement(
        'UPDATE restaurant_tables SET status = ?, '
        "updated_at = CAST(strftime('%s', 'now') AS INTEGER) WHERE id = ?",
        [Variable.withString('available'), Variable.withString(existing.tableId!)],
      );
    }
  }

  /// Get unsynced orders.
  Future<List<Order>> getUnsyncedOrders() {
    return (select(orders)
          ..where((o) => o.syncStatus.equals('pending'))
          ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
        .get();
  }

  /// Mark order as synced.
  Future<void> markOrderSynced(String orderId) {
    return (update(orders)..where((o) => o.id.equals(orderId))).write(
      const OrdersCompanion(syncStatus: Value('synced')),
    );
  }

  // ---------------------------------------------------------------------------
  // Order Items
  // ---------------------------------------------------------------------------

  /// Get items for an order.
  Future<List<OrderItem>> getOrderItems(String orderId) {
    return (select(orderItems)
          ..where((i) => i.orderId.equals(orderId))
          ..orderBy([(i) => OrderingTerm.asc(i.createdAt)]))
        .get();
  }

  /// Live item list — kitchen and cashier edit screens.
  Stream<List<OrderItem>> watchOrderItems(String orderId) {
    return (select(orderItems)
          ..where((i) => i.orderId.equals(orderId))
          ..orderBy([(i) => OrderingTerm.asc(i.createdAt)]))
        .watch();
  }

  /// Insert order items in batch.
  Future<void> insertOrderItems(List<OrderItemsCompanion> items) {
    return batch((b) {
      b.insertAll(orderItems, items);
    });
  }

  /// Replace line items and recalculate order totals (open orders only).
  Future<void> replaceOrderItems({
    required String orderId,
    required List<OrderItemsCompanion> items,
    required double subtotal,
    required double discountAmount,
    required double total,
  }) {
    return transaction(() async {
      await (delete(orderItems)..where((i) => i.orderId.equals(orderId))).go();
      if (items.isNotEmpty) {
        await batch((b) => b.insertAll(orderItems, items));
      }
      await (update(orders)..where((o) => o.id.equals(orderId))).write(
        OrdersCompanion(
          subtotal: Value(subtotal),
          discountAmount: Value(discountAmount),
          total: Value(total),
          updatedAt: Value(DateTime.now()),
          syncStatus: const Value('pending'),
        ),
      );
    });
  }

  Future<void> upsertOrderFromCloud(OrdersCompanion order) {
    return into(orders).insertOnConflictUpdate(order);
  }

  Future<void> upsertOrderItemFromCloud(OrderItemsCompanion item) {
    return into(orderItems).insertOnConflictUpdate(item);
  }

  // ---------------------------------------------------------------------------
  // Payments
  // ---------------------------------------------------------------------------

  /// Get payment for an order.
  Future<Payment?> getPaymentForOrder(String orderId) {
    return (select(payments)..where((p) => p.orderId.equals(orderId)))
        .getSingleOrNull();
  }

  /// Get payments for a shift.
  Future<List<Payment>> getPaymentsByShift(String shiftId) {
    return (select(payments)
          ..where((p) => p.shiftId.equals(shiftId)))
        .get();
  }

  /// Insert a payment.
  Future<void> insertPayment(PaymentsCompanion payment) {
    return into(payments).insert(payment);
  }

  /// Process a refund.
  Future<void> refundPayment(
      String paymentId, double refundAmount, String reason) {
    return (update(payments)..where((p) => p.id.equals(paymentId))).write(
      PaymentsCompanion(
        status: const Value('refunded'),
        refundAmount: Value(refundAmount),
        refundReason: Value(reason),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Atomic Order Transaction (PDF Section 5, Step 4)
  // ---------------------------------------------------------------------------

  /// Update order header fields (notes, customer info).
  Future<void> updateOrderDetails(
    String orderId, {
    String? customerName,
    String? customerPhone,
    String? deliveryAddress,
    String? notes,
    String? orderType,
  }) {
    return (update(orders)..where((o) => o.id.equals(orderId))).write(
      OrdersCompanion(
        customerName: customerName != null
            ? Value(customerName.isEmpty ? null : customerName)
            : const Value.absent(),
        customerPhone: customerPhone != null
            ? Value(customerPhone.isEmpty ? null : customerPhone)
            : const Value.absent(),
        deliveryAddress: deliveryAddress != null
            ? Value(deliveryAddress.isEmpty ? null : deliveryAddress)
            : const Value.absent(),
        notes: notes != null
            ? Value(notes.isEmpty ? null : notes)
            : const Value.absent(),
        orderType: orderType != null ? Value(orderType) : const Value.absent(),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Item counts keyed by order id.
  Future<Map<String, int>> getItemCountsByOrderIds(List<String> orderIds) async {
    if (orderIds.isEmpty) return {};
    final placeholders = List.filled(orderIds.length, '?').join(',');
    final rows = await customSelect(
      'SELECT order_id, COUNT(*) AS cnt FROM order_items '
      'WHERE order_id IN ($placeholders) GROUP BY order_id',
      variables: orderIds.map(Variable.withString).toList(),
    ).get();
    return {
      for (final row in rows)
        row.read<String>('order_id'): row.read<int>('cnt'),
    };
  }

  /// Create a complete order atomically.
  ///
  /// This single transaction includes:
  /// - Order header
  /// - Order items
  /// - Payment
  ///
  /// If any step fails, ALL data is rolled back — no corrupted financial data.
  Future<void> createOrderTransaction({
    required OrdersCompanion order,
    required List<OrderItemsCompanion> items,
    required PaymentsCompanion payment,
  }) async {
    await transaction(() async {
      await into(orders).insert(order);
      await batch((b) {
        b.insertAll(orderItems, items);
      });
      await into(payments).insert(payment);
    });
  }

  // ---------------------------------------------------------------------------
  // Reporting queries
  // ---------------------------------------------------------------------------

  /// Inclusive date range: midnight end-of-day when picker returns 00:00:00.
  static DateTime normalizeReportFrom(DateTime from) =>
      DateTime(from.year, from.month, from.day);

  static DateTime normalizeReportTo(DateTime to) {
    if (to.hour == 0 &&
        to.minute == 0 &&
        to.second == 0 &&
        to.millisecond == 0) {
      return DateTime(to.year, to.month, to.day, 23, 59, 59, 999);
    }
    return to;
  }

  /// Paid / in-progress orders counted in sales reports (excludes draft/cancel/refund).
  static const reportableStatusesFilter =
      "status NOT IN ('cancelled', 'draft', 'refunded')";

  /// Get total sales for a date range.
  Future<double> getTotalSales(
      String restaurantId, DateTime from, DateTime to) async {
    final normFrom = normalizeReportFrom(from);
    final normTo = normalizeReportTo(to);
    final result = await customSelect(
      'SELECT COALESCE(SUM(total), 0) AS total_sales FROM orders '
      'WHERE restaurant_id = ? AND $reportableStatusesFilter '
      'AND created_at >= ? AND created_at <= ?',
      variables: [
        Variable.withString(restaurantId),
        Variable.withDateTime(normFrom),
        Variable.withDateTime(normTo),
      ],
    ).getSingle();
    return result.read<double>('total_sales');
  }

  /// Get order count for a date range.
  Future<int> getOrderCount(
      String restaurantId, DateTime from, DateTime to) async {
    final normFrom = normalizeReportFrom(from);
    final normTo = normalizeReportTo(to);
    final result = await customSelect(
      'SELECT COUNT(*) AS order_count FROM orders '
      'WHERE restaurant_id = ? AND $reportableStatusesFilter '
      'AND created_at >= ? AND created_at <= ?',
      variables: [
        Variable.withString(restaurantId),
        Variable.withDateTime(normFrom),
        Variable.withDateTime(normTo),
      ],
    ).getSingle();
    return result.read<int>('order_count');
  }

  /// Get sales grouped by payment method for a date range.
  Future<List<QueryRow>> getSalesByPaymentMethod(
      String restaurantId, DateTime from, DateTime to) {
    final normFrom = normalizeReportFrom(from);
    final normTo = normalizeReportTo(to);
    return customSelect(
      'SELECT p.method, COALESCE(SUM(p.amount - p.change - COALESCE(p.refund_amount, 0)), 0) AS total '
      'FROM payments p '
      'JOIN orders o ON p.order_id = o.id '
      "WHERE o.restaurant_id = ? AND o.status NOT IN ('cancelled', 'draft', 'refunded') "
      "AND COALESCE(p.status, 'completed') != 'refunded' "
      'AND o.created_at >= ? AND o.created_at <= ? '
      'GROUP BY p.method',
      variables: [
        Variable.withString(restaurantId),
        Variable.withDateTime(normFrom),
        Variable.withDateTime(normTo),
      ],
    ).get();
  }

  /// Get top selling products for a date range.
  Future<List<QueryRow>> getTopSellingProducts(
      String restaurantId, DateTime from, DateTime to,
      {int limit = 10}) {
    final normFrom = normalizeReportFrom(from);
    final normTo = normalizeReportTo(to);
    return customSelect(
      'SELECT oi.product_name, SUM(oi.quantity) AS total_qty, SUM(oi.total_price) AS total_revenue '
      'FROM order_items oi '
      'JOIN orders o ON oi.order_id = o.id '
      "WHERE o.restaurant_id = ? AND o.status NOT IN ('cancelled', 'draft', 'refunded') "
      'AND o.created_at >= ? AND o.created_at <= ? '
      'GROUP BY oi.product_id, oi.product_name '
      'ORDER BY total_qty DESC LIMIT ?',
      variables: [
        Variable.withString(restaurantId),
        Variable.withDateTime(normFrom),
        Variable.withDateTime(normTo),
        Variable.withInt(limit),
      ],
    ).get();
  }
}
