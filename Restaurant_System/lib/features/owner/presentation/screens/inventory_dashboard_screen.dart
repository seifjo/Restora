/// ISIS MARKET â€” Inventory Dashboard (Inventory Staff)
///
/// Professional inventory dashboard:
/// - Stock overview KPIs
/// - Low-stock alert list (receive / waste actions)
/// - Full ingredient table with search + status filter
///
/// Reference: PDF Section 13
library;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/inventory_dao.dart';
import 'package:isis_market/core/database/daos/product_dao.dart';
import 'package:isis_market/core/logging/activity_logger.dart';
import 'package:isis_market/core/permissions/permission_keys.dart';
import 'package:isis_market/core/permissions/permission_service.dart';
import 'package:uuid/uuid.dart';

final inventoryDashProvider = FutureProvider<List<Ingredient>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];
  final db = ref.watch(appDatabaseProvider);
  return InventoryDao(db).getAllIngredients(authState.restaurantId);
});

final lowStockDashProvider = FutureProvider<List<Ingredient>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];
  final db = ref.watch(appDatabaseProvider);
  return InventoryDao(db).getLowStockIngredients(authState.restaurantId);
});

final trackedProductsDashProvider = FutureProvider<List<Product>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];
  final db = ref.watch(appDatabaseProvider);
  return ProductDao(db).getTrackedStockProducts(authState.restaurantId);
});

final inventoryDashSearchProvider = StateProvider<String>((ref) => '');
final inventoryDashStatusProvider = StateProvider<String>((ref) => 'all'); // all|low|ok

class InventoryDashboardScreen extends ConsumerWidget {
  const InventoryDashboardScreen({super.key});

  bool _isLow(Ingredient i) => i.currentStock <= i.minStock;

  Future<void> _addIngredient(BuildContext context, WidgetRef ref) async {
    final auth = ref.read(authStateProvider);
    if (auth is! Authenticated) return;
    final canManage = ref.read(permissionProvider).hasPermission(
          PermissionKeys.inventoryManage,
        );
    if (!canManage) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No permission to manage inventory')),
      );
      return;
    }

    final nameCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: 'kg');
    final stockCtrl = TextEditingController(text: '0');
    final minCtrl = TextEditingController(text: '5');

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: const Text(
            'Add ingredient',
            style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    prefixIcon: Icon(Icons.inventory_2_outlined),
                  ),
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: unitCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Unit (kg, g, ml, pieceâ€¦)',
                    prefixIcon: Icon(Icons.straighten_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: stockCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Opening stock',
                    prefixIcon: Icon(Icons.add_circle_outline),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: minCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Low-stock minimum',
                    prefixIcon: Icon(Icons.warning_amber_outlined),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final unit = unitCtrl.text.trim();
                final stock = double.tryParse(
                        stockCtrl.text.trim().replaceAll(',', '.')) ??
                    0;
                final min = double.tryParse(
                        minCtrl.text.trim().replaceAll(',', '.')) ??
                    0;
                if (name.isEmpty || unit.isEmpty) return;

                final dao = InventoryDao(ref.read(appDatabaseProvider));
                final id = const Uuid().v4();
                await dao.insertIngredient(IngredientsCompanion.insert(
                  id: id,
                  restaurantId: auth.restaurantId,
                  name: name,
                  unit: unit,
                  currentStock: Value(stock),
                  minStock: Value(min),
                ));
                await ref.read(activityLoggerProvider).log(
                      action: 'CREATE',
                      entityType: 'ingredient',
                      entityId: id,
                      description: 'Added ingredient $name',
                    );
                if (ctx.mounted) Navigator.pop(ctx);
                ref.invalidate(inventoryDashProvider);
                ref.invalidate(lowStockDashProvider);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _adjustProductStock(
    BuildContext context,
    WidgetRef ref, {
    required Product product,
  }) async {
    final auth = ref.read(authStateProvider);
    if (auth is! Authenticated) return;
    final canManage = ref.read(permissionProvider).hasPermission(
          PermissionKeys.inventoryManage,
        );
    if (!canManage) return;

    final qtyCtrl = TextEditingController(
      text: product.stockQuantity.toStringAsFixed(0),
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceBg,
          title: Text('Set stock â€” ${product.name}'),
          content: TextField(
            controller: qtyCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Stock quantity'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final qty = double.tryParse(
                        qtyCtrl.text.trim().replaceAll(',', '.')) ??
                    0;
                await ProductDao(ref.read(appDatabaseProvider))
                    .setProductStock(product.id, qty);
                if (ctx.mounted) Navigator.pop(ctx);
                ref.invalidate(trackedProductsDashProvider);
                ref.invalidate(inventoryDashProvider);
                ref.invalidate(lowStockDashProvider);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _receiveStock(
    BuildContext context,
    WidgetRef ref, {
    required Ingredient ingredient,
  }) async {
    final auth = ref.read(authStateProvider);
    if (auth is! Authenticated) return;

    final canManage = ref.read(permissionProvider).hasPermission(
          PermissionKeys.inventoryManage,
        );
    if (!canManage) return;

    final qtyCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setState) {
            final parsed = double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.'));
            final hasQty = parsed != null && parsed > 0;
            return AlertDialog(
              backgroundColor: AppTheme.surfaceBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              ),
              title: const Text(
                'Receive stock',
                style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
              ),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${ingredient.name}\nCurrent: ${ingredient.currentStock.toStringAsFixed(1)} ${ingredient.unit} (Min: ${ingredient.minStock.toStringAsFixed(1)})',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Quantity to add',
                        prefixIcon: Icon(Icons.add_circle_outline_rounded),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Reason (optional)',
                        prefixIcon: Icon(Icons.note_add_outlined),
                      ),
                    ),
                  ],
                ),
              ),
              actionsAlignment: MainAxisAlignment.center,
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: !hasQty
                      ? null
                      : () async {
                          final db = ref.read(appDatabaseProvider);
                          final dao = InventoryDao(db);

                          final qtyValue = double.parse(qtyCtrl.text.trim().replaceAll(',', '.'));
                          final previous = ingredient.currentStock;
                          final newStock = previous + qtyValue;

                          await dao.recordMovement(
                            InventoryMovementsCompanion(
                              id: Value(DateTime.now().microsecondsSinceEpoch.toString()),
                              restaurantId: Value(auth.restaurantId),
                              ingredientId: Value(ingredient.id),
                              movementType: const Value('purchase'),
                              quantity: Value(qtyValue),
                              previousStock: Value(previous),
                              newStock: Value(newStock),
                              unitCost: const Value.absent(),
                              referenceType: const Value.absent(),
                              referenceId: const Value.absent(),
                              reason: Value(
                                reasonCtrl.text.trim().isEmpty
                                    ? null
                                    : reasonCtrl.text.trim(),
                              ),
                              userId: Value(auth.userId),
                            ),
                            newStock,
                          );

                          await ref.read(activityLoggerProvider).log(
                            action: 'UPDATE',
                            entityType: 'inventory',
                            entityId: ingredient.id,
                            description:
                                'Received ${qtyValue.toStringAsFixed(1)} ${ingredient.unit} for ${ingredient.name}',
                          );

                          if (ctx.mounted) Navigator.pop(ctx);
                          ref.invalidate(inventoryDashProvider);
                          ref.invalidate(lowStockDashProvider);
                        },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _waste(
    BuildContext context,
    WidgetRef ref, {
    required Ingredient ingredient,
  }) async {
    final auth = ref.read(authStateProvider);
    if (auth is! Authenticated) return;

    final canManage = ref.read(permissionProvider).hasPermission(
          PermissionKeys.inventoryManage,
        );
    if (!canManage) return;

    final qtyCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setState) {
            final parsed = double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.'));
            final qtyOk = parsed != null && parsed > 0;
            final reasonOk = reasonCtrl.text.trim().isNotEmpty;
            return AlertDialog(
              backgroundColor: AppTheme.surfaceBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              ),
              title: const Text(
                'Waste / remove',
                style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
              ),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${ingredient.name}\nCurrent: ${ingredient.currentStock.toStringAsFixed(1)} ${ingredient.unit}',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Quantity to remove',
                        prefixIcon: Icon(Icons.delete_outline_rounded),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Reason',
                        prefixIcon: Icon(Icons.question_mark_outlined),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                ),
              ),
              actionsAlignment: MainAxisAlignment.center,
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: !(qtyOk && reasonOk)
                      ? null
                      : () async {
                          final db = ref.read(appDatabaseProvider);
                          final dao = InventoryDao(db);

                          final qtyValue = double.parse(qtyCtrl.text.trim().replaceAll(',', '.'));

                          await dao.recordWaste(
                            WasteCompanion(
                              id: Value(DateTime.now().microsecondsSinceEpoch.toString()),
                              restaurantId: Value(auth.restaurantId),
                              ingredientId: Value(ingredient.id),
                              quantity: Value(qtyValue),
                              reason: Value(reasonCtrl.text.trim()),
                              userId: Value(auth.userId),
                              syncStatus: const Value.absent(),
                            ),
                          );

                          await ref.read(activityLoggerProvider).log(
                            action: 'UPDATE',
                            entityType: 'inventory',
                            entityId: ingredient.id,
                            description:
                                'Waste ${qtyValue.toStringAsFixed(1)} ${ingredient.unit} for ${ingredient.name}',
                          );

                          if (ctx.mounted) Navigator.pop(ctx);
                          ref.invalidate(inventoryDashProvider);
                          ref.invalidate(lowStockDashProvider);
                        },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }
  List<Ingredient> _filterIngredients(
    List<Ingredient> items,
    String search,
    String status,
  ) {
    return items.where((i) {
      if (search.isNotEmpty && !i.name.toLowerCase().contains(search)) {
        return false;
      }
      if (status == 'low') return _isLow(i);
      if (status == 'ok') return !_isLow(i);
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canManage = ref.watch(permissionProvider).hasPermission(
          PermissionKeys.inventoryManage,
        );
    final search = ref.watch(inventoryDashSearchProvider).trim().toLowerCase();
    final status = ref.watch(inventoryDashStatusProvider);
    final inventoryAsync = ref.watch(inventoryDashProvider);
    final lowStockAsync = ref.watch(lowStockDashProvider);
    final trackedAsync = ref.watch(trackedProductsDashProvider);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Inventory',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Stock control for ingredients & tracked products',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppTheme.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (canManage)
                  FilledButton.icon(
                    onPressed: () => _addIngredient(context, ref),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add ingredient'),
                  ),
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh_rounded,
                      color: AppTheme.textSecondary),
                  onPressed: () {
                    ref.invalidate(inventoryDashProvider);
                    ref.invalidate(lowStockDashProvider);
                    ref.invalidate(trackedProductsDashProvider);
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            inventoryAsync.when(
              data: (allItems) {
                final products = trackedAsync.valueOrNull ?? [];
                final productOut =
                    products.where((p) => p.stockQuantity <= 0).length;
                final lowCount =
                    allItems.where(_isLow).length + productOut;
                final outCount = allItems
                        .where((i) => i.currentStock <= 0)
                        .length +
                    productOut;
                return Row(
                  children: [
                    Expanded(
                      child: _KpiCard(
                        title: 'Total Ingredients',
                        value: '${allItems.length}',
                        icon: Icons.inventory_2_rounded,
                        iconColor: AppTheme.primaryColor,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _KpiCard(
                        title: 'Low Stock',
                        value: '$lowCount',
                        icon: Icons.warning_amber_rounded,
                        iconColor: AppTheme.error,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _KpiCard(
                        title: 'Out of Stock',
                        value: '$outCount',
                        icon: Icons.remove_circle_outline_rounded,
                        iconColor: AppTheme.error,
                      ),
                    ),
                  ],
                );
              },
              loading: () => const SizedBox(height: 72),
              error: (_, __) => const SizedBox.shrink(),
            ),
            const SizedBox(height: 18),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 3,
                    child: _SectionCard(
                      title: 'All Ingredients',
                      subtitle: 'Add ingredients, then receive / waste stock',
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  decoration: InputDecoration(
                                    hintText: 'Search ingredient…',
                                    prefixIcon: const Icon(Icons.search_rounded,
                                        size: 18, color: AppTheme.textTertiary),
                                    filled: true,
                                    fillColor: AppTheme.inputBg,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(
                                          AppTheme.radiusSm),
                                      borderSide: const BorderSide(
                                          color: AppTheme.borderColor),
                                    ),
                                  ),
                                  onChanged: (v) => ref
                                      .read(inventoryDashSearchProvider.notifier)
                                      .state = v,
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 140,
                                child: DropdownButtonFormField<String>(
                                  value: status,
                                  dropdownColor: AppTheme.surfaceBg,
                                  decoration: InputDecoration(
                                    filled: true,
                                    fillColor: AppTheme.inputBg,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(
                                          AppTheme.radiusSm),
                                      borderSide: const BorderSide(
                                          color: AppTheme.borderColor),
                                    ),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'all', child: Text('All')),
                                    DropdownMenuItem(
                                        value: 'low', child: Text('Low')),
                                    DropdownMenuItem(
                                        value: 'ok', child: Text('OK')),
                                  ],
                                  onChanged: (v) => ref
                                      .read(inventoryDashStatusProvider.notifier)
                                      .state = v ?? 'all',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            child: inventoryAsync.when(
                              data: (items) {
                                final filtered =
                                    _filterIngredients(items, search, status);
                                if (filtered.isEmpty) {
                                  return Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text(
                                          'No ingredients yet.',
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            color: AppTheme.textTertiary,
                                          ),
                                        ),
                                        if (canManage) ...[
                                          const SizedBox(height: 12),
                                          FilledButton.icon(
                                            onPressed: () =>
                                                _addIngredient(context, ref),
                                            icon: const Icon(Icons.add_rounded),
                                            label: const Text('Add ingredient'),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                }
                                return SingleChildScrollView(
                                  child: DataTable(
                                    dataRowMinHeight: 56,
                                    dataRowMaxHeight: 64,
                                    headingRowColor: WidgetStateProperty.all(
                                      AppTheme.primaryColor
                                          .withValues(alpha: 0.05),
                                    ),
                                    columns: const [
                                      DataColumn(
                                          label: Text('Ingredient',
                                              style: _headerStyle)),
                                      DataColumn(
                                          label:
                                              Text('Stock', style: _headerStyle),
                                          numeric: true),
                                      DataColumn(
                                          label:
                                              Text('Min', style: _headerStyle),
                                          numeric: true),
                                      DataColumn(
                                          label: Text('Status',
                                              style: _headerStyle)),
                                      DataColumn(
                                          label: Text('Actions',
                                              style: _headerStyle)),
                                    ],
                                    rows: filtered.map((item) {
                                      final isLow = _isLow(item);
                                      return DataRow(cells: [
                                        DataCell(Text(item.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis)),
                                        DataCell(Text(
                                          '${item.currentStock.toStringAsFixed(1)} ${item.unit}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: isLow
                                                ? AppTheme.error
                                                : AppTheme.textPrimary,
                                          ),
                                        )),
                                        DataCell(Text(
                                            item.minStock.toStringAsFixed(1))),
                                        DataCell(Text(
                                          isLow ? 'LOW' : 'OK',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: isLow
                                                ? AppTheme.error
                                                : AppTheme.success,
                                          ),
                                        )),
                                        DataCell(Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: 'Receive',
                                              onPressed: canManage
                                                  ? () => _receiveStock(
                                                        context,
                                                        ref,
                                                        ingredient: item,
                                                      )
                                                  : null,
                                              icon: const Icon(
                                                  Icons.add_circle_rounded,
                                                  color: AppTheme.success,
                                                  size: 20),
                                            ),
                                            IconButton(
                                              tooltip: 'Waste',
                                              onPressed: canManage
                                                  ? () => _waste(
                                                        context,
                                                        ref,
                                                        ingredient: item,
                                                      )
                                                  : null,
                                              icon: const Icon(
                                                  Icons.delete_outline_rounded,
                                                  color: AppTheme.error,
                                                  size: 20),
                                            ),
                                          ],
                                        )),
                                      ]);
                                    }).toList(),
                                  ),
                                );
                              },
                              loading: () => const Center(
                                  child: CircularProgressIndicator()),
                              error: (e, _) => Center(
                                child: Text('Error: $e',
                                    style:
                                        const TextStyle(color: AppTheme.error)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 2,
                    child: Column(
                      children: [
                        Expanded(
                          child: _SectionCard(
                            title: 'Low Stock Alerts',
                            subtitle: 'Items at or below minimum',
                            child: lowStockAsync.when(
                              data: (lowItems) {
                                final lowProducts = (trackedAsync.valueOrNull ??
                                        [])
                                    .where((p) => p.stockQuantity <= 0)
                                    .toList();
                                if (lowItems.isEmpty && lowProducts.isEmpty) {
                                  return const Center(
                                    child: Text(
                                      'No low-stock items right now.',
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        color: AppTheme.textTertiary,
                                      ),
                                    ),
                                  );
                                }
                                return ListView(
                                  children: [
                                    ...lowItems.map(
                                      (item) => ListTile(
                                        title: Text(item.name,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        subtitle: Text(
                                          '${item.currentStock.toStringAsFixed(1)} / min ${item.minStock.toStringAsFixed(1)} ${item.unit}',
                                        ),
                                        trailing: IconButton(
                                          tooltip: 'Receive stock',
                                          onPressed: canManage
                                              ? () => _receiveStock(
                                                    context,
                                                    ref,
                                                    ingredient: item,
                                                  )
                                              : null,
                                          icon: const Icon(
                                              Icons.add_circle_rounded,
                                              color: AppTheme.success),
                                        ),
                                      ),
                                    ),
                                    ...lowProducts.map(
                                      (p) => ListTile(
                                        title: Text(p.name,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        subtitle: Text(
                                          'Product stock: ${p.stockQuantity.toStringAsFixed(0)}',
                                          style: const TextStyle(
                                              color: AppTheme.error),
                                        ),
                                        trailing: canManage
                                            ? IconButton(
                                                tooltip: 'Set stock',
                                                onPressed: () =>
                                                    _adjustProductStock(
                                                  context,
                                                  ref,
                                                  product: p,
                                                ),
                                                icon: const Icon(
                                                    Icons.edit_outlined),
                                              )
                                            : null,
                                      ),
                                    ),
                                  ],
                                );
                              },
                              loading: () => const Center(
                                  child: CircularProgressIndicator()),
                              error: (e, _) => Center(child: Text('$e')),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Expanded(
                          child: _SectionCard(
                            title: 'Tracked Products',
                            subtitle:
                                'Products with Track inventory enabled',
                            child: trackedAsync.when(
                              data: (products) {
                                if (products.isEmpty) {
                                  return const Center(
                                    child: Padding(
                                      padding: EdgeInsets.all(12),
                                      child: Text(
                                        'No tracked products yet.\nProducts → edit → enable Track inventory.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          color: AppTheme.textTertiary,
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                return ListView.separated(
                                  itemCount: products.length,
                                  separatorBuilder: (_, __) =>
                                      const Divider(height: 1),
                                  itemBuilder: (context, i) {
                                    final p = products[i];
                                    final low = p.stockQuantity <= 0;
                                    return ListTile(
                                      title: Text(p.name,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700)),
                                      subtitle: Text(
                                        'Stock: ${p.stockQuantity.toStringAsFixed(0)}',
                                        style: TextStyle(
                                          color: low
                                              ? AppTheme.error
                                              : AppTheme.textTertiary,
                                        ),
                                      ),
                                      trailing: canManage
                                          ? IconButton(
                                              tooltip: 'Set stock',
                                              icon: const Icon(
                                                  Icons.edit_outlined),
                                              onPressed: () =>
                                                  _adjustProductStock(
                                                context,
                                                ref,
                                                product: p,
                                              ),
                                            )
                                          : null,
                                    );
                                  },
                                );
                              },
                              loading: () => const Center(
                                  child: CircularProgressIndicator()),
                              error: (e, _) => Center(child: Text('$e')),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _headerStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: AppTheme.textTertiary,
    letterSpacing: 0.5,
  );
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.iconColor,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 20),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: AppTheme.textTertiary,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(child: child),
        ],
      ),
    );
  }
}
