/// ISIS MARKET — Inventory Management Screen (Owner)
///
/// Stock levels, low stock alerts, and ingredient tracking.
///
/// Reference: PDF Section 13
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/inventory_dao.dart';

/// Provider for inventory ingredients.
final inventoryProvider =
    FutureProvider<List<Ingredient>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];

  final db = ref.watch(appDatabaseProvider);
  final dao = InventoryDao(db);
  return dao.getAllIngredients(authState.restaurantId);
});

/// Low stock ingredients provider.
final lowStockProvider = FutureProvider<List<Ingredient>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];

  final db = ref.watch(appDatabaseProvider);
  final dao = InventoryDao(db);
  return dao.getLowStockIngredients(authState.restaurantId);
});

class InventoryManagementScreen extends ConsumerWidget {
  const InventoryManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inventoryAsync = ref.watch(inventoryProvider);
    final lowStockAsync = ref.watch(lowStockProvider);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textPrimary),
                  tooltip: 'Back',
                  onPressed: () => context.go(AppRoutes.ownerDashboard),
                ),
                const SizedBox(width: 8),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Inventory',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        )),
                    SizedBox(height: 4),
                    Text('Ingredient stock levels and tracking',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppTheme.textTertiary,
                        )),
                  ],
                ),
                const Spacer(),
                // Low stock alert badge
                lowStockAsync.when(
                  data: (items) {
                    if (items.isEmpty) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.error.withValues(alpha: 0.1),
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(
                            color: AppTheme.error.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.warning_amber_rounded,
                              size: 18, color: AppTheme.error),
                          const SizedBox(width: 8),
                          Text(
                            '${items.length} low stock items',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.error,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Inventory table
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: AppTheme.surfaceBg,
                  borderRadius:
                      BorderRadius.circular(AppTheme.radiusMd),
                  border: Border.all(color: AppTheme.borderColor),
                ),
                child: inventoryAsync.when(
                  data: (items) {
                    if (items.isEmpty) {
                      return const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.inventory_2_outlined,
                                size: 56, color: AppTheme.textTertiary),
                            SizedBox(height: 12),
                            Text('No ingredients tracked yet',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 16,
                                  color: AppTheme.textTertiary,
                                )),
                          ],
                        ),
                      );
                    }

                    return SingleChildScrollView(
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          AppTheme.primaryColor.withValues(alpha: 0.05),
                        ),
                        dataRowMinHeight: 52,
                        dataRowMaxHeight: 52,
                        columnSpacing: 20,
                        columns: const [
                          DataColumn(
                              label: Text('Ingredient', style: _headerStyle)),
                          DataColumn(
                              label: Text('Current Stock',
                                  style: _headerStyle),
                              numeric: true),
                          DataColumn(
                              label: Text('Min Stock',
                                  style: _headerStyle),
                              numeric: true),
                          DataColumn(
                              label: Text('Unit', style: _headerStyle)),
                          DataColumn(
                              label: Text('Status', style: _headerStyle)),
                        ],
                        rows: items.map((item) {
                          final isLow = item.currentStock <=
                              (item.minStock);

                          return DataRow(cells: [
                            DataCell(Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary,
                              ),
                            )),
                            DataCell(Text(
                              item.currentStock.toStringAsFixed(1),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: isLow
                                    ? AppTheme.error
                                    : AppTheme.textPrimary,
                              ),
                            )),
                            DataCell(Text(
                              (item.minStock).toStringAsFixed(1),
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                color: AppTheme.textSecondary,
                              ),
                            )),
                            DataCell(Text(
                              item.unit,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                color: AppTheme.textSecondary,
                              ),
                            )),
                            DataCell(Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isLow
                                    ? AppTheme.error.withValues(alpha: 0.1)
                                    : AppTheme.success.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                isLow ? 'LOW STOCK' : 'OK',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      isLow ? AppTheme.error : AppTheme.success,
                                ),
                              ),
                            )),
                          ]);
                        }).toList(),
                      ),
                    );
                  },
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(
                    child: Text('Error: $e',
                        style: const TextStyle(color: AppTheme.error)),
                  ),
                ),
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
