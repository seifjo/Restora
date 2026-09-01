/// ISIS MARKET — Drift Database: Order & Payment Tables
///
/// Contains: orders, order_items, payments.
/// Financial immutability: order_items store the price at time of sale.
///
/// Reference: PDF Sections 6, 7, 26
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/tables/core_tables.dart';
import 'package:isis_market/core/database/tables/product_tables.dart';

// ---------------------------------------------------------------------------
// Orders
// ---------------------------------------------------------------------------

/// Order header with all metadata per PDF Section 6.
class Orders extends Table {
  TextColumn get id => text()(); // UUID shared between local and cloud
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get deviceId => text().nullable()(); // null for customer-app orders
  TextColumn get cashierId => text().nullable().references(Profiles, #id)();
  TextColumn get shiftId => text().nullable()(); // null for customer-app orders
  IntColumn get orderNumber =>
      integer()(); // Human-friendly sequential number
  TextColumn get orderType =>
      text()(); // dine_in, takeaway, delivery
  TextColumn get tableId =>
      text().nullable().references(RestaurantTables, #id)();
  /// Linked after a rider accepts a DELIVERY order.
  TextColumn get riderId => text().nullable()();
  TextColumn get customerId => text().nullable()();
  TextColumn get orderSource =>
      text().withDefault(const Constant('pos'))(); // pos, customer_app, admin
  TextColumn get customerName => text().nullable()();
  TextColumn get customerPhone => text().nullable()();
  TextColumn get deliveryAddress => text().nullable()();
  TextColumn get notes => text().nullable()();

  // Financial fields — calculated at confirmation time
  RealColumn get subtotal => real().withDefault(const Constant(0.0))();
  RealColumn get discountAmount => real().withDefault(const Constant(0.0))();
  RealColumn get discountPercent => real().nullable()();
  TextColumn get discountReason => text().nullable()();
  RealColumn get taxAmount => real().withDefault(const Constant(0.0))();
  RealColumn get deliveryFee => real().withDefault(const Constant(0.0))();
  RealColumn get couponDiscount => real().withDefault(const Constant(0.0))();
  TextColumn get couponCode => text().nullable()();
  RealColumn get total => real().withDefault(const Constant(0.0))();

  // Unified status for all order types:
  // draft → confirmed → preparing → ready
  //   → out_for_delivery → delivered  (DELIVERY)
  //   → completed                     (TAKEAWAY / DINE_IN)
  //   | cancelled
  TextColumn get status =>
      text().withDefault(const Constant('draft'))();
  TextColumn get cancellationReason => text().nullable()();
  TextColumn get rejectionReason => text().nullable()();
  TextColumn get cancelledBy => text().nullable()();
  DateTimeColumn get rejectedAt => dateTime().nullable()();
  DateTimeColumn get assignedAt => dateTime().nullable()();
  DateTimeColumn get pickedUpAt => dateTime().nullable()();
  DateTimeColumn get deliveredAt => dateTime().nullable()();

  // Sync state
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))(); // pending, synced, failed

  // Timestamps
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get cancelledAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Order Items
// ---------------------------------------------------------------------------

/// Individual items within an order.
/// CRITICAL: Stores price at time of sale (financial immutability).
class OrderItems extends Table {
  TextColumn get id => text()();
  TextColumn get orderId => text().references(Orders, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()(); // Snapshot — never changes
  RealColumn get unitPrice => real()(); // Price AT TIME OF SALE
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  RealColumn get totalPrice => real()(); // unitPrice * quantity + modifiers
  TextColumn get modifiers =>
      text().withDefault(const Constant('[]'))(); // JSON array of selected options
  RealColumn get modifierTotal =>
      real().withDefault(const Constant(0.0))(); // Total modifier price adjustments
  TextColumn get notes => text().nullable()(); // Item-level preparation notes
  TextColumn get status =>
      text().withDefault(const Constant('active'))(); // active, voided
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Payments
// ---------------------------------------------------------------------------

/// Payment records attached to orders.
class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get orderId => text().references(Orders, #id)();
  TextColumn get shiftId => text()();
  TextColumn get cashierId => text().references(Profiles, #id)();
  TextColumn get method =>
      text()(); // cash, card, wallet, other
  RealColumn get amount => real()(); // Amount tendered
  RealColumn get change =>
      real().withDefault(const Constant(0.0))(); // Change given back
  TextColumn get reference => text().nullable()(); // Card ref, transaction ID
  TextColumn get status =>
      text().withDefault(const Constant('paid'))(); // pending, paid, failed, refunded
  TextColumn get refundReason => text().nullable()();
  RealColumn get refundAmount => real().nullable()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
