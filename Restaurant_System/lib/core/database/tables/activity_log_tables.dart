/// ISIS MARKET — Drift Database: Activity Log & Audit Tables
///
/// The Activity Log is one of the most important owner features (PDF Section 10).
/// Every sensitive operation is logged with who/what/when/where/before/after.
///
/// Reference: PDF Section 10
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/tables/core_tables.dart';

// ---------------------------------------------------------------------------
// Activity Logs
// ---------------------------------------------------------------------------

class ActivityLogs extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get userId => text()(); // Who performed the action
  TextColumn get deviceId => text()(); // Which computer/device
  TextColumn get action =>
      text()(); // CREATE, UPDATE, DELETE, CANCEL, LOGIN, LOGOUT, REFUND, DISCOUNT, BACKUP, RESTORE
  TextColumn get entityType =>
      text()(); // order, product, staff, shift, backup, setting, payment, category
  TextColumn get entityId => text().nullable()(); // UUID of affected record
  TextColumn get description => text().nullable()(); // Human-readable summary
  TextColumn get beforeData =>
      text().nullable()(); // JSON — previous state of changed fields
  TextColumn get afterData =>
      text().nullable()(); // JSON — new state of changed fields
  TextColumn get reason =>
      text().nullable()(); // Required reason for sensitive actions
  TextColumn get shiftId => text().nullable()(); // Related cashier shift
  TextColumn get ipAddress => text().nullable()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
