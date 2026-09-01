/// ISIS MARKET — Modifier / Product Options Management Screen (Owner)
///
/// Manages product option groups (sizes, extras, toppings) via the
/// ProductOptions table grouped by groupName.
///
/// Reference: PDF Section 8
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/product_dao.dart';

/// Grouped modifiers mapped by group name.
final modifierGroupsProvider =
    FutureProvider<Map<String, List<ProductOption>>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return {};

  final db = ref.watch(appDatabaseProvider);
  // Get all products, then all options
  final dao = ProductDao(db);
  final products = await dao.getAllProducts(authState.restaurantId);

  final allOptions = <ProductOption>[];
  for (final product in products) {
    final options = await dao.getProductOptions(product.id);
    allOptions.addAll(options);
  }

  // Group by groupName
  final grouped = <String, List<ProductOption>>{};
  for (final opt in allOptions) {
    grouped.putIfAbsent(opt.groupName, () => []).add(opt);
  }
  return grouped;
});

class ModifierManagementScreen extends ConsumerWidget {
  const ModifierManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(modifierGroupsProvider);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                    Text('Modifier Groups',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        )),
                    SizedBox(height: 4),
                    Text('Product options: sizes, extras, toppings',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppTheme.textTertiary,
                        )),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),

            Expanded(
              child: groupsAsync.when(
                data: (groups) {
                  if (groups.isEmpty) {
                    return const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.tune_rounded,
                              size: 56, color: AppTheme.textTertiary),
                          SizedBox(height: 12),
                          Text('No modifier groups yet',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 16,
                                color: AppTheme.textTertiary,
                              )),
                          SizedBox(height: 4),
                          Text(
                              'Add options to products (e.g. Size: S/M/L)',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                color: AppTheme.textTertiary,
                              )),
                        ],
                      ),
                    );
                  }

                  final groupNames = groups.keys.toList()..sort();

                  return ListView.separated(
                    itemCount: groupNames.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final name = groupNames[index];
                      final options = groups[name]!;
                      return _GroupCard(
                          groupName: name, options: options);
                    },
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
          ],
        ),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.groupName, required this.options});
  final String groupName;
  final List<ProductOption> options;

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
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppTheme.accentColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.tune_rounded,
                    color: AppTheme.accentColor, size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                groupName,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${options.length} options',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: options.map((opt) {
              return Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: opt.isActive
                      ? AppTheme.inputBg
                      : AppTheme.error.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: opt.isActive
                        ? AppTheme.borderColor
                        : AppTheme.error.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      opt.name,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: opt.isActive
                            ? AppTheme.textPrimary
                            : AppTheme.textTertiary,
                      ),
                    ),
                    if (opt.priceAdjustment != 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        '${opt.priceAdjustment > 0 ? '+' : ''}\$${opt.priceAdjustment.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: opt.priceAdjustment > 0
                              ? AppTheme.success
                              : AppTheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
