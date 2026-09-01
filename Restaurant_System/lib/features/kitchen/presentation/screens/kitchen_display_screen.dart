/// ISIS MARKET — Kitchen Display Screen (KDS)
///
/// Real-time order display for kitchen staff.
/// Shows incoming orders with timer, status progression,
/// and color-coded urgency.
///
/// Reference: PDF Section 9
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/order_dao.dart';
import 'package:isis_market/core/logging/activity_logger.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/platform/kitchen_cloud_service.dart';
import 'package:isis_market/core/platform/order_platform_service.dart';
import 'package:isis_market/features/kitchen/presentation/widgets/restaurant_driver_chat_panel.dart';
import 'package:isis_market/core/sync/auto_sync_controller.dart';
import 'package:isis_market/core/sync/cloud_sync_service.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Kitchen orders — polled from Supabase (primary) with SQLite fallback.
final kitchenOrdersProvider = StreamProvider<List<Order>>((ref) {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return const Stream.empty();

  final cloud = ref.read(kitchenCloudServiceProvider);
  final restaurantId = authState.restaurantId;
  final db = ref.watch(appDatabaseProvider);

  late StreamController<List<Order>> controller;
  Timer? timer;
  var active = true;

  Future<void> poll() async {
    if (!active) return;
    List<Order> cloudOrders = [];
    try {
      final rows = await cloud.fetchCloudKitchenOrders(restaurantId);
      unawaited(cloud.syncKitchenOrders(restaurantId));
      cloudOrders = rows.map(orderFromCloudRow).toList();
    } catch (_) {}

    final local = await OrderDao(db).getAllOrders(restaurantId);
    final localKitchen = local
        .where((o) =>
            o.status == 'pending' ||
            o.status == 'confirmed' ||
            o.status == 'preparing' ||
            o.status == 'ready')
        .toList();

    final merged = _mergeKitchenOrders(cloudOrders, localKitchen);
    if (!controller.isClosed) controller.add(merged);
  }

  controller = StreamController<List<Order>>(
    onListen: () {
      poll();
      timer = Timer.periodic(const Duration(seconds: 5), (_) => poll());
    },
    onCancel: () {
      active = false;
      timer?.cancel();
    },
  );

  ref.onDispose(() {
    active = false;
    timer?.cancel();
    controller.close();
  });

  return controller.stream;
});

/// Prefer the copy with the latest [Order.updatedAt] (local after kitchen actions).
List<Order> _mergeKitchenOrders(List<Order> cloud, List<Order> local) {
  final byId = <String, Order>{for (final o in cloud) o.id: o};
  for (final loc in local) {
    final existing = byId[loc.id];
    if (existing == null || loc.updatedAt.isAfter(existing.updatedAt)) {
      byId[loc.id] = loc;
    }
  }
  return byId.values.toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
}

final kitchenSyncErrorProvider = StateProvider<String?>((ref) => null);

final pendingKitchenOrderCountProvider = Provider<int>((ref) {
  final orders = ref.watch(kitchenOrdersProvider).valueOrNull ?? [];
  return orders.where((o) => o.status == 'pending').length;
});

class KitchenDisplayScreen extends ConsumerStatefulWidget {
  const KitchenDisplayScreen({super.key});

  @override
  ConsumerState<KitchenDisplayScreen> createState() =>
      _KitchenDisplayScreenState();
}

class _KitchenDisplayScreenState extends ConsumerState<KitchenDisplayScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    final auth = ref.read(authStateProvider);
    if (auth is! Authenticated) return;
    ref.read(kitchenSyncErrorProvider.notifier).state = null;
    final result =
        await ref.read(kitchenCloudServiceProvider).syncKitchenOrders(
              auth.restaurantId,
            );
    if (result.error != null) {
      ref.read(kitchenSyncErrorProvider.notifier).state = result.error;
    }
    ref.invalidate(kitchenOrdersProvider);
    ref.read(autoSyncProvider).syncNow();
  }

  Future<void> _acceptOrder(Order order) async {
    try {
      await ref.read(orderPlatformServiceProvider).acceptOrder(order.id);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Accept failed: $e')),
        );
      }
    }
  }

  Future<void> _rejectOrder(Order order) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController();
        return AlertDialog(
          title: const Text('Reject order'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(labelText: 'Reason (optional)'),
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
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reject failed: $e')),
        );
      }
    }
  }

  Future<void> _updateKitchenStatus(Order order, String newStatus) async {
    try {
      await ref.read(orderPlatformServiceProvider).updateKitchenStatus(
            order.id,
            newStatus,
          );

      if ((newStatus == 'completed' || newStatus == 'cancelled') &&
          order.orderType == 'dine_in' &&
          order.tableId != null) {
        try {
          final auth = ref.read(authStateProvider);
          if (auth is Authenticated) {
            await CloudSyncService(ref.read(appDatabaseProvider))
                .pushTableStatus(
              restaurantId: auth.restaurantId,
              tableId: order.tableId!,
              status: 'available',
            );
          }
        } catch (_) {}
      }

      await ref.read(activityLoggerProvider).log(
            action: 'UPDATE',
            entityType: 'order',
            entityId: order.id,
            description:
                'Kitchen moved order #${order.orderNumber} to $newStatus',
          );

      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Status update failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ordersAsync = ref.watch(kitchenOrdersProvider);
    final syncError = ref.watch(kitchenSyncErrorProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0C14),
      body: Column(
        children: [
          _KdsHeader(onRefresh: _refresh),
          if (syncError != null)
            Material(
              color: AppTheme.error.withValues(alpha: 0.15),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off, color: AppTheme.error, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cloud sync: $syncError',
                        style: const TextStyle(
                          color: AppTheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Order Cards Grid
          Expanded(
            child: ordersAsync.when(
              data: (orders) {
                final pending =
                    orders.where((o) => o.status == 'pending').toList();
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PendingColumn(
                      orders: pending,
                      onAccept: _acceptOrder,
                      onReject: _rejectOrder,
                    ),
                    _StatusColumn(
                      title: 'NEW',
                      color: AppTheme.warning,
                      orders: orders
                          .where((o) => o.status == 'confirmed')
                          .toList(),
                      onStatusChange: (order, status) =>
                          _updateKitchenStatus(order, status),
                    ),
                    _StatusColumn(
                      title: 'PREPARING',
                      color: AppTheme.primaryColor,
                      orders: orders
                          .where((o) => o.status == 'preparing')
                          .toList(),
                      onStatusChange: (order, status) =>
                          _updateKitchenStatus(order, status),
                    ),
                    _StatusColumn(
                      title: 'READY',
                      color: AppTheme.success,
                      orders: orders
                          .where((o) => o.status == 'ready')
                          .toList(),
                      onStatusChange: (order, status) =>
                          _updateKitchenStatus(order, status),
                    ),
                  ],
                );
              },
              loading: () =>
                  const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Text('Error: $error',
                    style: const TextStyle(color: AppTheme.error)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingColumn extends ConsumerWidget {
  const _PendingColumn({
    required this.orders,
    required this.onAccept,
    required this.onReject,
  });

  final List<Order> orders;
  final Future<void> Function(Order order) onAccept;
  final Future<void> Function(Order order) onReject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const color = AppTheme.error;
    return Expanded(
      child: Container(
        margin: const EdgeInsets.fromLTRB(8, 12, 8, 12),
        decoration: BoxDecoration(
          color: const Color(0xFF10131C),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration:
                        const BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'WAITING',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: color,
                      letterSpacing: 1,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${orders.length}',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: orders.isEmpty
                  ? Center(
                      child: Text(
                        'No pending orders',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          color: AppTheme.textTertiary.withValues(alpha: 0.7),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                      itemCount: orders.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (_, i) {
                        final order = orders[i];
                        return _PendingOrderCard(
                          order: order,
                          onAccept: () => onAccept(order),
                          onReject: () => onReject(order),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingOrderCard extends ConsumerWidget {
  const _PendingOrderCard({
    required this.order,
    required this.onAccept,
    required this.onReject,
  });

  final Order order;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(appDatabaseProvider);
    return StreamBuilder<List<OrderItem>>(
      stream: OrderDao(db).watchOrderItems(order.id),
      builder: (context, snapshot) {
        final items = snapshot.data ?? [];
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.surfaceBg,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(color: AppTheme.error.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    '#${order.orderNumber}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.error,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    order.orderType.replaceAll('_', ' ').toUpperCase(),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textTertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                order.customerName ?? 'Customer app order',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              ...items.take(4).map(
                    (item) => Text(
                      '${item.quantity}x ${item.productName}',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
              const SizedBox(height: 8),
              Text(
                '\$${order.total.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primaryColor,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onReject,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.error,
                        side: const BorderSide(color: AppTheme.error),
                      ),
                      child: const Text('Reject'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: onAccept,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.success,
                      ),
                      child: const Text('Accept'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StatusColumn extends StatelessWidget {
  const _StatusColumn({
    required this.title,
    required this.color,
    required this.orders,
    required this.onStatusChange,
  });

  final String title;
  final Color color;
  final List<Order> orders;
  final Future<void> Function(Order order, String status) onStatusChange;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.fromLTRB(8, 12, 8, 12),
        decoration: BoxDecoration(
          color: const Color(0xFF10131C),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration:
                        BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: color,
                      letterSpacing: 1,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${orders.length}',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: orders.isEmpty
                  ? Center(
                      child: Text(
                        'No orders',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          color: AppTheme.textTertiary.withValues(alpha: 0.7),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                      itemCount: orders.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (_, i) {
                        return SizedBox(
                          height: 320,
                          child: _KitchenOrderCard(
                            order: orders[i],
                            onStatusChange: (status) =>
                                onStatusChange(orders[i], status),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// KDS Header
// ---------------------------------------------------------------------------

class _KdsHeader extends ConsumerWidget {
  const _KdsHeader({required this.onRefresh});

  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: AppTheme.surfaceBg,
        border: Border(
          bottom: BorderSide(color: AppTheme.borderColor),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.kitchen_rounded,
              color: AppTheme.primaryColor, size: 28),
          const SizedBox(width: 12),
          const Text(
            'KITCHEN DISPLAY',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
              letterSpacing: 2,
            ),
          ),
          const Spacer(),
          // Status legend
          _StatusLegend(color: AppTheme.error, label: 'Waiting'),
          const SizedBox(width: 16),
          _StatusLegend(color: AppTheme.warning, label: 'Confirmed'),
          const SizedBox(width: 16),
          _StatusLegend(color: AppTheme.primaryColor, label: 'Preparing'),
          const SizedBox(width: 16),
          _StatusLegend(color: AppTheme.success, label: 'Ready'),
          const SizedBox(width: 24),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.success.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppTheme.success,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                const Text(
                  'LIVE',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.success,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded,
                color: AppTheme.textSecondary),
            onPressed: () {
              onRefresh();
            },
          ),
          const SizedBox(width: 8),
          StreamBuilder(
            stream: Stream.periodic(const Duration(seconds: 1)),
            builder: (context, _) => Text(
              DateFormat('hh:mm:ss a').format(DateTime.now()),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusLegend extends StatelessWidget {
  const _StatusLegend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 12,
            color: AppTheme.textTertiary,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Kitchen Order Card
// ---------------------------------------------------------------------------

void _showDriverChatDialog(BuildContext context, Order order) {
  final staffId = Supabase.instance.client.auth.currentUser?.id;
  if (staffId == null) return;

  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: AppTheme.surfaceBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'Order #${order.orderNumber}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        color: AppTheme.textTertiary),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              RestaurantDriverChatPanel(
                orderId: order.id,
                staffUserId: staffId,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _KitchenOrderCard extends ConsumerWidget {
  const _KitchenOrderCard({
    required this.order,
    required this.onStatusChange,
  });

  final Order order;
  final ValueChanged<String> onStatusChange;

  Color get _statusColor {
    return switch (order.status) {
      'confirmed' => AppTheme.warning,
      'preparing' => AppTheme.primaryColor,
      'ready' => AppTheme.success,
      _ => AppTheme.textTertiary,
    };
  }

  String get _statusLabel {
    return switch (order.status) {
      'confirmed' => 'NEW',
      'preparing' => 'PREPARING',
      'ready' => 'READY',
      _ => order.status.toUpperCase(),
    };
  }

  String? get _nextStatus {
    return switch (order.status) {
      'confirmed' => 'preparing',
      'preparing' => 'ready',
      // Delivery stays READY for riders; takeaway/dine_in complete in kitchen.
      'ready' => order.orderType == 'delivery' ? null : 'completed',
      _ => null,
    };
  }

  String get _actionLabel {
    return switch (order.status) {
      'confirmed' => 'Start Preparing',
      'preparing' => 'Mark Ready',
      'ready' => order.orderType == 'delivery'
          ? 'Waiting for Rider'
          : (order.orderType == 'takeaway' ? 'Customer Pickup' : 'Complete'),
      _ => '',
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elapsed = DateTime.now().difference(order.createdAt);
    final isUrgent = elapsed.inMinutes > 15;
    final db = ref.watch(appDatabaseProvider);

    return StreamBuilder<List<OrderItem>>(
      stream: OrderDao(db).watchOrderItems(order.id),
      builder: (context, snapshot) {
        final items = snapshot.data ?? [];
        return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(
          color: isUrgent
              ? AppTheme.error.withValues(alpha: 0.6)
              : _statusColor.withValues(alpha: 0.4),
          width: isUrgent ? 2 : 1,
        ),
        boxShadow: [
          if (isUrgent)
            BoxShadow(
              color: AppTheme.error.withValues(alpha: 0.15),
              blurRadius: 12,
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _statusColor.withValues(alpha: 0.1),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppTheme.radiusMd),
              ),
            ),
            child: Row(
              children: [
                // Order number
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _statusColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '#${order.orderNumber}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // Status badge
                Text(
                  _statusLabel,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _statusColor,
                    letterSpacing: 1,
                  ),
                ),
                const Spacer(),
                // Timer
                _OrderTimer(createdAt: order.createdAt),
              ],
            ),
          ),

          // Order type + table
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Icon(
                  order.orderType == 'dine_in'
                      ? Icons.restaurant_rounded
                      : order.orderType == 'takeaway'
                          ? Icons.takeout_dining_rounded
                          : Icons.delivery_dining_rounded,
                  size: 16,
                  color: AppTheme.textTertiary,
                ),
                const SizedBox(width: 6),
                Text(
                  order.orderType.replaceAll('_', ' ').toUpperCase(),
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textTertiary,
                  ),
                ),
                if (order.customerName != null) ...[
                  const SizedBox(width: 10),
                  Text(
                    '• ${order.customerName}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppTheme.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),

          const Divider(height: 1, color: AppTheme.borderColor),

          // Items list
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: snapshot.connectionState == ConnectionState.waiting
                  ? const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : items.isEmpty
                      ? const Text('No items',
                          style: TextStyle(color: AppTheme.textTertiary))
                      : ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (_, i) {
                            final item = items[i];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 24,
                                    height: 24,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: _statusColor
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '${item.quantity}',
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: _statusColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.productName,
                                          style: const TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                        if (item.notes != null &&
                                            item.notes!.isNotEmpty)
                                          Text(
                                            item.notes!,
                                            style: const TextStyle(
                                              fontFamily: 'Inter',
                                              fontSize: 11,
                                              color: AppTheme.warning,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ),

          // Action button
          if (_nextStatus != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                height: 44,
                child: ElevatedButton(
                  onPressed: () => onStatusChange(_nextStatus!),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _statusColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    _actionLabel,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            )
          else if (order.status == 'ready' && order.orderType == 'delivery')
            Padding(
              padding: const EdgeInsets.all(12),
              child: Container(
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppTheme.success.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Text(
                  _actionLabel,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.success,
                  ),
                ),
              ),
            ),
          if (order.riderId != null &&
              order.riderId!.isNotEmpty &&
              AppConfig.isSupabaseConfigured &&
              Supabase.instance.client.auth.currentUser != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: OutlinedButton.icon(
                onPressed: () => _showDriverChatDialog(context, order),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: const Text('Chat with driver'),
              ),
            ),
        ],
      ),
    );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Live Order Timer
// ---------------------------------------------------------------------------

class _OrderTimer extends StatefulWidget {
  const _OrderTimer({required this.createdAt});
  final DateTime createdAt;

  @override
  State<_OrderTimer> createState() => _OrderTimerState();
}

class _OrderTimerState extends State<_OrderTimer> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = DateTime.now().difference(widget.createdAt);
    final minutes = elapsed.inMinutes;
    final isUrgent = minutes > 15;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isUrgent
            ? AppTheme.error.withValues(alpha: 0.15)
            : AppTheme.inputBg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.timer_rounded,
            size: 14,
            color: isUrgent ? AppTheme.error : AppTheme.textTertiary,
          ),
          const SizedBox(width: 4),
          Text(
            minutes < 60
                ? '${minutes}m'
                : '${elapsed.inHours}h ${minutes % 60}m',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isUrgent ? AppTheme.error : AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
