/// ISIS MARKET — Category Tabs
///
/// Horizontal scrollable category tabs for the POS product grid.
/// Includes an "All" category and colored chips.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/product_dao.dart';
import 'package:isis_market/features/cashier/presentation/screens/cashier_pos_screen.dart';

/// Provider for categories loaded from the database.
final categoriesProvider = FutureProvider<List<Category>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];

  final db = ref.watch(appDatabaseProvider);
  final dao = ProductDao(db);
  await dao.ensureDefaultCatalog(authState.restaurantId);
  return dao.getAllCategories(authState.restaurantId);
});

class CategoryTabs extends ConsumerWidget {
  const CategoryTabs({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final selectedCategory = ref.watch(selectedCategoryProvider);

    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(
        color: AppTheme.scaffoldBg,
        border: Border(
          bottom: BorderSide(color: AppTheme.borderColor, width: 0.5),
        ),
      ),
      child: categoriesAsync.when(
        data: (categories) {
          return ListView(
            scrollDirection: Axis.horizontal,
            children: [
              // "All" tab
              _CategoryChip(
                label: 'All',
                color: AppTheme.primaryColor,
                isSelected: selectedCategory == null,
                onTap: () {
                  ref.read(selectedCategoryProvider.notifier).state = null;
                },
              ),
              const SizedBox(width: 8),

              // Category chips
              ...categories.map((cat) {
                final chipColor = cat.color != null
                    ? Color(int.parse('FF${cat.color!.replaceFirst('#', '')}', radix: 16))
                    : AppTheme.accentColor;

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _CategoryChip(
                    label: cat.name,
                    color: chipColor,
                    isSelected: selectedCategory == cat.id,
                    onTap: () {
                      ref.read(selectedCategoryProvider.notifier).state =
                          cat.id;
                    },
                  ),
                );
              }),
            ],
          );
        },
        loading: () => const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
        error: (error, _) => Center(
          child: Text(
            'Failed to load categories',
            style: TextStyle(color: AppTheme.error, fontSize: 13),
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? color : color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(
              color: isSelected ? color : color.withValues(alpha: 0.2),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
