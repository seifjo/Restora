/// ISIS MARKET — Inventory DAO
///
/// Data Access Object for ingredients, recipes, inventory movements,
/// suppliers, purchases, and waste.
///
/// Reference: PDF Section 17
library;

import 'package:drift/drift.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/tables/inventory_tables.dart';

part 'inventory_dao.g.dart';

@DriftAccessor(tables: [
  Ingredients,
  Recipes,
  InventoryMovements,
  Suppliers,
  Purchases,
  PurchaseItems,
  Waste,
])
class InventoryDao extends DatabaseAccessor<AppDatabase>
    with _$InventoryDaoMixin {
  InventoryDao(super.db);

  // ---------------------------------------------------------------------------
  // Ingredients
  // ---------------------------------------------------------------------------

  Future<List<Ingredient>> getAllIngredients(String restaurantId) {
    return (select(ingredients)
          ..where((i) =>
              i.restaurantId.equals(restaurantId) & i.isActive.equals(true))
          ..orderBy([(i) => OrderingTerm.asc(i.name)]))
        .get();
  }

  Future<Ingredient?> getIngredientById(String ingredientId) {
    return (select(ingredients)..where((i) => i.id.equals(ingredientId)))
        .getSingleOrNull();
  }

  /// Get ingredients below minimum stock (low-stock alerts).
  Future<List<Ingredient>> getLowStockIngredients(String restaurantId) {
    return (select(ingredients)
          ..where((i) =>
              i.restaurantId.equals(restaurantId) &
              i.isActive.equals(true) &
              i.currentStock.isSmallerOrEqual(i.minStock))
          ..orderBy([(i) => OrderingTerm.asc(i.name)]))
        .get();
  }

  Stream<List<Ingredient>> watchLowStockIngredients(String restaurantId) {
    return (select(ingredients)
          ..where((i) =>
              i.restaurantId.equals(restaurantId) &
              i.isActive.equals(true) &
              i.currentStock.isSmallerOrEqual(i.minStock))
          ..orderBy([(i) => OrderingTerm.asc(i.name)]))
        .watch();
  }

  Future<void> insertIngredient(IngredientsCompanion ingredient) {
    return into(ingredients).insert(ingredient);
  }

  Future<void> updateIngredient(IngredientsCompanion ingredient) {
    return (update(ingredients)
          ..where((i) => i.id.equals(ingredient.id.value)))
        .write(ingredient);
  }

  /// Update stock level (called after movements).
  Future<void> updateStock(String ingredientId, double newStock) {
    return (update(ingredients)..where((i) => i.id.equals(ingredientId)))
        .write(IngredientsCompanion(
      currentStock: Value(newStock),
      updatedAt: Value(DateTime.now()),
    ));
  }

  // ---------------------------------------------------------------------------
  // Recipes
  // ---------------------------------------------------------------------------

  /// Get recipe (ingredient consumption) for a product.
  Future<List<Recipe>> getRecipeForProduct(String productId) {
    return (select(recipes)
          ..where((r) => r.productId.equals(productId)))
        .get();
  }

  Future<void> insertRecipe(RecipesCompanion recipe) {
    return into(recipes).insert(recipe);
  }

  Future<void> deleteRecipesForProduct(String productId) {
    return (delete(recipes)..where((r) => r.productId.equals(productId))).go();
  }

  // ---------------------------------------------------------------------------
  // Inventory Movements
  // ---------------------------------------------------------------------------

  /// Record an inventory movement and update stock.
  Future<void> recordMovement(
    InventoryMovementsCompanion movement,
    double newStock,
  ) async {
    await transaction(() async {
      await into(inventoryMovements).insert(movement);
      await updateStock(
          movement.ingredientId.value, newStock);
    });
  }

  /// Consume ingredients for an order (based on recipes).
  Future<void> consumeForOrder({
    required String restaurantId,
    required String orderId,
    required String userId,
    required Map<String, int> productQuantities, // productId → qty sold
  }) async {
    for (final entry in productQuantities.entries) {
      final recipeItems = await getRecipeForProduct(entry.key);
      for (final recipe in recipeItems) {
        final ingredient = await getIngredientById(recipe.ingredientId);
        if (ingredient == null) continue;

        final consumed = recipe.quantity * entry.value;
        final newStock = ingredient.currentStock - consumed;

        await into(inventoryMovements).insert(
          InventoryMovementsCompanion(
            id: Value(
                '${orderId}-${recipe.ingredientId}-${DateTime.now().microsecondsSinceEpoch}'),
            restaurantId: Value(restaurantId),
            ingredientId: Value(recipe.ingredientId),
            movementType: const Value('sale_consumption'),
            quantity: Value(-consumed),
            previousStock: Value(ingredient.currentStock),
            newStock: Value(newStock),
            referenceType: const Value('order'),
            referenceId: Value(orderId),
            userId: Value(userId),
          ),
        );
        await updateStock(recipe.ingredientId, newStock);
      }
    }
  }

  /// Get movements for an ingredient.
  Future<List<InventoryMovement>> getMovements(
    String ingredientId, {
    int limit = 50,
  }) {
    return (select(inventoryMovements)
          ..where((m) => m.ingredientId.equals(ingredientId))
          ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
          ..limit(limit))
        .get();
  }

  // ---------------------------------------------------------------------------
  // Suppliers
  // ---------------------------------------------------------------------------

  Future<List<Supplier>> getAllSuppliers(String restaurantId) {
    return (select(suppliers)
          ..where((s) => s.restaurantId.equals(restaurantId))
          ..orderBy([(s) => OrderingTerm.asc(s.name)]))
        .get();
  }

  Future<List<Supplier>> getActiveSuppliers(String restaurantId) {
    return (select(suppliers)
          ..where((s) =>
              s.restaurantId.equals(restaurantId) & s.isActive.equals(true))
          ..orderBy([(s) => OrderingTerm.asc(s.name)]))
        .get();
  }

  Future<void> insertSupplier(SuppliersCompanion supplier) {
    return into(suppliers).insert(supplier);
  }

  Future<void> updateSupplier(SuppliersCompanion supplier) {
    return (update(suppliers)
          ..where((s) => s.id.equals(supplier.id.value)))
        .write(supplier);
  }

  // ---------------------------------------------------------------------------
  // Purchases
  // ---------------------------------------------------------------------------

  Future<List<Purchase>> getAllPurchases(String restaurantId) {
    return (select(purchases)
          ..where((p) => p.restaurantId.equals(restaurantId))
          ..orderBy([(p) => OrderingTerm.desc(p.purchaseDate)]))
        .get();
  }

  Future<void> insertPurchase(PurchasesCompanion purchase) {
    return into(purchases).insert(purchase);
  }

  Future<void> insertPurchaseItems(List<PurchaseItemsCompanion> items) {
    return batch((b) => b.insertAll(purchaseItems, items));
  }

  Future<List<PurchaseItem>> getPurchaseItems(String purchaseId) {
    return (select(purchaseItems)
          ..where((i) => i.purchaseId.equals(purchaseId)))
        .get();
  }

  // ---------------------------------------------------------------------------
  // Waste
  // ---------------------------------------------------------------------------

  Future<void> recordWaste(WasteCompanion waste) async {
    await transaction(() async {
      await into(this.waste).insert(waste);
      final ingredient = await getIngredientById(waste.ingredientId.value);
      if (ingredient != null) {
        final newStock =
            ingredient.currentStock - waste.quantity.value;
        await updateStock(waste.ingredientId.value, newStock);
      }
    });
  }

  Future<List<WasteData>> getWasteRecords(
    String restaurantId, {
    DateTime? from,
    DateTime? to,
    int limit = 50,
  }) {
    final query = select(waste)
      ..where((w) => w.restaurantId.equals(restaurantId));
    if (from != null) {
      query.where((w) => w.createdAt.isBiggerOrEqualValue(from));
    }
    if (to != null) {
      query.where((w) => w.createdAt.isSmallerOrEqualValue(to));
    }
    query
      ..orderBy([(w) => OrderingTerm.desc(w.createdAt)])
      ..limit(limit);
    return query.get();
  }
}
