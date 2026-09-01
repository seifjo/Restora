/// ISIS MARKET — Cashier POS Screen
///
/// The main point-of-sale screen with:
/// - Left: Category tabs + Product grid
/// - Right: Cart panel with totals
/// - Bottom: Order type selector
///
/// Reference: PDF Section 3 (Cashier Screen), Section 5, Section 6
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/shift_dao.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/storage/secure_storage_service.dart';
import 'package:isis_market/features/cashier/presentation/widgets/cart_panel.dart';
import 'package:isis_market/features/cashier/presentation/widgets/product_grid.dart';
import 'package:isis_market/features/cashier/presentation/widgets/category_tabs.dart';
import 'package:isis_market/features/cashier/presentation/widgets/pos_top_bar.dart';

/// Active category selection provider.
final selectedCategoryProvider = StateProvider<String?>((ref) => null);

/// Active shift ID provider — loaded on POS screen init.
final activeShiftProvider = StateProvider<String?>((ref) => null);

class CashierPosScreen extends ConsumerStatefulWidget {
  const CashierPosScreen({super.key});

  @override
  ConsumerState<CashierPosScreen> createState() => _CashierPosScreenState();
}

class _CashierPosScreenState extends ConsumerState<CashierPosScreen> {
  @override
  void initState() {
    super.initState();
    _loadActiveShift();
  }

  Future<void> _loadActiveShift() async {
    try {
      final authState = ref.read(authStateProvider);
      if (authState is! Authenticated) return;

      final db = ref.read(appDatabaseProvider);
      final shiftDao = ShiftDao(db);
      final deviceId =
          await ref.read(secureStorageProvider).getOrCreateDeviceId();

      final shift =
          await shiftDao.getActiveShift(authState.userId, deviceId);

      if (shift != null) {
        ref.read(activeShiftProvider.notifier).state = shift.id;
      } else {
        // No active shift → redirect to shift opening
        if (mounted) {
          context.go(AppRoutes.cashierShift);
        }
      }
    } catch (e) {
      AppLogger.instance.warning('Failed to load active shift: $e',
          tag: 'CashierPOS');
      if (mounted) {
        context.go(AppRoutes.cashierShift);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final shiftId = ref.watch(activeShiftProvider);

    if (shiftId == null) {
      return const Scaffold(
        backgroundColor: AppTheme.scaffoldBg,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Column(
        children: [
          // Top bar
          const PosTopBar(),

          // Main content: products + cart
          Expanded(
            child: Row(
              children: [
                // Left: Categories + Products (expanded)
                Expanded(
                  flex: 6,
                  child: Column(
                    children: [
                      // Category tabs
                      const CategoryTabs(),

                      // Product grid
                      const Expanded(child: ProductGrid()),
                    ],
                  ),
                ),

                // Divider
                Container(
                  width: 1,
                  color: AppTheme.borderColor,
                ),

                // Right: Cart panel (fixed width)
                const SizedBox(
                  width: 380,
                  child: CartPanel(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
