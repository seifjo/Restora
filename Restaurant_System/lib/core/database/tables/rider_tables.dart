/// ISIS MARKET — Drift Database: Riders
///
/// Riders register with a permanent unique ID, then managers assign them
/// to a restaurant. Restaurant link is stored separately from Rider ID.
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/tables/core_tables.dart';

/// Rider profiles (independent of staff auth initially).
class Riders extends Table {
  /// Permanent unique Rider ID (never changes on restaurant assignment).
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  /// Null while UNASSIGNED; set when manager assigns to a restaurant.
  TextColumn get restaurantId =>
      text().nullable().references(Restaurants, #id)();
  /// UNASSIGNED | ACTIVE | DISABLED
  TextColumn get status =>
      text().withDefault(const Constant('UNASSIGNED'))();
  /// Rider opened shift / is available for new delivery assignments.
  BoolColumn get isOnline => boolean().withDefault(const Constant(false))();
  DateTimeColumn get onlineAt => dateTime().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get deviceId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get assignedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
