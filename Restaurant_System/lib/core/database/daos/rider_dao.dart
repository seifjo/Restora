/// ISIS MARKET — Rider DAO
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/tables/rider_tables.dart';

part 'rider_dao.g.dart';

@DriftAccessor(tables: [Riders])
class RiderDao extends DatabaseAccessor<AppDatabase> with _$RiderDaoMixin {
  RiderDao(super.db);

  Future<Rider?> getRiderById(String riderId) {
    return (select(riders)..where((r) => r.id.equals(riderId)))
        .getSingleOrNull();
  }

  Future<List<Rider>> getRidersForRestaurant(String restaurantId) {
    return (select(riders)
          ..where((r) =>
              r.restaurantId.equals(restaurantId) &
              r.status.equals('ACTIVE'))
          ..orderBy([(r) => OrderingTerm.asc(r.name)]))
        .get();
  }

  Future<List<Rider>> getAllRidersForRestaurant(String restaurantId) {
    return (select(riders)
          ..where((r) => r.restaurantId.equals(restaurantId))
          ..orderBy([(r) => OrderingTerm.asc(r.name)]))
        .get();
  }

  Stream<List<Rider>> watchRidersForRestaurant(String restaurantId) {
    return (select(riders)
          ..where((r) => r.restaurantId.equals(restaurantId))
          ..orderBy([(r) => OrderingTerm.asc(r.name)]))
        .watch();
  }

  Future<void> upsertRider(RidersCompanion rider) {
    return into(riders).insertOnConflictUpdate(rider);
  }

  Future<void> assignRiderToRestaurant({
    required String riderId,
    required String restaurantId,
  }) {
    return (update(riders)..where((r) => r.id.equals(riderId))).write(
      RidersCompanion(
        restaurantId: Value(restaurantId),
        status: const Value('ACTIVE'),
        assignedAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> setRiderOnline({
    required String riderId,
    required bool online,
  }) {
    return (update(riders)..where((r) => r.id.equals(riderId))).write(
      RidersCompanion(
        isOnline: Value(online),
        onlineAt: Value(online ? DateTime.now() : null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Pick an ACTIVE online rider (round-robin by onlineAt ascending).
  Future<Rider?> pickOnlineRider(String restaurantId) async {
    final list = await (select(riders)
          ..where((r) =>
              r.restaurantId.equals(restaurantId) &
              r.status.equals('ACTIVE') &
              r.isOnline.equals(true))
          ..orderBy([
            (r) => OrderingTerm.asc(r.onlineAt),
            (r) => OrderingTerm.asc(r.name),
          ]))
        .get();
    if (list.isEmpty) return null;
    final picked = list.first;
    // Rotate: bump onlineAt so next assignment prefers someone else.
    await (update(riders)..where((r) => r.id.equals(picked.id))).write(
      RidersCompanion(onlineAt: Value(DateTime.now())),
    );
    return picked;
  }

  Future<void> setRiderStatus(String riderId, String status) {
    return (update(riders)..where((r) => r.id.equals(riderId))).write(
      RidersCompanion(
        status: Value(status),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deactivateRider(String riderId) async {
    await setRiderStatus(riderId, 'DISABLED');
    await setRiderOnline(riderId: riderId, online: false);
  }

  Future<void> reactivateRider(String riderId) {
    return setRiderStatus(riderId, 'ACTIVE');
  }

  Future<void> unassignRider(String riderId) {
    return (update(riders)..where((r) => r.id.equals(riderId))).write(
      RidersCompanion(
        restaurantId: const Value(null),
        status: const Value('UNASSIGNED'),
        isOnline: const Value(false),
        onlineAt: const Value(null),
        assignedAt: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }
}
