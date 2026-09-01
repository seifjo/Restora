/// ISIS MARKET — Activity Logger
///
/// Writes audit entries to the local activity_logs table.
library;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/activity_log_dao.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/storage/secure_storage_service.dart';
import 'package:uuid/uuid.dart';

class ActivityLogger {
  ActivityLogger(this._ref);

  final Ref _ref;

  Future<void> log({
    required String action,
    required String entityType,
    String? entityId,
    String? description,
    String? beforeData,
    String? afterData,
    String? reason,
    String? shiftId,
  }) async {
    try {
      final auth = _ref.read(authStateProvider);
      if (auth is! Authenticated) return;

      final db = _ref.read(appDatabaseProvider);
      final deviceId =
          await _ref.read(secureStorageProvider).getOrCreateDeviceId();

      await ActivityLogDao(db).insertLog(
        ActivityLogsCompanion.insert(
          id: const Uuid().v4(),
          restaurantId: auth.restaurantId,
          userId: auth.userId,
          deviceId: deviceId,
          action: action,
          entityType: entityType,
          entityId: Value(entityId),
          description: Value(description),
          beforeData: Value(beforeData),
          afterData: Value(afterData),
          reason: Value(reason),
          shiftId: Value(shiftId),
        ),
      );
    } catch (e) {
      AppLogger.instance.warning(
        'Failed to write activity log: $e',
        tag: 'ActivityLogger',
      );
    }
  }
}

final activityLoggerProvider = Provider<ActivityLogger>((ref) {
  return ActivityLogger(ref);
});
