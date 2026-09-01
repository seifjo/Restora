/// ISIS MARKET — Main Drift Database
///
/// Aggregates all 31 tables and provides the database connection.
/// Uses SQLite via sqlite3_flutter_libs for Windows.
///
/// This file is the entry point for Drift code generation.
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/database/daos/activity_log_dao.dart';
import 'package:isis_market/core/database/daos/inventory_dao.dart';
import 'package:isis_market/core/database/daos/order_dao.dart';
import 'package:isis_market/core/database/daos/print_dao.dart';
import 'package:isis_market/core/database/daos/product_dao.dart';
import 'package:isis_market/core/database/daos/shift_dao.dart';
import 'package:isis_market/core/database/daos/sync_dao.dart';
import 'package:isis_market/core/database/daos/rider_dao.dart';
import 'package:isis_market/core/database/tables/activity_log_tables.dart';
import 'package:isis_market/core/database/tables/core_tables.dart';
import 'package:isis_market/core/database/tables/inventory_tables.dart';
import 'package:isis_market/core/database/tables/order_tables.dart';
import 'package:isis_market/core/database/tables/printing_tables.dart';
import 'package:isis_market/core/database/tables/product_tables.dart';
import 'package:isis_market/core/database/tables/rider_tables.dart';
import 'package:isis_market/core/database/tables/shift_tables.dart';
import 'package:isis_market/core/database/tables/sync_tables.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

part 'app_database.g.dart';

/// The main application database.
///
/// All 31 tables from the ISIS MARKET specification are included:
/// - Core: restaurants, branches, profiles, roles, permissions, role_permissions, user_permissions, devices
/// - Products: categories, products, product_options, restaurant_tables
/// - Orders: orders, order_items, payments
/// - Shifts: shifts, cash_movements
/// - Audit: activity_logs
/// - Printing: printers, printer_routes, print_jobs
/// - Inventory: ingredients, recipes, inventory_movements, suppliers, purchases, purchase_items, waste
/// - System: sync_queue, backups
@DriftDatabase(
  tables: [
    // Core
    Restaurants,
    Branches,
    Profiles,
    Roles,
    Permissions,
    RolePermissions,
    UserPermissions,
    Devices,
    // Products
    Categories,
    Products,
    ProductOptions,
    RestaurantTables,
    // Orders
    Orders,
    OrderItems,
    Payments,
    // Shifts
    Shifts,
    CashMovements,
    // Audit
    ActivityLogs,
    // Printing
    Printers,
    PrinterRoutes,
    PrintJobs,
    // Inventory
    Ingredients,
    Recipes,
    InventoryMovements,
    Suppliers,
    Purchases,
    PurchaseItems,
    Waste,
    // Riders
    Riders,
    // System
    SyncQueue,
    Backups,
  ],
  daos: [
    OrderDao,
    ProductDao,
    ShiftDao,
    ActivityLogDao,
    SyncDao,
    PrintDao,
    InventoryDao,
    RiderDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// Constructor for testing with an in-memory database.
  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          AppLogger.instance.info(
            'Database created with schema version $schemaVersion',
            tag: 'AppDatabase',
          );
        },
        onUpgrade: (Migrator m, int from, int to) async {
          AppLogger.instance.info(
            'Database migration from v$from to v$to',
            tag: 'AppDatabase',
          );
          if (from < 3) {
            await _ensureDeliverySchema(m);
          }
          if (from < 4) {
            await _ensureRiderOnlineSchema();
          }
          if (from < 5) {
            await _ensurePlatformOrderSchema();
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');

          if (details.wasCreated) {
            AppLogger.instance.info(
              'First-time database setup complete',
              tag: 'AppDatabase',
            );
          }
        },
      );

  /// Idempotent: safe if some columns/tables already exist.
  Future<void> _ensureDeliverySchema(Migrator m) async {
    if (!await _tableExists('riders')) {
      await m.createTable(riders);
    }

    await _addColumnIfMissing(
      'orders',
      'rider_id',
      'TEXT NULL',
    );
    await _addColumnIfMissing(
      'orders',
      'delivery_address',
      'TEXT NULL',
    );
    await _addColumnIfMissing(
      'orders',
      'assigned_at',
      'INTEGER NULL',
    );
    await _addColumnIfMissing(
      'orders',
      'picked_up_at',
      'INTEGER NULL',
    );
    await _addColumnIfMissing(
      'orders',
      'delivered_at',
      'INTEGER NULL',
    );
    await _addColumnIfMissing(
      'products',
      'stock_quantity',
      'REAL NOT NULL DEFAULT 0.0',
    );
    final addedUpdatedAt = await _addColumnIfMissing(
      'restaurant_tables',
      'updated_at',
      'INTEGER NOT NULL DEFAULT 0',
    );
    if (addedUpdatedAt) {
      await customStatement(
        "UPDATE restaurant_tables SET updated_at = "
        "CAST(strftime('%s', 'now') AS INTEGER) WHERE updated_at = 0",
      );
    }
  }

  Future<void> _ensureRiderOnlineSchema() async {
    if (!await _tableExists('riders')) return;
    await _addColumnIfMissing(
      'riders',
      'is_online',
      'INTEGER NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(
      'riders',
      'online_at',
      'INTEGER NULL',
    );
  }

  Future<void> _ensurePlatformOrderSchema() async {
    await _addColumnIfMissing('orders', 'customer_id', 'TEXT NULL');
    await _addColumnIfMissing(
      'orders',
      'order_source',
      "TEXT NOT NULL DEFAULT 'pos'",
    );
    await _addColumnIfMissing(
      'orders',
      'delivery_fee',
      'REAL NOT NULL DEFAULT 0.0',
    );
    await _addColumnIfMissing(
      'orders',
      'coupon_discount',
      'REAL NOT NULL DEFAULT 0.0',
    );
    await _addColumnIfMissing('orders', 'coupon_code', 'TEXT NULL');
    await _addColumnIfMissing('orders', 'rejection_reason', 'TEXT NULL');
    await _addColumnIfMissing('orders', 'rejected_at', 'INTEGER NULL');
  }

  Future<bool> _tableExists(String name) async {
    final rows = await customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable<String>(name)],
    ).get();
    return rows.isNotEmpty;
  }

  Future<bool> _columnExists(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    return rows.any((r) => r.read<String>('name') == column);
  }

  /// Returns true when the column was newly added.
  Future<bool> _addColumnIfMissing(
    String table,
    String column,
    String sqlType,
  ) async {
    if (await _columnExists(table, column)) return false;
    await customStatement('ALTER TABLE $table ADD COLUMN $column $sqlType');
    AppLogger.instance.info(
      'Added column $table.$column',
      tag: 'AppDatabase',
    );
    return true;
  }

  /// Ensures the restaurant and profile records exist in the local database.
  /// Called after login so that all FK-constrained inserts succeed.
  Future<void> ensureLocalRecords({
    required String restaurantId,
    required String userId,
    required String email,
    required String displayName,
    required String role,
    String? restaurantName,
  }) async {
    await into(restaurants).insertOnConflictUpdate(
      RestaurantsCompanion.insert(
        id: restaurantId,
        name: restaurantName ?? 'Restaurant',
      ),
    );
    await into(profiles).insertOnConflictUpdate(
      ProfilesCompanion.insert(
        id: userId,
        restaurantId: restaurantId,
        email: email,
        displayName: displayName,
        role: role,
      ),
    );
    await ProductDao(this).ensureDefaultCatalog(restaurantId);
    AppLogger.instance.info(
      'Local records ensured for restaurant=$restaurantId, user=$userId',
      tag: 'AppDatabase',
    );
  }
}

/// Opens the SQLite database connection.
LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    // Ensure SQLite native libraries are loaded
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();

    // Database file location: AppData/database/isis_market.db
    final appDir = await getApplicationSupportDirectory();
    final dbDir = Directory(p.join(appDir.path, 'database'));
    if (!dbDir.existsSync()) {
      dbDir.createSync(recursive: true);
    }
    final dbFile = File(p.join(dbDir.path, 'isis_market.db'));

    AppLogger.instance.info(
      'Database path: ${dbFile.path}',
      tag: 'AppDatabase',
    );

    return NativeDatabase.createInBackground(
      dbFile,
      logStatements: false,
      setup: (database) {
        // WAL lets DB Browser for SQLite read while the app is running.
        database.execute('PRAGMA journal_mode=WAL;');
        database.execute('PRAGMA busy_timeout=5000;');
      },
    );
  });
}

/// Riverpod provider for the database singleton.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() => db.close());
  return db;
});
