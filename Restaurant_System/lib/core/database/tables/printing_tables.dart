/// ISIS MARKET — Drift Database: Printing Tables
///
/// Print jobs with state machine: Queued → Printing → Printed / Failed → Retry
/// Printer configuration and routing rules.
///
/// Reference: PDF Sections 8, 26
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/tables/core_tables.dart';

// ---------------------------------------------------------------------------
// Printers
// ---------------------------------------------------------------------------

class Printers extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get branchId => text().nullable().references(Branches, #id)();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get printerType =>
      text()(); // receipt, kitchen, label
  TextColumn get connectionType =>
      text()(); // usb, network, bluetooth, windows_driver
  TextColumn get address =>
      text().nullable()(); // IP address, USB path, or Windows printer name
  IntColumn get port => integer().nullable()();
  IntColumn get paperWidth =>
      integer().withDefault(const Constant(80))(); // mm: 58 or 80
  BoolColumn get autoCut => boolean().withDefault(const Constant(true))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  TextColumn get status =>
      text().withDefault(const Constant('active'))(); // active, disabled, error
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get lastUsedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Printer Routes
// ---------------------------------------------------------------------------

/// Routes specific categories/products to specific printers.
/// E.g., "Drinks" category → "Bar Printer", "Food" → "Kitchen Printer"
class PrinterRoutes extends Table {
  TextColumn get id => text()();
  TextColumn get printerId => text().references(Printers, #id)();
  TextColumn get routeType =>
      text()(); // category, product, order_type
  TextColumn get routeValue =>
      text()(); // category_id, product_id, or order_type value
  IntColumn get copies => integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ---------------------------------------------------------------------------
// Print Jobs
// ---------------------------------------------------------------------------

/// Individual print jobs with retry state machine.
/// State: queued → printing → printed / failed → retry → printing
class PrintJobs extends Table {
  TextColumn get id => text()();
  TextColumn get restaurantId => text().references(Restaurants, #id)();
  TextColumn get printerId => text().nullable().references(Printers, #id)();
  TextColumn get orderId => text()(); // The order this job belongs to
  TextColumn get jobType =>
      text()(); // customer_receipt, kitchen_ticket, report, reprint
  TextColumn get content =>
      text()(); // Serialized print content (receipt/ticket data as JSON)
  TextColumn get status =>
      text().withDefault(const Constant('queued'))(); // queued, printing, printed, failed
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  IntColumn get maxAttempts => integer().withDefault(const Constant(3))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get scheduledAt =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get printedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
