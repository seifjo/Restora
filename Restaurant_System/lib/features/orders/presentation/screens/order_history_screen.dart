/// ISIS MARKET — Order History Screen
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:isis_market/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/permissions/permission_keys.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/order_dao.dart';
import 'package:isis_market/core/platform/order_platform_service.dart';
import 'package:isis_market/core/sync/auto_sync_controller.dart';
import 'package:isis_market/features/orders/presentation/widgets/edit_order_dialog.dart';
import 'package:isis_market/features/orders/presentation/widgets/order_detail_dialog.dart';
import 'package:intl/intl.dart';

final orderSearchProvider = StateProvider<String>((ref) => '');

final orderListProvider = StreamProvider<List<Order>>((ref) {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return const Stream.empty();
  final db = ref.watch(appDatabaseProvider);
  return OrderDao(db).watchRecentOrders(authState.restaurantId, limit: 200);
});

final orderItemCountsProvider =
    FutureProvider<Map<String, int>>((ref) async {
  final orders = ref.watch(orderListProvider).valueOrNull ?? [];
  if (orders.isEmpty) return {};
  final db = ref.watch(appDatabaseProvider);
  return OrderDao(db).getItemCountsByOrderIds(orders.map((o) => o.id).toList());
});

class OrderHistoryScreen extends ConsumerWidget {
  const OrderHistoryScreen({super.key});

  bool _isOwnerView(Authenticated auth) =>
      auth.role == UserRole.owner || auth.role == UserRole.manager;

  bool _canEdit(Order order) =>
      order.status == 'confirmed' || order.status == 'preparing';

  Future<void> _acceptOrder(
    BuildContext context,
    WidgetRef ref,
    Order order,
  ) async {
    try {
      await ref.read(orderPlatformServiceProvider).acceptOrder(order.id);
      ref.invalidate(orderListProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Order #${order.orderNumber} accepted')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Accept failed: $e')),
        );
      }
    }
  }

  Future<void> _rejectOrder(
    BuildContext context,
    WidgetRef ref,
    Order order,
  ) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController();
        return AlertDialog(
          title: const Text('Reject order'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Reject'),
            ),
          ],
        );
      },
    );
    if (reason == null) return;

    try {
      await ref.read(orderPlatformServiceProvider).rejectOrder(
            order.id,
            reason: reason.isEmpty ? null : reason,
          );
      ref.invalidate(orderListProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Order #${order.orderNumber} rejected')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reject failed: $e')),
        );
      }
    }
  }

  List<Order> _filter(List<Order> orders, String query) {
    if (query.isEmpty) return orders;
    final q = query.toLowerCase();
    return orders.where((o) {
      return o.orderNumber.toString().contains(q) ||
          (o.customerName?.toLowerCase().contains(q) ?? false) ||
          o.status.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(orderListProvider);
    final search = ref.watch(orderSearchProvider);
    final itemCounts = ref.watch(orderItemCountsProvider).valueOrNull ?? {};
    final auth = ref.watch(authStateProvider);
    final isOwner = auth is Authenticated && _isOwnerView(auth);
    final isCashier = auth is Authenticated && auth.role == UserRole.cashier;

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
                  onPressed: () {
                    if (auth is Authenticated && auth.role == UserRole.cashier) {
                      context.go(AppRoutes.cashierPos);
                    } else {
                      context.go(AppRoutes.ownerDashboard);
                    }
                  },
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isCashier ? 'My Orders' : 'Order History',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isCashier
                          ? 'Search and edit open orders'
                          : 'View and manage past orders',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                SizedBox(
                  width: 260,
                  height: 40,
                  child: TextField(
                    style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: AppTheme.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Search #, customer, status…',
                      prefixIcon: const Icon(Icons.search_rounded,
                          color: AppTheme.textTertiary, size: 20),
                      filled: true,
                      fillColor: AppTheme.surfaceBg,
                      contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                        borderSide:
                            const BorderSide(color: AppTheme.borderColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusSm),
                        borderSide:
                            const BorderSide(color: AppTheme.borderColor),
                      ),
                    ),
                    onChanged: (v) =>
                        ref.read(orderSearchProvider.notifier).state = v,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh_rounded,
                      color: AppTheme.textSecondary),
                  onPressed: () {
                    ref.invalidate(orderListProvider);
                    ref.invalidate(orderItemCountsProvider);
                    ref.read(autoSyncProvider).syncNow();
                  },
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
                child: ordersAsync.when(
                  data: (orders) {
                    final filtered = _filter(orders, search);
                    if (filtered.isEmpty) {
                      return const Center(
                        child: Text('No orders found',
                            style: TextStyle(
                                fontFamily: 'Inter',
                                color: AppTheme.textTertiary)),
                      );
                    }
                    return SingleChildScrollView(
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          AppTheme.primaryColor.withValues(alpha: 0.05),
                        ),
                        dataRowMinHeight: 56,
                        dataRowMaxHeight: 64,
                        columnSpacing: 20,
                        columns: [
                          const DataColumn(
                              label: Text('#', style: _headerStyle)),
                          const DataColumn(
                              label: Text('Type', style: _headerStyle)),
                          const DataColumn(
                              label: Text('Items', style: _headerStyle),
                              numeric: true),
                          const DataColumn(
                              label: Text('Total', style: _headerStyle),
                              numeric: true),
                          const DataColumn(
                              label: Text('Status', style: _headerStyle)),
                          const DataColumn(
                              label: Text('Time', style: _headerStyle)),
                          if (isOwner || isCashier)
                            const DataColumn(
                                label: Text('Actions', style: _headerStyle)),
                        ],
                        rows: filtered.map((o) {
                          return DataRow(
                            onSelectChanged: isOwner
                                ? (_) => showOrderDetailDialog(context, ref, o)
                                : null,
                            cells: [
                              DataCell(Text('#${o.orderNumber}',
                                  style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.primaryColor))),
                              DataCell(Text(
                                  o.orderType.replaceAll('_', ' ').toUpperCase(),
                                  style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 12,
                                      color: AppTheme.textSecondary))),
                              DataCell(Text(
                                  '${itemCounts[o.id] ?? 0}',
                                  style: const TextStyle(
                                      fontFamily: 'Inter',
                                      color: AppTheme.textSecondary))),
                              DataCell(Text('\$${o.total.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary))),
                              DataCell(_OrderStatusBadge(status: o.status)),
                              DataCell(Text(
                                  DateFormat('hh:mm a').format(o.createdAt),
                                  style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 13,
                                      color: AppTheme.textTertiary))),
                              if (isOwner || isCashier)
                                DataCell(Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (o.status == 'pending' && isOwner) ...[
                                      IconButton(
                                        icon: const Icon(Icons.check_circle_outline,
                                            size: 18, color: AppTheme.success),
                                        tooltip: 'Accept order',
                                        onPressed: () => _acceptOrder(context, ref, o),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.cancel_outlined,
                                            size: 18, color: AppTheme.error),
                                        tooltip: 'Reject order',
                                        onPressed: () => _rejectOrder(context, ref, o),
                                      ),
                                    ],
                                    IconButton(
                                      icon: const Icon(Icons.visibility_outlined,
                                          size: 18,
                                          color: AppTheme.textSecondary),
                                      tooltip: 'Details',
                                      onPressed: () => showOrderDetailDialog(
                                          context, ref, o),
                                    ),
                                    if (_canEdit(o))
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined,
                                            size: 18,
                                            color: AppTheme.primaryColor),
                                        tooltip: 'Edit order',
                                        onPressed: () => showEditOrderDialog(
                                            context, ref, o),
                                      ),
                                  ],
                                )),
                            ],
                          );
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

  static const _headerStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: AppTheme.textTertiary,
    letterSpacing: 0.5,
  );
}

class _OrderStatusBadge extends StatelessWidget {
  const _OrderStatusBadge({required this.status});
  final String status;

  Color get _color => switch (status) {
        'draft' => AppTheme.textTertiary,
        'pending' => AppTheme.warning,
        'confirmed' => AppTheme.warning,
        'preparing' => AppTheme.primaryColor,
        'ready' => AppTheme.accentColor,
        'completed' => AppTheme.success,
        'delivered' => AppTheme.success,
        'rejected' => AppTheme.error,
        'cancelled' => AppTheme.error,
        _ => AppTheme.textTertiary,
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(status.toUpperCase(),
          style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: _color)),
    );
  }
}
