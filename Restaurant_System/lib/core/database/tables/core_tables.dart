/// ISIS MARKET — Drift Database: Core Entity Tables
///
/// Contains the foundational tables: restaurants, branches, profiles,
/// roles, permissions, devices.
///
/// Reference: PDF Section 16 — Full Core Entities
library;

import 'package:drift/drift.dart';

// ---------------------------------------------------------------------------
// Restaurants
// ---------------------------------------------------------------------------

/// The restaurant entity. Every business record is scoped to a restaurant.
class Restaurants extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get logo => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get currency => text().withDefault(const Constant('USD'))();
  RealColumn get taxRate => real().withDefault(const Constant(0.0))();
  TextColumn get taxLabel => text().withDefault(const Constant('Tax'))();
  TextColumn get receiptHeader => text().nullable()();
  TextColumn get receiptFooter => text().nullable()();
  IntColumn get orderNumberStart => integer().withDefault(const Constant(1))();
  TextColumn get settings => text().withDefault(const Constant('{}'))(); // JSON
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Branches
// ---------------------------------------------------------------------------

/// A branch within a restaurant for multi-location support.
class Branches extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get address => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Profiles (Staff/Users)
// ---------------------------------------------------------------------------

/// User profile — linked to Supabase Auth user.
class Profiles extends Table {
  TextColumn get id => text()(); // Supabase Auth user ID
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get email => text()();
  TextColumn get displayName => text().withLength(min: 1, max: 200)();
  TextColumn get phone => text().nullable()();
  TextColumn get role => text()(); // owner, manager, cashier, kitchen, inventory
  TextColumn get pin => text().nullable()(); // Quick-login PIN
  TextColumn get avatarUrl => text().nullable()();
  TextColumn get status =>
      text().withDefault(const Constant('active'))(); // active, suspended, disabled
  DateTimeColumn get lastLoginAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Roles
// ---------------------------------------------------------------------------

/// Named roles (beyond the base UserRole enum) for custom role management.
class Roles extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get name => text().withLength(min: 1, max: 100)();
  TextColumn get description => text().nullable()();
  BoolColumn get isSystem =>
      boolean().withDefault(const Constant(false))(); // Cannot be deleted
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Permissions
// ---------------------------------------------------------------------------

/// Permission keys — seeded from PermissionKeys constants.
class Permissions extends Table {
  TextColumn get key => text()(); // e.g. 'orders.create'
  TextColumn get description => text().nullable()();
  TextColumn get category => text().nullable()(); // Grouping for UI

  @override
  Set<Column> get primaryKey => {key};
}

// ---------------------------------------------------------------------------
// Role ↔ Permission mapping
// ---------------------------------------------------------------------------

class RolePermissions extends Table {
  TextColumn get id => text()();
  TextColumn get roleId => text().references(Roles, #id)();
  TextColumn get permissionKey => text().references(Permissions, #key)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {roleId, permissionKey},
      ];
}

// ---------------------------------------------------------------------------
// Per-user permission overrides
// ---------------------------------------------------------------------------

class UserPermissions extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().references(Profiles, #id)();
  TextColumn get permissionKey => text().references(Permissions, #key)();
  BoolColumn get granted => boolean()(); // true = grant, false = revoke

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {userId, permissionKey},
      ];
}

// ---------------------------------------------------------------------------
// Devices
// ---------------------------------------------------------------------------

/// Registered POS/kitchen/owner devices.
class Devices extends Table {
  TextColumn get id => text()(); // Stable device UUID
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get deviceType =>
      text()(); // pos, kitchen, owner (from PDF Section 2)
  TextColumn get appVersion => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get lastSeenAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
