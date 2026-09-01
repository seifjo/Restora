/// ISIS MARKET — Sync Queue DAO
///
/// Data Access Object for the durable offline sync queue.
///
/// Reference: PDF Section 14
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/tables/sync_tables.dart';

part 'sync_dao.g.dart';

@DriftAccessor(tables: [SyncQueue, Backups])
class SyncDao extends DatabaseAccessor<AppDatabase> with _$SyncDaoMixin {
  SyncDao(super.db);

  // ---------------------------------------------------------------------------
  // Sync Queue
  // ---------------------------------------------------------------------------

  /// Add an operation to the sync queue.
  Future<void> enqueue(SyncQueueCompanion operation) {
    return into(syncQueue).insert(operation);
  }

  /// Get pending operations ordered by priority and creation time.
  Future<List<SyncQueueData>> getPendingOperations({int limit = 50}) {
    return (select(syncQueue)
          ..where((q) => q.status.isIn(['pending', 'failed']))
          ..where((q) =>
              q.attemptCount.isSmallerThanValue(10) &
              (q.nextRetryAt.isNull() |
                  q.nextRetryAt
                      .isSmallerOrEqualValue(DateTime.now())))
          ..orderBy([
            (q) => OrderingTerm.desc(q.priority),
            (q) => OrderingTerm.asc(q.createdAt),
          ])
          ..limit(limit))
        .get();
  }

  /// Mark an operation as processing.
  Future<void> markProcessing(String operationId) {
    return (update(syncQueue)..where((q) => q.id.equals(operationId))).write(
      SyncQueueCompanion(
        status: const Value('processing'),
        processedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Mark an operation as synced (success).
  Future<void> markSynced(String operationId) {
    return (update(syncQueue)..where((q) => q.id.equals(operationId))).write(
      const SyncQueueCompanion(
        status: Value('synced'),
      ),
    );
  }

  /// Mark an operation as failed with error and backoff.
  Future<void> markFailed(
      String operationId, String error, int attemptCount) {
    // Exponential backoff: 1s, 2s, 4s, 8s, 16s, 32s, 64s, 128s, 256s, 300s max
    final delayMs = (1000 * (1 << attemptCount)).clamp(1000, 300000);
    final nextRetry =
        DateTime.now().add(Duration(milliseconds: delayMs));

    return (update(syncQueue)..where((q) => q.id.equals(operationId))).write(
      SyncQueueCompanion(
        status: const Value('failed'),
        lastError: Value(error),
        attemptCount: Value(attemptCount),
        nextRetryAt: Value(nextRetry),
      ),
    );
  }

  /// Get count of pending operations.
  Future<int> getPendingCount() async {
    final result = await customSelect(
      'SELECT COUNT(*) AS cnt FROM sync_queue WHERE status IN (\'pending\', \'failed\')',
    ).getSingle();
    return result.read<int>('cnt');
  }

  /// Watch pending count for UI indicator.
  Stream<int> watchPendingCount() {
    return customSelect(
      'SELECT COUNT(*) AS cnt FROM sync_queue WHERE status IN (\'pending\', \'failed\')',
      readsFrom: {syncQueue},
    ).watchSingle().map((row) => row.read<int>('cnt'));
  }

  /// Delete synced operations older than a given date (cleanup).
  Future<int> cleanupSynced({int keepDays = 7}) {
    final cutoff = DateTime.now().subtract(Duration(days: keepDays));
    return (delete(syncQueue)
          ..where((q) =>
              q.status.equals('synced') &
              q.createdAt.isSmallerOrEqualValue(cutoff)))
        .go();
  }

  /// Get failed operations for diagnostics.
  Future<List<SyncQueueData>> getFailedOperations() {
    return (select(syncQueue)
          ..where((q) => q.status.equals('failed'))
          ..orderBy([(q) => OrderingTerm.desc(q.createdAt)]))
        .get();
  }

  // ---------------------------------------------------------------------------
  // Backups
  // ---------------------------------------------------------------------------

  /// Insert backup metadata.
  Future<void> insertBackup(BackupsCompanion backup) {
    return into(backups).insert(backup);
  }

  /// Get all backups for a restaurant.
  Future<List<Backup>> getAllBackups(String restaurantId) {
    return (select(backups)
          ..where((b) => b.restaurantId.equals(restaurantId))
          ..orderBy([(b) => OrderingTerm.desc(b.createdAt)]))
        .get();
  }

  /// Get backup by ID.
  Future<Backup?> getBackupById(String backupId) {
    return (select(backups)..where((b) => b.id.equals(backupId)))
        .getSingleOrNull();
  }

  /// Update backup status.
  Future<void> updateBackupStatus(String backupId, String status) {
    return (update(backups)..where((b) => b.id.equals(backupId))).write(
      BackupsCompanion(status: Value(status)),
    );
  }

  /// Update backup with cloud path after upload.
  Future<void> updateBackupCloudPath(String backupId, String cloudPath) {
    return (update(backups)..where((b) => b.id.equals(backupId))).write(
      BackupsCompanion(
        cloudPath: Value(cloudPath),
        status: const Value('cloud'),
      ),
    );
  }

  /// Delete expired backups (retention policy).
  Future<int> cleanupExpiredBackups() {
    return (delete(backups)
          ..where((b) =>
              b.expiresAt.isNotNull() &
              b.expiresAt.isSmallerOrEqualValue(DateTime.now())))
        .go();
  }
}
