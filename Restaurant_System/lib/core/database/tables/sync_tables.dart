/// ISIS MARKET — Drift Database: Sync Queue & Backup Tables
///
/// Sync queue: durable local queue for offline → cloud synchronization.
/// Backups: metadata tracking for local and cloud backups.
///
/// Reference: PDF Sections 12, 14
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/tables/core_tables.dart';

// ---------------------------------------------------------------------------
// Sync Queue
// ---------------------------------------------------------------------------

/// Durable sync operation queue persisted in SQLite.
/// Survives app restart and Windows shutdown.
///
/// State: pending → processing → synced / failed
/// Reference: PDF Section 14
class SyncQueue extends Table {
  TextColumn get id => text()(); // Operation ID / idempotency key
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get entity =>
      text()(); // orders, products, shifts, payments, etc.
  TextColumn get entityId => text()(); // UUID of affected record
  TextColumn get operationType =>
      text()(); // insert, update, delete
  TextColumn get payload =>
      text()(); // JSON data to send to cloud
  TextColumn get status =>
      text().withDefault(const Constant('pending'))(); // pending, processing, synced, failed
  IntColumn get attemptCount => integer().withDefault(const Constant(0))();
  IntColumn get maxAttempts => integer().withDefault(const Constant(10))();
  TextColumn get lastError => text().nullable()();
  IntColumn get priority =>
      integer().withDefault(const Constant(0))(); // Higher = more urgent
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get processedAt => dateTime().nullable()();
  DateTimeColumn get nextRetryAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Backups
// ---------------------------------------------------------------------------

/// Backup metadata tracking for local and cloud backups.
/// Reference: PDF Section 12
class Backups extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get triggerType =>
      text()(); // shift_close, manual, scheduled, pre_restore, pre_migration
  TextColumn get fileName => text()();
  IntColumn get fileSizeBytes => integer().nullable()();
  TextColumn get localPath => text().nullable()();
  TextColumn get cloudPath => text().nullable()(); // Supabase Storage path
  TextColumn get checksum => text().nullable()(); // For integrity validation
  BoolColumn get isValid =>
      boolean().withDefault(const Constant(true))();
  TextColumn get status =>
      text().withDefault(const Constant('local'))(); // local, uploading, cloud, failed
  TextColumn get shiftId => text().nullable()(); // If triggered by shift close
  TextColumn get createdBy => text().nullable()(); // User who triggered it
  TextColumn get notes => text().nullable()();
  DateTimeColumn get expiresAt => dateTime().nullable()(); // Retention policy
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
