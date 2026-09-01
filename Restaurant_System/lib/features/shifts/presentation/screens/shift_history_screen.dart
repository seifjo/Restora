/// ISIS MARKET — Shift History Screen (Owner/Manager)
///
/// View past shifts with totals, variance, and status.
/// Managers/owners with shifts.manage can close open shifts.
///
/// Reference: PDF Section 11
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/shift_dao.dart';
import 'package:isis_market/core/permissions/permission_keys.dart';
import 'package:isis_market/core/permissions/permission_service.dart';
import 'package:intl/intl.dart';

final shiftHistoryProvider = FutureProvider<List<Shift>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];
  final db = ref.watch(appDatabaseProvider);
  return ShiftDao(db).getAllShifts(authState.restaurantId, limit: 100);
});

class ShiftHistoryScreen extends ConsumerWidget {
  const ShiftHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shiftsAsync = ref.watch(shiftHistoryProvider);
    final canClose = ref.watch(permissionProvider).hasPermission(
          PermissionKeys.shiftsManage,
        );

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
                  icon: const Icon(Icons.arrow_back_rounded,
                      color: AppTheme.textPrimary),
                  tooltip: 'Back',
                  onPressed: () => context.go(AppRoutes.ownerDashboard),
                ),
                const SizedBox(width: 8),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Shift History',
                        style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.textPrimary)),
                    SizedBox(height: 4),
                    Text('Past shift records and summaries',
                        style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            color: AppTheme.textTertiary)),
                  ],
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh_rounded,
                      color: AppTheme.textSecondary),
                  onPressed: () => ref.invalidate(shiftHistoryProvider),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: AppTheme.surfaceBg,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  border: Border.all(color: AppTheme.borderColor),
                ),
                child: shiftsAsync.when(
                  data: (shifts) {
                    if (shifts.isEmpty) {
                      return const Center(
                          child: Text('No shifts recorded',
                              style: TextStyle(
                                  fontFamily: 'Inter',
                                  color: AppTheme.textTertiary)));
                    }
                    return SingleChildScrollView(
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                            AppTheme.primaryColor.withValues(alpha: 0.05)),
                        columnSpacing: 16,
                        columns: [
                          const DataColumn(label: Text('Cashier', style: _h)),
                          const DataColumn(label: Text('Opened', style: _h)),
                          const DataColumn(label: Text('Closed', style: _h)),
                          const DataColumn(
                              label: Text('Sales', style: _h), numeric: true),
                          const DataColumn(
                              label: Text('Orders', style: _h), numeric: true),
                          const DataColumn(
                              label: Text('Variance', style: _h),
                              numeric: true),
                          const DataColumn(label: Text('Status', style: _h)),
                          if (canClose)
                            const DataColumn(label: Text('Action', style: _h)),
                        ],
                        rows: shifts.map((s) {
                          final variance = s.cashVariance ?? 0.0;
                          final isOpen =
                              s.status == 'open' || s.status == 'active';
                          return DataRow(cells: [
                            DataCell(Text(s.cashierId,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13,
                                    color: AppTheme.textPrimary))),
                            DataCell(Text(
                                DateFormat('MMM d, HH:mm').format(s.openedAt),
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    color: AppTheme.textSecondary))),
                            DataCell(Text(
                                s.closedAt != null
                                    ? DateFormat('MMM d, HH:mm')
                                        .format(s.closedAt!)
                                    : '—',
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    color: AppTheme.textSecondary))),
                            DataCell(Text(
                                '\$${s.totalSales.toStringAsFixed(2)}',
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.textPrimary))),
                            DataCell(Text('${s.totalOrders}',
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13,
                                    color: AppTheme.textSecondary))),
                            DataCell(Text(
                              '\$${variance.toStringAsFixed(2)}',
                              style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: variance == 0
                                      ? AppTheme.success
                                      : variance.abs() < 5
                                          ? AppTheme.warning
                                          : AppTheme.error),
                            )),
                            DataCell(_StatusBadge(status: s.status)),
                            if (canClose)
                              DataCell(
                                isOpen
                                    ? TextButton.icon(
                                        onPressed: () {
                                          context.go(
                                            '${AppRoutes.cashierCloseShift}?shiftId=${s.id}',
                                          );
                                        },
                                        icon: const Icon(
                                          Icons.lock_clock_rounded,
                                          size: 16,
                                          color: AppTheme.warning,
                                        ),
                                        label: const Text(
                                          'Close',
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.warning,
                                          ),
                                        ),
                                      )
                                    : const Text('—',
                                        style: TextStyle(
                                            color: AppTheme.textTertiary)),
                              ),
                          ]);
                        }).toList(),
                      ),
                    );
                  },
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(
                      child: Text('Error: $e',
                          style: const TextStyle(color: AppTheme.error))),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _h = TextStyle(
      fontFamily: 'Inter',
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: AppTheme.textTertiary,
      letterSpacing: 0.5);
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});
  final String status;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'open' || 'active' => AppTheme.success,
      'closed' => AppTheme.textTertiary,
      'requires_approval' => AppTheme.warning,
      _ => AppTheme.textTertiary,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(status.toUpperCase(),
          style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color)),
    );
  }
}
