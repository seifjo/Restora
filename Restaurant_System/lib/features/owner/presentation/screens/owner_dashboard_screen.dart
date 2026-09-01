/// ISIS MARKET — Owner Dashboard Screen
///
/// Main analytics dashboard showing KPIs, charts, recent activity,
/// and quick actions for restaurant management.
///
/// Reference: PDF Section 3 (Owner Panel)
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/auth/restaurant_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/order_dao.dart';
import 'package:isis_market/core/database/daos/activity_log_dao.dart';
import 'package:isis_market/core/database/daos/shift_dao.dart';
import 'package:intl/intl.dart';

/// Today's sales KPI provider.
final todaySalesProvider = FutureProvider<double>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return 0;

  final db = ref.watch(appDatabaseProvider);
  final dao = OrderDao(db);
  final now = DateTime.now();
  final startOfDay = DateTime(now.year, now.month, now.day);
  return dao.getTotalSales(authState.restaurantId, startOfDay, now);
});

/// Today's order count provider.
final todayOrderCountProvider = FutureProvider<int>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return 0;

  final db = ref.watch(appDatabaseProvider);
  final dao = OrderDao(db);
  final now = DateTime.now();
  final startOfDay = DateTime(now.year, now.month, now.day);
  return dao.getOrderCount(authState.restaurantId, startOfDay, now);
});

/// Recent activity logs provider.
final recentActivityProvider = StreamProvider<List<ActivityLog>>((ref) {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return const Stream.empty();

  final db = ref.watch(appDatabaseProvider);
  final dao = ActivityLogDao(db);
  return dao.watchRecentLogs(authState.restaurantId, limit: 10);
});

/// Active shifts count provider.
final activeShiftCountProvider = FutureProvider<int>((ref) async {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return 0;

  final db = ref.watch(appDatabaseProvider);
  final dao = ShiftDao(db);
  final activeShifts = await dao.getActiveShiftsForRestaurant(
    authState.restaurantId,
  );
  return activeShifts.length;
});

class OwnerDashboardScreen extends ConsumerWidget {
  const OwnerDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authStateProvider);
    final userName = authState is Authenticated
        ? authState.displayName
        : 'Owner';

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Greeting
            _GreetingHeader(name: userName),
            const SizedBox(height: 28),

            // KPI Cards Row
            const _KpiCardsRow(),
            const SizedBox(height: 28),

            // Content Row: Quick Actions + Recent Activity
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Quick Actions
                Expanded(flex: 3, child: _QuickActionsCard()),
                const SizedBox(width: 20),
                // Recent Activity
                const Expanded(flex: 4, child: _RecentActivityCard()),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Greeting Header
// ---------------------------------------------------------------------------

class _GreetingHeader extends StatelessWidget {
  const _GreetingHeader({required this.name});
  final String name;

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$_greeting, $name',
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              DateFormat('EEEE, MMMM d, yyyy').format(DateTime.now()),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 15,
                color: AppTheme.textTertiary,
              ),
            ),
          ],
        ),
        const Spacer(),
        // Refresh button
        Container(
          decoration: BoxDecoration(
            color: AppTheme.surfaceBg,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(color: AppTheme.borderColor),
          ),
          child: Consumer(
            builder: (context, ref, _) {
              return IconButton(
                icon: const Icon(
                  Icons.refresh_rounded,
                  color: AppTheme.textSecondary,
                ),
                onPressed: () {
                  ref.invalidate(todaySalesProvider);
                  ref.invalidate(todayOrderCountProvider);
                  ref.invalidate(recentActivityProvider);
                  ref.invalidate(activeShiftCountProvider);
                  ref.invalidate(currentRestaurantProvider);
                },
                tooltip: 'Refresh Data',
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// KPI Cards Row
// ---------------------------------------------------------------------------

class _KpiCardsRow extends ConsumerWidget {
  const _KpiCardsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todaySales = ref.watch(todaySalesProvider);
    final todayOrders = ref.watch(todayOrderCountProvider);

    return Row(
      children: [
        Expanded(
          child: _KpiCard(
            title: "Today's Sales",
            value: todaySales.when(
              data: (v) => '\$${v.toStringAsFixed(2)}',
              loading: () => '...',
              error: (_, __) => '--',
            ),
            icon: Icons.attach_money_rounded,
            iconColor: AppTheme.success,
            iconBgColor: AppTheme.success.withValues(alpha: 0.1),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _KpiCard(
            title: "Today's Orders",
            value: todayOrders.when(
              data: (v) => '$v',
              loading: () => '...',
              error: (_, __) => '--',
            ),
            icon: Icons.receipt_long_rounded,
            iconColor: AppTheme.primaryColor,
            iconBgColor: AppTheme.primaryColor.withValues(alpha: 0.1),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _KpiCard(
            title: 'Avg Order Value',
            value: todaySales.when(
              data: (sales) {
                final orders = todayOrders.valueOrNull ?? 1;
                final avg = orders > 0 ? sales / orders : 0;
                return '\$${avg.toStringAsFixed(2)}';
              },
              loading: () => '...',
              error: (_, __) => '--',
            ),
            icon: Icons.trending_up_rounded,
            iconColor: AppTheme.accentColor,
            iconBgColor: AppTheme.accentColor.withValues(alpha: 0.1),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _KpiCard(
            title: 'Active Shifts',
            value: ref
                .watch(activeShiftCountProvider)
                .when(
                  data: (v) => '$v',
                  loading: () => '...',
                  error: (_, __) => '--',
                ),
            icon: Icons.schedule_rounded,
            iconColor: AppTheme.warning,
            iconBgColor: AppTheme.warning.withValues(alpha: 0.1),
          ),
        ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;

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
              color: iconBgColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: AppTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quick Actions
// ---------------------------------------------------------------------------

class _QuickActionsCard extends StatelessWidget {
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
          const Text(
            'Quick Actions',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          _ActionButton(
            icon: Icons.fastfood_rounded,
            label: 'Manage Products',
            subtitle: 'Add, edit, or disable products',
            color: AppTheme.primaryColor,
            route: AppRoutes.ownerProducts,
          ),
          const SizedBox(height: 10),

          _ActionButton(
            icon: Icons.people_rounded,
            label: 'Manage Staff',
            subtitle: 'Add or edit team members',
            color: AppTheme.accentColor,
            route: AppRoutes.ownerStaff,
          ),
          const SizedBox(height: 10),

          _ActionButton(
            icon: Icons.analytics_rounded,
            label: 'View Reports',
            subtitle: 'Sales analytics and insights',
            color: AppTheme.success,
            route: AppRoutes.ownerReports,
          ),
          const SizedBox(height: 10),

          _ActionButton(
            icon: Icons.inventory_2_rounded,
            label: 'Inventory',
            subtitle: 'Stock levels and purchases',
            color: AppTheme.warning,
            route: AppRoutes.ownerInventory,
          ),
          const SizedBox(height: 10),

          _ActionButton(
            icon: Icons.backup_rounded,
            label: 'Create Backup',
            subtitle: 'Manual database backup',
            color: AppTheme.textSecondary,
            route: AppRoutes.ownerBackups,
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.route,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final String route;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        onTap: () {
          // Navigation will be wired per feature phase
          context.go(route);
        },
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(color: color.withValues(alpha: 0.1)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: color.withValues(alpha: 0.5),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recent Activity
// ---------------------------------------------------------------------------

class _RecentActivityCard extends ConsumerWidget {
  const _RecentActivityCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activityAsync = ref.watch(recentActivityProvider);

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
          const Row(
            children: [
              Icon(
                Icons.history_rounded,
                color: AppTheme.primaryColor,
                size: 20,
              ),
              SizedBox(width: 8),
              Text(
                'Recent Activity',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          activityAsync.when(
            data: (logs) {
              if (logs.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: Text(
                      'No recent activity',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                  ),
                );
              }

              return Column(
                children: logs.map((log) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _ActivityRow(log: log),
                  );
                }).toList(),
              );
            },
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, __) => const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  'Failed to load',
                  style: TextStyle(color: AppTheme.error),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.log});
  final ActivityLog log;

  IconData get _icon {
    return switch (log.action) {
      'CREATE' => Icons.add_circle_outline_rounded,
      'UPDATE' => Icons.edit_rounded,
      'DELETE' => Icons.delete_outline_rounded,
      'CANCEL' => Icons.cancel_outlined,
      'LOGIN' => Icons.login_rounded,
      'LOGOUT' => Icons.logout_rounded,
      'REFUND' => Icons.undo_rounded,
      'DISCOUNT' => Icons.discount_rounded,
      'BACKUP' => Icons.backup_rounded,
      _ => Icons.info_outline_rounded,
    };
  }

  Color get _iconColor {
    return switch (log.action) {
      'CREATE' => AppTheme.success,
      'DELETE' || 'CANCEL' => AppTheme.error,
      'REFUND' => AppTheme.warning,
      _ => AppTheme.textSecondary,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: _iconColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(_icon, size: 16, color: _iconColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                log.description ?? '${log.action} ${log.entityType}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textPrimary,
                ),
              ),
              Text(
                DateFormat('hh:mm a').format(log.createdAt),
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11,
                  color: AppTheme.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
