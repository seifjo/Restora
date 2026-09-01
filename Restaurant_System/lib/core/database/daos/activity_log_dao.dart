/// ISIS MARKET — Activity Log DAO
///
/// Data Access Object for audit trail entries.
///
/// Reference: PDF Section 10
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/tables/activity_log_tables.dart';

part 'activity_log_dao.g.dart';

@DriftAccessor(tables: [ActivityLogs])
class ActivityLogDao extends DatabaseAccessor<AppDatabase>
    with _$ActivityLogDaoMixin {
  ActivityLogDao(super.db);

  /// Insert a new activity log entry.
  Future<void> insertLog(ActivityLogsCompanion log) {
    return into(activityLogs).insert(log);
  }

  /// Get logs with filters.
  Future<List<ActivityLog>> getLogs({
    required String restaurantId,
    String? userId,
    String? deviceId,
    String? action,
    String? entityType,
    String? entityId,
    String? shiftId,
    DateTime? fromDate,
    DateTime? toDate,
    int limit = 50,
    int offset = 0,
  }) {
    final query = select(activityLogs)
      ..where((l) => l.restaurantId.equals(restaurantId));

    if (userId != null) {
      query.where((l) => l.userId.equals(userId));
    }
    if (deviceId != null) {
      query.where((l) => l.deviceId.equals(deviceId));
    }
    if (action != null) {
      query.where((l) => l.action.equals(action));
    }
    if (entityType != null) {
      query.where((l) => l.entityType.equals(entityType));
    }
    if (entityId != null) {
      query.where((l) => l.entityId.equals(entityId));
    }
    if (shiftId != null) {
      query.where((l) => l.shiftId.equals(shiftId));
    }
    if (fromDate != null) {
      query.where((l) => l.createdAt.isBiggerOrEqualValue(fromDate));
    }
    if (toDate != null) {
      query.where((l) => l.createdAt.isSmallerOrEqualValue(toDate));
    }

    query
      ..orderBy([(l) => OrderingTerm.desc(l.createdAt)])
      ..limit(limit, offset: offset);

    return query.get();
  }

  /// Watch recent logs (for live updates on dashboard).
  Stream<List<ActivityLog>> watchRecentLogs(
      String restaurantId, {int limit = 20}) {
    return (select(activityLogs)
          ..where((l) => l.restaurantId.equals(restaurantId))
          ..orderBy([(l) => OrderingTerm.desc(l.createdAt)])
          ..limit(limit))
        .watch();
  }

  /// Get unsynced logs.
  Future<List<ActivityLog>> getUnsyncedLogs() {
    return (select(activityLogs)
          ..where((l) => l.syncStatus.equals('pending'))
          ..orderBy([(l) => OrderingTerm.asc(l.createdAt)])
          ..limit(100))
        .get();
  }

  /// Mark log as synced.
  Future<void> markLogSynced(String logId) {
    return (update(activityLogs)..where((l) => l.id.equals(logId))).write(
      const ActivityLogsCompanion(syncStatus: Value('synced')),
    );
  }

  /// Get log count by action type for a date range (for dashboard stats).
  Future<List<QueryRow>> getLogCountsByAction(
      String restaurantId, DateTime from, DateTime to) {
    return customSelect(
      'SELECT action, COUNT(*) AS count FROM activity_logs '
      'WHERE restaurant_id = ? AND created_at >= ? AND created_at <= ? '
      'GROUP BY action ORDER BY count DESC',
      variables: [
        Variable.withString(restaurantId),
        Variable.withDateTime(from),
        Variable.withDateTime(to),
      ],
    ).get();
  }
}
