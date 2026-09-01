/// ISIS MARKET — Product & Category DAO
///
/// Data Access Object for products, categories, product options, tables.
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/tables/product_tables.dart';

part 'product_dao.g.dart';

@DriftAccessor(tables: [Categories, Products, ProductOptions, RestaurantTables])
class ProductDao extends DatabaseAccessor<AppDatabase>
    with _$ProductDaoMixin {
  ProductDao(super.db);

  // ---------------------------------------------------------------------------
  // Categories
  // ---------------------------------------------------------------------------

  Future<List<Category>> getAllCategories(String restaurantId) {
    return (select(categories)
          ..where((c) =>
              c.restaurantId.equals(restaurantId) & c.isActive.equals(true))
          ..orderBy([(c) => OrderingTerm.asc(c.sortOrder)]))
        .get();
  }

  /// Owner management: include inactive categories.
  Future<List<Category>> getCategoriesForManagement(String restaurantId) {
    return (select(categories)
          ..where((c) => c.restaurantId.equals(restaurantId))
          ..orderBy([(c) => OrderingTerm.asc(c.sortOrder)]))
        .get();
  }

  /// Seeds starter categories and tables when a restaurant has none.
  Future<void> ensureDefaultCatalog(String restaurantId) async {
    final existingCats = await (select(categories)
          ..where((c) => c.restaurantId.equals(restaurantId)))
        .get();
    if (existingCats.isEmpty) {
      const defaults = [
        ('mains', 'Mains', '#E8A838', 0),
        ('appetizers', 'Appetizers', '#26C6DA', 1),
        ('drinks', 'Drinks', '#60A5FA', 2),
        ('desserts', 'Desserts', '#F472B6', 3),
        ('sides', 'Sides', '#4ADE80', 4),
      ];
      for (final cat in defaults) {
        await into(categories).insert(
          CategoriesCompanion.insert(
            id: '$restaurantId-cat-${cat.$1}',
            restaurantId: restaurantId,
            name: cat.$2,
            color: Value(cat.$3),
            sortOrder: Value(cat.$4),
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }
    }

    final existingTables = await (select(restaurantTables)
          ..where((t) => t.restaurantId.equals(restaurantId)))
        .get();
    if (existingTables.isEmpty) {
      for (var i = 1; i <= 8; i++) {
        await into(restaurantTables).insert(
          RestaurantTablesCompanion.insert(
            id: '$restaurantId-table-$i',
            restaurantId: restaurantId,
            name: 'Table $i',
            capacity: Value(i <= 2 ? 2 : 4),
            section: const Value('Main Floor'),
            sortOrder: Value(i),
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }
    }
  }

  Stream<List<Category>> watchCategories(String restaurantId) {
    return (select(categories)
          ..where((c) =>
              c.restaurantId.equals(restaurantId) & c.isActive.equals(true))
          ..orderBy([(c) => OrderingTerm.asc(c.sortOrder)]))
        .watch();
  }

  Future<void> insertCategory(CategoriesCompanion category) {
    return into(categories).insert(category);
  }

  Future<void> updateCategory(CategoriesCompanion category) {
    return (update(categories)
          ..where((c) => c.id.equals(category.id.value)))
        .write(category);
  }

  Future<void> disableCategory(String categoryId) {
    return (update(categories)..where((c) => c.id.equals(categoryId)))
        .write(const CategoriesCompanion(
      isActive: Value(false),
      updatedAt: Value.absent(),
    ));
  }

  // ---------------------------------------------------------------------------
  // Products
  // ---------------------------------------------------------------------------

  Future<List<Product>> getAllProducts(String restaurantId) {
    return (select(products)
          ..where((p) =>
              p.restaurantId.equals(restaurantId) & p.isActive.equals(true))
          ..orderBy([(p) => OrderingTerm.asc(p.sortOrder)]))
        .get();
  }

  /// Products with [trackInventory] enabled (shown on Inventory dashboard).
  Future<List<Product>> getTrackedStockProducts(String restaurantId) {
    return (select(products)
          ..where((p) =>
              p.restaurantId.equals(restaurantId) &
              p.isActive.equals(true) &
              p.trackInventory.equals(true))
          ..orderBy([(p) => OrderingTerm.asc(p.name)]))
        .get();
  }

  Future<void> setProductStock(String productId, double quantity) {
    return (update(products)..where((p) => p.id.equals(productId))).write(
      ProductsCompanion(
        stockQuantity: Value(quantity),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Owner management: include disabled products.
  Future<List<Product>> getProductsForManagement(String restaurantId) {
    return (select(products)
          ..where((p) => p.restaurantId.equals(restaurantId))
          ..orderBy([(p) => OrderingTerm.asc(p.sortOrder)]))
        .get();
  }

  Future<List<Product>> getProductsByCategory(String categoryId) {
    return (select(products)
          ..where((p) =>
              p.categoryId.equals(categoryId) &
              p.isActive.equals(true) &
              p.isAvailable.equals(true))
          ..orderBy([(p) => OrderingTerm.asc(p.sortOrder)]))
        .get();
  }

  Stream<List<Product>> watchProductsByCategory(String categoryId) {
    return (select(products)
          ..where((p) =>
              p.categoryId.equals(categoryId) &
              p.isActive.equals(true) &
              p.isAvailable.equals(true))
          ..orderBy([(p) => OrderingTerm.asc(p.sortOrder)]))
        .watch();
  }

  Future<Product?> getProductById(String productId) {
    return (select(products)..where((p) => p.id.equals(productId)))
        .getSingleOrNull();
  }

  /// Search products by name (POS — active only).
  Future<List<Product>> searchProducts(
      String restaurantId, String query) {
    return (select(products)
          ..where((p) =>
              p.restaurantId.equals(restaurantId) &
              p.isActive.equals(true) &
              p.name.contains(query))
          ..limit(20))
        .get();
  }

  /// Search products by name (owner — includes disabled).
  Future<List<Product>> searchProductsForManagement(
    String restaurantId,
    String query, {
    String? categoryId,
  }) {
    final q = select(products)
      ..where((p) =>
          p.restaurantId.equals(restaurantId) & p.name.contains(query));
    if (categoryId != null) {
      q.where((p) => p.categoryId.equals(categoryId));
    }
    q.orderBy([(p) => OrderingTerm.asc(p.sortOrder)]);
    return q.get();
  }

  /// Products filtered by category (owner — includes disabled).
  Future<List<Product>> getProductsByCategoryForManagement(
      String categoryId) {
    return (select(products)
          ..where((p) => p.categoryId.equals(categoryId))
          ..orderBy([(p) => OrderingTerm.asc(p.sortOrder)]))
        .get();
  }

  /// Permanently remove a product from the catalog.
  /// Historical order lines keep snapshotted name/price; FK is relaxed briefly.
  Future<void> deleteProduct(String productId) async {
    await transaction(() async {
      await customStatement('PRAGMA foreign_keys = OFF');
      try {
        await (delete(productOptions)
              ..where((o) => o.productId.equals(productId)))
            .go();
        await customStatement(
          'DELETE FROM recipes WHERE product_id = ?',
          [Variable.withString(productId)],
        );
        await customStatement(
          "DELETE FROM printer_routes WHERE route_type = 'product' AND route_value = ?",
          [Variable.withString(productId)],
        );
        await (delete(products)..where((p) => p.id.equals(productId))).go();
      } finally {
        await customStatement('PRAGMA foreign_keys = ON');
      }
    });
  }

  Future<void> insertProduct(ProductsCompanion product) {
    return into(products).insert(product);
  }

  Future<void> updateProduct(ProductsCompanion product) {
    return (update(products)
          ..where((p) => p.id.equals(product.id.value)))
        .write(product);
  }

  /// Update product price with version increment for conflict resolution.
  Future<void> updateProductPrice(
      String productId, double newPrice, int currentVersion) {
    return (update(products)..where((p) => p.id.equals(productId)))
        .write(ProductsCompanion(
      price: Value(newPrice),
      version: Value(currentVersion + 1),
      updatedAt: Value(DateTime.now()),
    ));
  }

  Future<void> toggleProductAvailability(String productId, bool available) {
    return (update(products)..where((p) => p.id.equals(productId)))
        .write(ProductsCompanion(
      isAvailable: Value(available),
      updatedAt: Value(DateTime.now()),
    ));
  }

  /// Toggle product active/disabled status.
  Future<void> toggleProductActive(String productId, bool active) {
    return (update(products)..where((p) => p.id.equals(productId)))
        .write(ProductsCompanion(
      isActive: Value(active),
      updatedAt: Value(DateTime.now()),
    ));
  }

  // ---------------------------------------------------------------------------
  // Product Options / Modifiers
  // ---------------------------------------------------------------------------

  Future<List<ProductOption>> getProductOptions(String productId) {
    return (select(productOptions)
          ..where((o) =>
              o.productId.equals(productId) & o.isActive.equals(true))
          ..orderBy([(o) => OrderingTerm.asc(o.sortOrder)]))
        .get();
  }

  Future<void> insertProductOption(ProductOptionsCompanion option) {
    return into(productOptions).insert(option);
  }

  Future<void> updateProductOption(ProductOptionsCompanion option) {
    return (update(productOptions)
          ..where((o) => o.id.equals(option.id.value)))
        .write(option);
  }

  // ---------------------------------------------------------------------------
  // Restaurant Tables
  // ---------------------------------------------------------------------------

  Future<List<RestaurantTable>> getAllTables(String restaurantId) {
    return (select(restaurantTables)
          ..where((t) =>
              t.restaurantId.equals(restaurantId) &
              t.isActive.equals(true))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .get();
  }

  /// Tables selectable for new Dine-In orders (AVAILABLE only).
  Future<List<RestaurantTable>> getAvailableTables(String restaurantId) {
    return (select(restaurantTables)
          ..where((t) =>
              t.restaurantId.equals(restaurantId) &
              t.isActive.equals(true) &
              t.status.equals('available'))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .get();
  }

  Stream<List<RestaurantTable>> watchAvailableTables(String restaurantId) {
    return (select(restaurantTables)
          ..where((t) =>
              t.restaurantId.equals(restaurantId) &
              t.isActive.equals(true) &
              t.status.equals('available'))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .watch();
  }

  Stream<List<RestaurantTable>> watchTables(String restaurantId) {
    return (select(restaurantTables)
          ..where((t) =>
              t.restaurantId.equals(restaurantId) &
              t.isActive.equals(true))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .watch();
  }

  Future<void> updateTableStatus(String tableId, String status) {
    return (update(restaurantTables)..where((t) => t.id.equals(tableId)))
        .write(RestaurantTablesCompanion(
      status: Value(status),
      updatedAt: Value(DateTime.now()),
    ));
  }

  Future<void> insertTable(RestaurantTablesCompanion table) {
    return into(restaurantTables).insert(table);
  }

  Future<void> decrementProductStock(String productId, int quantity) async {
    final product = await (select(products)
          ..where((p) => p.id.equals(productId)))
        .getSingleOrNull();
    if (product == null || !product.trackInventory) return;
    final next = (product.stockQuantity - quantity).clamp(0.0, double.infinity);
    await (update(products)..where((p) => p.id.equals(productId))).write(
      ProductsCompanion(
        stockQuantity: Value(next.toDouble()),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }
}
