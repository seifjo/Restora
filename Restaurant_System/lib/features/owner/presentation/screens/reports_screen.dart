/// ISIS MARKET — Reports / Analytics Screen (Owner)
///
/// Shows sales analytics with date filtering, payment breakdown,
/// and top-selling products.
///
/// Reference: PDF Section 12
library;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/order_dao.dart';
import 'package:intl/intl.dart';

/// Selected date range for reports.
final reportDateRangeProvider = StateProvider<DateTimeRange>((ref) {
  final now = DateTime.now();
  return DateTimeRange(
    start: DateTime(now.year, now.month, now.day),
    end: now,
  );
});

/// Sales total for the selected range.
final reportSalesProvider = FutureProvider<double>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return 0;
  final range = ref.watch(reportDateRangeProvider);
  final db = ref.watch(appDatabaseProvider);
  final dao = OrderDao(db);
  return dao.getTotalSales(authState.restaurantId, range.start, range.end);
});

/// Order count for the selected range.
final reportOrderCountProvider = FutureProvider<int>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return 0;
  final range = ref.watch(reportDateRangeProvider);
  final db = ref.watch(appDatabaseProvider);
  final dao = OrderDao(db);
  return dao.getOrderCount(authState.restaurantId, range.start, range.end);
});

/// Sales by payment method.
final reportPaymentBreakdownProvider =
    FutureProvider<List<QueryRow>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];
  final range = ref.watch(reportDateRangeProvider);
  final db = ref.watch(appDatabaseProvider);
  final dao = OrderDao(db);
  return dao.getSalesByPaymentMethod(
      authState.restaurantId, range.start, range.end);
});

/// Top-selling products.
final reportTopProductsProvider =
    FutureProvider<List<QueryRow>>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return [];
  final range = ref.watch(reportDateRangeProvider);
  final db = ref.watch(appDatabaseProvider);
  final dao = OrderDao(db);
  return dao.getTopSellingProducts(
      authState.restaurantId, range.start, range.end);
});

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dateRange = ref.watch(reportDateRangeProvider);
    final salesAsync = ref.watch(reportSalesProvider);
    final ordersAsync = ref.watch(reportOrderCountProvider);
    final paymentAsync = ref.watch(reportPaymentBreakdownProvider);
    final topAsync = ref.watch(reportTopProductsProvider);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with date selector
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
                    Text('Reports & Analytics',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        )),
                    SizedBox(height: 4),
                    Text('Sales performance and insights',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          color: AppTheme.textTertiary,
                        )),
                  ],
                ),
                const Spacer(),
                // Date range buttons
                _DateRangeChip(
                  label: 'Today',
                  isSelected: _isToday(dateRange),
                  onTap: () {
                    final now = DateTime.now();
                    ref.read(reportDateRangeProvider.notifier).state =
                        DateTimeRange(
                      start: DateTime(now.year, now.month, now.day),
                      end: now,
                    );
                  },
                ),
                const SizedBox(width: 8),
                _DateRangeChip(
                  label: 'This Week',
                  isSelected: _isThisWeek(dateRange),
                  onTap: () {
                    final now = DateTime.now();
                    final weekStart =
                        now.subtract(Duration(days: now.weekday - 1));
                    ref.read(reportDateRangeProvider.notifier).state =
                        DateTimeRange(
                      start: DateTime(
                          weekStart.year, weekStart.month, weekStart.day),
                      end: now,
                    );
                  },
                ),
                const SizedBox(width: 8),
                _DateRangeChip(
                  label: 'This Month',
                  isSelected: _isThisMonth(dateRange),
                  onTap: () {
                    final now = DateTime.now();
                    ref.read(reportDateRangeProvider.notifier).state =
                        DateTimeRange(
                      start: DateTime(now.year, now.month, 1),
                      end: now,
                    );
                  },
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.date_range_rounded, size: 18),
                  label: Text(
                    '${DateFormat('MMM d').format(dateRange.start)} — ${DateFormat('MMM d').format(dateRange.end)}',
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 13),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textSecondary,
                    side: const BorderSide(color: AppTheme.borderColor),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                  ),
                  onPressed: () async {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                      initialDateRange: dateRange,
                    );
                    if (picked != null) {
                      ref.read(reportDateRangeProvider.notifier).state =
                          DateTimeRange(
                        start: DateTime(picked.start.year, picked.start.month,
                            picked.start.day),
                        end: DateTime(picked.end.year, picked.end.month,
                            picked.end.day, 23, 59, 59, 999),
                      );
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),

            // KPI Row
            Row(
              children: [
                Expanded(
                  child: _ReportKpiCard(
                    title: 'Total Sales',
                    value: salesAsync.when(
                      data: (v) => '\$${v.toStringAsFixed(2)}',
                      loading: () => '...',
                      error: (_, __) => '--',
                    ),
                    icon: Icons.attach_money_rounded,
                    color: AppTheme.success,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _ReportKpiCard(
                    title: 'Total Orders',
                    value: ordersAsync.when(
                      data: (v) => '$v',
                      loading: () => '...',
                      error: (_, __) => '--',
                    ),
                    icon: Icons.receipt_long_rounded,
                    color: AppTheme.primaryColor,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _ReportKpiCard(
                    title: 'Avg Order Value',
                    value: (salesAsync.isLoading || ordersAsync.isLoading)
                        ? '...'
                        : (() {
                            final sales = salesAsync.valueOrNull ?? 0;
                            final count = ordersAsync.valueOrNull ?? 0;
                            final avg = count > 0 ? sales / count : 0.0;
                            return '\$${avg.toStringAsFixed(2)}';
                          })(),
                    icon: Icons.trending_up_rounded,
                    color: AppTheme.accentColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Bottom row: Payment breakdown + Top products
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Payment breakdown
                Expanded(
                  child: _PaymentBreakdownCard(dataAsync: paymentAsync),
                ),
                const SizedBox(width: 20),
                // Top products
                Expanded(
                  child: _TopProductsCard(dataAsync: topAsync),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  bool _isToday(DateTimeRange range) {
    final now = DateTime.now();
    return range.start.year == now.year &&
        range.start.month == now.month &&
        range.start.day == now.day &&
        range.end.year == now.year &&
        range.end.month == now.month &&
        range.end.day == now.day;
  }

  bool _isThisWeek(DateTimeRange range) {
    final now = DateTime.now();
    final weekStart = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    return range.start.year == weekStart.year &&
        range.start.month == weekStart.month &&
        range.start.day == weekStart.day &&
        range.end.year == now.year &&
        range.end.month == now.month &&
        range.end.day == now.day;
  }

  bool _isThisMonth(DateTimeRange range) {
    final now = DateTime.now();
    return range.start.year == now.year &&
        range.start.month == now.month &&
        range.start.day == 1 &&
        range.end.year == now.year &&
        range.end.month == now.month &&
        range.end.day == now.day;
  }
}

class _DateRangeChip extends StatelessWidget {
  const _DateRangeChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? AppTheme.primaryColor.withValues(alpha: 0.15)
                : AppTheme.surfaceBg,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(
              color: isSelected ? AppTheme.primaryColor : AppTheme.borderColor,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? AppTheme.primaryColor : AppTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportKpiCard extends StatelessWidget {
  const _ReportKpiCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(
                  fontFamily: 'Inter', fontSize: 13, color: AppTheme.textTertiary,
                )),
                const SizedBox(height: 4),
                Text(value, style: const TextStyle(
                  fontFamily: 'Inter', fontSize: 24, fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentBreakdownCard extends StatelessWidget {
  const _PaymentBreakdownCard({required this.dataAsync});
  final AsyncValue<List<QueryRow>> dataAsync;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Payment Breakdown', style: TextStyle(
            fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          )),
          const SizedBox(height: 16),
          dataAsync.when(
            data: (rows) {
              if (rows.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text('No data', style: TextStyle(
                    fontFamily: 'Inter', color: AppTheme.textTertiary,
                  ))),
                );
              }
              return Column(
                children: rows.map((row) {
                  final method = row.read<String>('method');
                  final total = row.read<double>('total');
                  final color = switch (method) {
                    'cash' => AppTheme.success,
                    'card' => AppTheme.primaryColor,
                    'wallet' => AppTheme.accentColor,
                    _ => AppTheme.textSecondary,
                  };
                  final icon = switch (method) {
                    'cash' => Icons.money_rounded,
                    'card' => Icons.credit_card_rounded,
                    'wallet' => Icons.account_balance_wallet_rounded,
                    _ => Icons.payment_rounded,
                  };

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 36, height: 36,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(icon, size: 18, color: color),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            method.toUpperCase(),
                            style: const TextStyle(
                              fontFamily: 'Inter', fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '\$${total.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontFamily: 'Inter', fontSize: 16,
                            fontWeight: FontWeight.w700, color: color,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => const Text('Error',
                style: TextStyle(color: AppTheme.error)),
          ),
        ],
      ),
    );
  }
}

class _TopProductsCard extends StatelessWidget {
  const _TopProductsCard({required this.dataAsync});
  final AsyncValue<List<QueryRow>> dataAsync;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Top Selling Products', style: TextStyle(
            fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          )),
          const SizedBox(height: 16),
          dataAsync.when(
            data: (rows) {
              if (rows.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text('No data', style: TextStyle(
                    fontFamily: 'Inter', color: AppTheme.textTertiary,
                  ))),
                );
              }
              return Column(
                children: rows.asMap().entries.map((entry) {
                  final i = entry.key;
                  final row = entry.value;
                  final name = row.read<String>('product_name');
                  final qty = row.read<int>('total_qty');
                  final revenue = row.read<double>('total_revenue');

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        // Rank
                        Container(
                          width: 28, height: 28,
                          decoration: BoxDecoration(
                            color: i < 3
                                ? AppTheme.primaryColor.withValues(alpha: 0.1)
                                : AppTheme.inputBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Center(
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontFamily: 'Inter', fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: i < 3
                                    ? AppTheme.primaryColor
                                    : AppTheme.textTertiary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name, style: const TextStyle(
                                fontFamily: 'Inter', fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary,
                              )),
                              Text('$qty sold', style: const TextStyle(
                                fontFamily: 'Inter', fontSize: 12,
                                color: AppTheme.textTertiary,
                              )),
                            ],
                          ),
                        ),
                        Text(
                          '\$${revenue.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontFamily: 'Inter', fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => const Text('Error',
                style: TextStyle(color: AppTheme.error)),
          ),
        ],
      ),
    );
  }
}
