/// ISIS MARKET — Drift Database: Product & Category Tables
///
/// Contains: categories, products, product_options (modifiers),
/// and restaurant tables.
///
/// Reference: PDF Section 16
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/tables/core_tables.dart';

// ---------------------------------------------------------------------------
// Categories
// ---------------------------------------------------------------------------

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get description => text().nullable()();
  TextColumn get imageUrl => text().nullable()();
  TextColumn get color => text().nullable()(); // Hex color for category chip
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Products
// ---------------------------------------------------------------------------

class Products extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get categoryId => text().references(Categories, #id)();
  TextColumn get name => text().withLength(min: 1, max: 300)();
  TextColumn get description => text().nullable()();
  TextColumn get sku => text().nullable()();
  RealColumn get price => real()();
  RealColumn get cost => real().nullable()(); // Cost price for margin calc
  TextColumn get imageUrl => text().nullable()();
  RealColumn get taxRate => real().nullable()(); // Product-specific tax override
  BoolColumn get taxInclusive =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isAvailable =>
      boolean().withDefault(const Constant(true))(); // Can be temporarily unavailable
  BoolColumn get trackInventory =>
      boolean().withDefault(const Constant(false))();
  /// Product-level stock (used when [trackInventory] is true).
  RealColumn get stockQuantity => real().withDefault(const Constant(0.0))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get version =>
      integer().withDefault(const Constant(1))(); // For conflict resolution
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Product Options / Modifiers
// ---------------------------------------------------------------------------

/// Sizes, extras, add-ons, etc. grouped by option group.
class ProductOptions extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get groupName =>
      text()(); // e.g. "Size", "Extras", "Add-ons"
  TextColumn get name => text()(); // e.g. "Large", "Extra Cheese"
  RealColumn get priceAdjustment =>
      real().withDefault(const Constant(0.0))(); // +/- price
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Restaurant Tables (for dine-in)
// ---------------------------------------------------------------------------

class RestaurantTables extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get name => text()(); // "Table 1", "VIP-A", etc.
  IntColumn get capacity => integer().withDefault(const Constant(4))();
  TextColumn get section => text().nullable()(); // Floor/area grouping
  /// available | occupied | reserved | disabled
  TextColumn get status =>
      text().withDefault(const Constant('available'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
