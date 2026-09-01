/// ISIS MARKET — Drift Database: Inventory Tables
///
/// Contains: ingredients, recipes, inventory_movements, suppliers,
/// purchases, purchase_items, waste.
///
/// Reference: PDF Section 17
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/tables/core_tables.dart';
import 'package:isis_market/core/database/tables/product_tables.dart';

// ---------------------------------------------------------------------------
// Ingredients
// ---------------------------------------------------------------------------

class Ingredients extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get unit => text()(); // kg, g, ml, l, piece, slice
  RealColumn get currentStock => real().withDefault(const Constant(0.0))();
  RealColumn get minStock =>
      real().withDefault(const Constant(0.0))(); // Low-stock threshold
  RealColumn get costPerUnit => real().withDefault(const Constant(0.0))();
  TextColumn get category => text().nullable()(); // Grouping
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Recipes (Product → Ingredient consumption)
// ---------------------------------------------------------------------------

/// Defines how much of each ingredient is consumed when a product is sold.
/// Example: Chicken Burger → Bun 1 unit, Chicken 1 unit, Cheese 1 slice, Sauce 20 ml
class Recipes extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get ingredientId => text().references(Ingredients, #id)();
  RealColumn get quantity => real()(); // Amount consumed per product sale
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {productId, ingredientId},
      ];
}

// ---------------------------------------------------------------------------
// Inventory Movements
// ---------------------------------------------------------------------------

/// Every stock change is tracked as a movement for auditability.
/// Do NOT store only the current stock — store movements (PDF Section 17).
class InventoryMovements extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get ingredientId => text().references(Ingredients, #id)();
  TextColumn get movementType =>
      text()(); // purchase, sale_consumption, adjustment, waste, return, stock_count
  RealColumn get quantity => real()(); // Positive = in, Negative = out
  RealColumn get previousStock => real()();
  RealColumn get newStock => real()();
  RealColumn get unitCost => real().nullable()();
  TextColumn get referenceType =>
      text().nullable()(); // order, purchase, adjustment, waste
  TextColumn get referenceId => text().nullable()(); // UUID of related record
  TextColumn get reason => text().nullable()();
  TextColumn get userId => text()(); // Who made the change
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Suppliers
// ---------------------------------------------------------------------------

class Suppliers extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get contactPerson => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Purchases
// ---------------------------------------------------------------------------

class Purchases extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get supplierId => text().references(Suppliers, #id)();
  TextColumn get purchaseNumber => text().nullable()();
  RealColumn get totalAmount => real().withDefault(const Constant(0.0))();
  TextColumn get status =>
      text().withDefault(const Constant('pending'))(); // pending, received, partial, cancelled
  TextColumn get notes => text().nullable()();
  TextColumn get receivedBy => text().nullable()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get purchaseDate =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get receivedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Purchase Items
// ---------------------------------------------------------------------------

class PurchaseItems extends Table {
  TextColumn get id => text()();
  TextColumn get purchaseId => text().references(Purchases, #id)();
  TextColumn get ingredientId => text().references(Ingredients, #id)();
  RealColumn get quantity => real()();
  RealColumn get unitCost => real()();
  RealColumn get totalCost => real()();
  RealColumn get receivedQuantity =>
      real().withDefault(const Constant(0.0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Waste
// ---------------------------------------------------------------------------

class Waste extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get ingredientId => text().references(Ingredients, #id)();
  RealColumn get quantity => real()();
  TextColumn get reason => text()();
  TextColumn get userId => text().references(Profiles, #id)(); // Who recorded it
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
