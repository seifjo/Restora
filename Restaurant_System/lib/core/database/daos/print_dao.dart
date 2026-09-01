/// ISIS MARKET — Print Jobs & Inventory DAOs
///
/// Remaining DAOs for printing, inventory, and core entity management.
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/tables/printing_tables.dart';

part 'print_dao.g.dart';

// ---------------------------------------------------------------------------
// Print Jobs DAO
// ---------------------------------------------------------------------------

@DriftAccessor(tables: [PrintJobs, Printers, PrinterRoutes])
class PrintDao extends DatabaseAccessor<AppDatabase> with _$PrintDaoMixin {
  PrintDao(super.db);

  /// Insert a print job.
  Future<void> insertPrintJob(PrintJobsCompanion job) {
    return into(printJobs).insert(job);
  }

  /// Get queued/failed print jobs ready for processing.
  Future<List<PrintJob>> getPendingJobs() {
    return (select(printJobs)
          ..where((j) => j.status.isIn(['queued', 'failed']))
          ..where((j) => j.attempts.isSmallerThan(j.maxAttempts))
          ..orderBy([(j) => OrderingTerm.asc(j.createdAt)]))
        .get();
  }

  /// Get print jobs for a specific order.
  Future<List<PrintJob>> getJobsForOrder(String orderId) {
    return (select(printJobs)
          ..where((j) => j.orderId.equals(orderId))
          ..orderBy([(j) => OrderingTerm.asc(j.createdAt)]))
        .get();
  }

  /// Watch pending jobs count.
  Stream<int> watchPendingJobCount() {
    return customSelect(
      'SELECT COUNT(*) AS cnt FROM print_jobs WHERE status IN (\'queued\', \'failed\')',
      readsFrom: {printJobs},
    ).watchSingle().map((row) => row.read<int>('cnt'));
  }

  /// Update job status.
  Future<void> updateJobStatus(String jobId, String status, {String? error}) {
    return (update(printJobs)..where((j) => j.id.equals(jobId))).write(
      PrintJobsCompanion(
        status: Value(status),
        lastError: Value(error),
        attempts: status == 'failed'
            ? const Value.absent() // Will increment below
            : const Value.absent(),
        printedAt: status == 'printed' ? Value(DateTime.now()) : const Value.absent(),
      ),
    );
  }

  /// Increment attempt count and mark as failed.
  Future<void> markJobFailed(String jobId, String error) async {
    await customStatement(
      'UPDATE print_jobs SET status = \'failed\', attempts = attempts + 1, last_error = ? WHERE id = ?',
      [Variable.withString(error), Variable.withString(jobId)],
    );
  }

  /// Mark job as printed.
  Future<void> markJobPrinted(String jobId) {
    return (update(printJobs)..where((j) => j.id.equals(jobId))).write(
      PrintJobsCompanion(
        status: const Value('printed'),
        printedAt: Value(DateTime.now()),
      ),
    );
  }

  // --- Printers ---

  /// Get all configured printers.
  Future<List<Printer>> getAllPrinters(String restaurantId) {
    return (select(printers)
          ..where((p) => p.restaurantId.equals(restaurantId)))
        .get();
  }

  /// Get active printers.
  Future<List<Printer>> getActivePrinters(String restaurantId) {
    return (select(printers)
          ..where((p) =>
              p.restaurantId.equals(restaurantId) &
              p.status.equals('active')))
        .get();
  }

  /// Get default receipt printer.
  Future<Printer?> getDefaultReceiptPrinter(String restaurantId) {
    return (select(printers)
          ..where((p) =>
              p.restaurantId.equals(restaurantId) &
              p.printerType.equals('receipt') &
              p.isDefault.equals(true)))
        .getSingleOrNull();
  }

  /// Get kitchen printer for a category/product.
  Future<Printer?> getKitchenPrinter(String restaurantId, {String? categoryId}) async {
    if (categoryId != null) {
      // Check for specific category routing
      final routes = await (select(printerRoutes)
            ..where((r) =>
                r.routeType.equals('category') &
                r.routeValue.equals(categoryId)))
          .get();

      if (routes.isNotEmpty) {
        return (select(printers)
              ..where((p) => p.id.equals(routes.first.printerId)))
            .getSingleOrNull();
      }
    }

    // Fallback to default kitchen printer
    return (select(printers)
          ..where((p) =>
              p.restaurantId.equals(restaurantId) &
              p.printerType.equals('kitchen') &
              p.isDefault.equals(true)))
        .getSingleOrNull();
  }

  Future<void> insertPrinter(PrintersCompanion printer) {
    return into(printers).insert(printer);
  }

  Future<void> updatePrinter(PrintersCompanion printer) {
    return (update(printers)..where((p) => p.id.equals(printer.id.value)))
        .write(printer);
  }

  Future<void> insertPrinterRoute(PrinterRoutesCompanion route) {
    return into(printerRoutes).insert(route);
  }
}
