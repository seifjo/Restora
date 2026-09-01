/// ISIS MARKET — Drift Database: Shift & Cash Movement Tables
///
/// Contains: shifts, cash_movements.
/// State machine: Open → Active → Closing → Closed / Requires Approval
///
/// Reference: PDF Sections 11, 26
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/tables/core_tables.dart';

// ---------------------------------------------------------------------------
// Shifts
// ---------------------------------------------------------------------------

class Shifts extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get cashierId => text().references(Profiles, #id)();
  TextColumn get deviceId => text()();

  // Opening
  RealColumn get openingCash => real()();
  DateTimeColumn get openedAt => dateTime().withDefault(currentDateAndTime)();

  // Closing
  RealColumn get closingCash => real().nullable()(); // Actual counted cash
  RealColumn get expectedCash => real().nullable()(); // Calculated expected
  RealColumn get cashVariance => real().nullable()(); // Difference
  TextColumn get varianceReason => text().nullable()();
  TextColumn get varianceApprovedBy => text().nullable()();
  DateTimeColumn get closedAt => dateTime().nullable()();

  // Shift totals (calculated at close)
  RealColumn get totalSales => real().withDefault(const Constant(0.0))();
  IntColumn get totalOrders => integer().withDefault(const Constant(0))();
  RealColumn get totalCashSales => real().withDefault(const Constant(0.0))();
  RealColumn get totalCardSales => real().withDefault(const Constant(0.0))();
  RealColumn get totalWalletSales => real().withDefault(const Constant(0.0))();
  RealColumn get totalOtherSales => real().withDefault(const Constant(0.0))();
  RealColumn get totalDiscounts => real().withDefault(const Constant(0.0))();
  RealColumn get totalRefunds => real().withDefault(const Constant(0.0))();
  IntColumn get totalCancellations => integer().withDefault(const Constant(0))();
  RealColumn get totalCashIn => real().withDefault(const Constant(0.0))();
  RealColumn get totalCashOut => real().withDefault(const Constant(0.0))();

  // State: open, active, closing, closed, requires_approval
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Cash Movements
// ---------------------------------------------------------------------------

/// Cash in/out movements during a shift (not related to sales).
class CashMovements extends Table {
  TextColumn get id => text()();
  TextColumn get shiftId => text().references(Shifts, #id)();
  TextColumn get cashierId => text().references(Profiles, #id)();
  TextColumn get type => text()(); // cash_in, cash_out
  RealColumn get amount => real()();
  TextColumn get reason => text()();
  TextColumn get approvedBy => text().nullable()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
