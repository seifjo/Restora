/// ISIS MARKET — Shift DAO
///
/// Data Access Object for shifts and cash movements.
///
/// Reference: PDF Section 11
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/tables/shift_tables.dart';

part 'shift_dao.g.dart';

@DriftAccessor(tables: [Shifts, CashMovements])
class ShiftDao extends DatabaseAccessor<AppDatabase> with _$ShiftDaoMixin {
  ShiftDao(super.db);

  // ---------------------------------------------------------------------------
  // Shifts
  // ---------------------------------------------------------------------------

  /// Get the currently open shift for a cashier/device.
  /// Returns the most recently opened shift when duplicates exist.
  Future<Shift?> getActiveShift(String cashierId, String deviceId) async {
    // Drift's getSingleOrNull can throw if the query returns more than one row
    // for any reason (e.g., unexpected duplicates / limit not applied as expected).
    // We still only need the newest shift, so we safely take the first row.
    final rows = await (select(shifts)
          ..where((s) =>
              s.cashierId.equals(cashierId) &
              s.deviceId.equals(deviceId) &
              s.status.isIn(['open', 'active']))
          ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  /// Get any open shift on this device (most recent if multiple).
  Future<Shift?> getActiveShiftOnDevice(String deviceId) async {
    final rows = await (select(shifts)
          ..where((s) =>
              s.deviceId.equals(deviceId) &
              s.status.isIn(['open', 'active']))
          ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  /// Watch the active shift.
  Stream<Shift?> watchActiveShift(
    String cashierId,
    String deviceId,
  ) {
    return (select(shifts)
          ..where((s) =>
              s.cashierId.equals(cashierId) &
              s.deviceId.equals(deviceId) &
              s.status.isIn(['open', 'active']))
          ..orderBy([(s) => OrderingTerm.desc(s.openedAt)])
          ..limit(1))
        .watchSingleOrNull();
  }

  /// Get shift by ID.
  Future<Shift?> getShiftById(String shiftId) {
    return (select(shifts)..where((s) => s.id.equals(shiftId)))
        .getSingleOrNull();
  }

  /// Get all currently active/open shifts for the restaurant.
  Future<List<Shift>> getActiveShiftsForRestaurant(String restaurantId) {
    return (select(shifts)
          ..where((s) =>
              s.restaurantId.equals(restaurantId) &
              s.status.isIn(['open', 'active'])))
        .get();
  }

  /// Get all shifts for a restaurant.
  Future<List<Shift>> getAllShifts(String restaurantId, {int? limit}) {
    final query = select(shifts)
      ..where((s) => s.restaurantId.equals(restaurantId))
      ..orderBy([(s) => OrderingTerm.desc(s.openedAt)]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Force-close any leftover open/active shifts for this cashier+device.
  /// Used when starting a new shift so orphaned rows cannot skip the opening screen.
  Future<int> forceCloseOpenShifts({
    required String cashierId,
    required String deviceId,
  }) {
    return (update(shifts)
          ..where((s) =>
              s.cashierId.equals(cashierId) &
              s.deviceId.equals(deviceId) &
              s.status.isIn(['open', 'active'])))
        .write(
      ShiftsCompanion(
        status: const Value('closed'),
        closedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Open a new shift.
  Future<void> openShift(ShiftsCompanion shift) {
    return into(shifts).insert(shift);
  }

  /// Close a shift with calculated totals.
  Future<void> closeShift({
    required String shiftId,
    required double closingCash,
    required double expectedCash,
    required double cashVariance,
    required double totalSales,
    required int totalOrders,
    required double totalCashSales,
    required double totalCardSales,
    required double totalWalletSales,
    required double totalOtherSales,
    required double totalDiscounts,
    required double totalRefunds,
    required int totalCancellations,
    required double totalCashIn,
    required double totalCashOut,
    String? varianceReason,
    String? varianceApprovedBy,
  }) {
    return (update(shifts)..where((s) => s.id.equals(shiftId))).write(
      ShiftsCompanion(
        closingCash: Value(closingCash),
        expectedCash: Value(expectedCash),
        cashVariance: Value(cashVariance),
        varianceReason: Value(varianceReason),
        varianceApprovedBy: Value(varianceApprovedBy),
        totalSales: Value(totalSales),
        totalOrders: Value(totalOrders),
        totalCashSales: Value(totalCashSales),
        totalCardSales: Value(totalCardSales),
        totalWalletSales: Value(totalWalletSales),
        totalOtherSales: Value(totalOtherSales),
        totalDiscounts: Value(totalDiscounts),
        totalRefunds: Value(totalRefunds),
        totalCancellations: Value(totalCancellations),
        totalCashIn: Value(totalCashIn),
        totalCashOut: Value(totalCashOut),
        status: const Value('closed'),
        closedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Update shift status (e.g., to 'requires_approval').
  Future<void> updateShiftStatus(String shiftId, String status) {
    return (update(shifts)..where((s) => s.id.equals(shiftId))).write(
      ShiftsCompanion(status: Value(status)),
    );
  }

  // ---------------------------------------------------------------------------
  // Cash Movements
  // ---------------------------------------------------------------------------

  /// Get cash movements for a shift.
  Future<List<CashMovement>> getCashMovements(String shiftId) {
    return (select(cashMovements)
          ..where((m) => m.shiftId.equals(shiftId))
          ..orderBy([(m) => OrderingTerm.desc(m.createdAt)]))
        .get();
  }

  /// Record a cash in/out movement.
  Future<void> insertCashMovement(CashMovementsCompanion movement) {
    return into(cashMovements).insert(movement);
  }

  /// Get total cash in for a shift.
  Future<double> getTotalCashIn(String shiftId) async {
    final result = await customSelect(
      'SELECT COALESCE(SUM(amount), 0) AS total FROM cash_movements '
      'WHERE shift_id = ? AND type = \'cash_in\'',
      variables: [Variable.withString(shiftId)],
    ).getSingle();
    return result.read<double>('total');
  }

  /// Get total cash out for a shift.
  Future<double> getTotalCashOut(String shiftId) async {
    final result = await customSelect(
      'SELECT COALESCE(SUM(amount), 0) AS total FROM cash_movements '
      'WHERE shift_id = ? AND type = \'cash_out\'',
      variables: [Variable.withString(shiftId)],
    ).getSingle();
    return result.read<double>('total');
  }

  /// Get a comprehensive shift summary for the closing screen.
  Future<Map<String, dynamic>> getShiftSummary(String shiftId) async {
    // Total sales and order count
    final salesResult = await customSelect(
      'SELECT COALESCE(SUM(total), 0) AS total_sales, COUNT(*) AS total_orders '
      'FROM orders WHERE shift_id = ? AND status != \'cancelled\' AND status != \'draft\'',
      variables: [Variable.withString(shiftId)],
    ).getSingle();

    // Sales by payment method
    final cashSalesResult = await customSelect(
      'SELECT COALESCE(SUM(p.amount - p.change), 0) AS cash_sales '
      'FROM payments p WHERE p.shift_id = ? AND p.method = \'cash\' AND p.status = \'paid\'',
      variables: [Variable.withString(shiftId)],
    ).getSingle();

    final cardSalesResult = await customSelect(
      'SELECT COALESCE(SUM(p.amount), 0) AS card_sales '
      'FROM payments p WHERE p.shift_id = ? AND p.method = \'card\' AND p.status = \'paid\'',
      variables: [Variable.withString(shiftId)],
    ).getSingle();

    final walletSalesResult = await customSelect(
      'SELECT COALESCE(SUM(p.amount), 0) AS wallet_sales '
      'FROM payments p WHERE p.shift_id = ? AND p.method = \'wallet\' AND p.status = \'paid\'',
      variables: [Variable.withString(shiftId)],
    ).getSingle();

    // Cash in/out
    final cashIn = await getTotalCashIn(shiftId);
    final cashOut = await getTotalCashOut(shiftId);

    // Discounts
    final discountResult = await customSelect(
      'SELECT COALESCE(SUM(discount_amount), 0) AS total_discounts '
      'FROM orders WHERE shift_id = ? AND status != \'cancelled\'',
      variables: [Variable.withString(shiftId)],
    ).getSingle();

    // Cancellations
    final cancelResult = await customSelect(
      'SELECT COUNT(*) AS total_cancellations '
      'FROM orders WHERE shift_id = ? AND status = \'cancelled\'',
      variables: [Variable.withString(shiftId)],
    ).getSingle();

    return {
      'total_sales': salesResult.read<double>('total_sales'),
      'total_orders': salesResult.read<int>('total_orders'),
      'cash_sales': cashSalesResult.read<double>('cash_sales'),
      'card_sales': cardSalesResult.read<double>('card_sales'),
      'wallet_sales': walletSalesResult.read<double>('wallet_sales'),
      'cash_in': cashIn,
      'cash_out': cashOut,
      'total_discounts': discountResult.read<double>('total_discounts'),
      'total_cancellations': cancelResult.read<int>('total_cancellations'),
    };
  }
}
