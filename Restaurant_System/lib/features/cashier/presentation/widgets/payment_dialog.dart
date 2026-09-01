/// ISIS MARKET — Payment Dialog
///
/// Handles the payment flow: method selection, cash tendered,
/// change calculation, and atomic order creation.
///
/// Reference: PDF Section 5 (Step 4), Section 7
library;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/inventory_dao.dart';
import 'package:isis_market/core/database/daos/order_dao.dart';
import 'package:isis_market/core/database/daos/product_dao.dart';
import 'package:isis_market/core/database/daos/rider_dao.dart';
import 'package:isis_market/core/logging/activity_logger.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/storage/secure_storage_service.dart';
import 'package:isis_market/core/sync/cloud_sync_service.dart';
import 'package:isis_market/features/cashier/presentation/screens/cashier_pos_screen.dart';
import 'package:isis_market/features/cashier/state/cart_state.dart';
import 'package:isis_market/features/orders/presentation/screens/order_history_screen.dart';
import 'package:isis_market/features/owner/presentation/screens/owner_dashboard_screen.dart';
import 'package:uuid/uuid.dart';

class PaymentDialog extends ConsumerStatefulWidget {
  const PaymentDialog({super.key});

  @override
  ConsumerState<PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends ConsumerState<PaymentDialog> {
  String _paymentMethod = 'cash';
  final _cashTenderedController = TextEditingController();
  bool _isProcessing = false;
  String? _errorMessage;

  @override
  void dispose() {
    _cashTenderedController.dispose();
    super.dispose();
  }

  double get _total => ref.read(cartProvider).afterDiscount;

  double get _cashTendered {
    return double.tryParse(_cashTenderedController.text) ?? 0.0;
  }

  double get _change {
    if (_paymentMethod != 'cash') return 0.0;
    return (_cashTendered - _total).clamp(0, double.infinity);
  }

  bool get _canPay {
    if (_paymentMethod == 'cash') {
      return _cashTendered >= _total;
    }
    return true; // Card/wallet always ready
  }

  Future<void> _processPayment() async {
    if (_isProcessing) return;

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final authState = ref.read(authStateProvider);
      if (authState is! Authenticated) throw Exception('Not authenticated');

      final cart = ref.read(cartProvider);
      if (cart.orderType == 'dine_in' &&
          (cart.tableId == null || cart.tableId!.isEmpty)) {
        setState(() {
          _isProcessing = false;
          _errorMessage = 'Select an available table for Dine-In orders.';
        });
        return;
      }
      if (cart.orderType == 'delivery' && !cart.hasDeliveryInfo) {
        setState(() {
          _isProcessing = false;
          _errorMessage =
              'Enter customer name, phone, and delivery location for Delivery orders.';
        });
        return;
      }

      final shiftId = ref.read(activeShiftProvider);
      if (shiftId == null) throw Exception('No active shift');

      final db = ref.read(appDatabaseProvider);
      final orderDao = OrderDao(db);
      final riderDao = RiderDao(db);
      final deviceId = await ref
          .read(secureStorageProvider)
          .getOrCreateDeviceId();
      final restaurantId = authState.restaurantId;

      // Auto-assign to an online ACTIVE rider when available.
      String? assignedRiderId;
      if (cart.orderType == 'delivery') {
        final online = await riderDao.pickOnlineRider(restaurantId);
        assignedRiderId = online?.id;
      }

      // Generate IDs
      const uuid = Uuid();
      final orderId = uuid.v4();
      final paymentId = uuid.v4();
      final orderNumber = await orderDao.getNextOrderNumber(restaurantId);

      // Build order
      final order = OrdersCompanion.insert(
        id: orderId,
        restaurantId: restaurantId,
        deviceId: Value(deviceId),
        cashierId: Value(authState.userId),
        shiftId: Value(shiftId),
        orderNumber: orderNumber,
        orderType: cart.orderType,
        subtotal: Value(cart.subtotal),
        discountAmount: Value(cart.discountAmount),
        discountPercent: Value(
          cart.discountPercent > 0 ? cart.discountPercent : null,
        ),
        discountReason: Value(cart.discountReason),
        total: Value(cart.afterDiscount),
        status: const Value('confirmed'),
        customerName: Value(cart.customerName),
        customerPhone: Value(cart.customerPhone),
        deliveryAddress: Value(cart.deliveryAddress),
        notes: Value(cart.notes),
        tableId: Value(cart.tableId),
        riderId: Value(assignedRiderId),
        assignedAt: Value(assignedRiderId != null ? DateTime.now() : null),
      );

      // Build order items
      final items = cart.items.asMap().entries.map((entry) {
        final item = entry.value;
        final itemId = uuid.v4();
        final modifiersJson = item.modifiers
            .map(
              (m) =>
                  '{"id":"${m.optionId}","group":"${m.groupName}",'
                  '"name":"${m.name}","price":${m.priceAdjustment}}',
            )
            .toList();

        return OrderItemsCompanion.insert(
          id: itemId,
          orderId: orderId,
          productId: item.productId,
          productName: item.productName,
          unitPrice: item.unitPrice,
          quantity: Value(item.quantity),
          totalPrice: item.lineTotal,
          modifiers: Value('[${modifiersJson.join(",")}]'),
          modifierTotal: Value(item.modifierTotal),
          notes: Value(item.notes),
        );
      }).toList();

      // Build payment
      final payment = PaymentsCompanion.insert(
        id: paymentId,
        orderId: orderId,
        shiftId: shiftId,
        cashierId: authState.userId,
        method: _paymentMethod,
        amount: _paymentMethod == 'cash' ? _cashTendered : cart.afterDiscount,
        change: Value(_change),
      );

      // ATOMIC TRANSACTION: Order + Items + Payment
      await orderDao.createOrderTransaction(
        order: order,
        items: items,
        payment: payment,
      );

      // Inventory: recipe consumption + product stock (when tracked)
      final productQtys = <String, int>{};
      for (final item in cart.items) {
        productQtys[item.productId] =
            (productQtys[item.productId] ?? 0) + item.quantity;
      }
      try {
        final inventoryDao = InventoryDao(db);
        await inventoryDao.consumeForOrder(
          restaurantId: restaurantId,
          orderId: orderId,
          userId: authState.userId,
          productQuantities: productQtys,
        );
        final productDao = ProductDao(db);
        for (final e in productQtys.entries) {
          await productDao.decrementProductStock(e.key, e.value);
        }
      } catch (e) {
        AppLogger.instance.warning(
          'Inventory update after sale failed: $e',
          tag: 'Payment',
        );
      }

      // Dine-in: mark table OCCUPIED
      if (cart.orderType == 'dine_in' &&
          cart.tableId != null &&
          cart.tableId!.isNotEmpty) {
        try {
          await ProductDao(db).updateTableStatus(cart.tableId!, 'occupied');
          await CloudSyncService(db).pushTableStatus(
            restaurantId: authState.restaurantId,
            tableId: cart.tableId!,
            status: 'occupied',
          );
        } catch (e) {
          AppLogger.instance.warning(
            'Failed to occupy table ${cart.tableId}: $e',
            tag: 'Payment',
          );
        }
      }

      final savedOrder = await orderDao.getOrderById(orderId);
      final savedItems = await orderDao.getOrderItems(orderId);
      final savedPayment = await orderDao.getPaymentForOrder(orderId);

      String syncNote = 'saved locally';
      if (savedOrder != null && savedPayment != null) {
        try {
          await CloudSyncService(db).syncCompletedOrder(
            order: savedOrder,
            items: savedItems,
            payment: savedPayment,
          );
          syncNote = 'saved to SQLite and Supabase';
        } catch (e) {
          AppLogger.instance.warning(
            'Order saved locally but Supabase sync failed: $e',
            tag: 'Payment',
          );
          syncNote = 'saved to SQLite — cloud sync pending';
        }
      }

      AppLogger.instance.info(
        'Order #$orderNumber created: '
        '\$${cart.afterDiscount.toStringAsFixed(2)} '
        '($_paymentMethod) — ${cart.itemCount} items ($syncNote)',
        tag: 'Payment',
      );

      ref.read(cartProvider.notifier).clear();
      ref.invalidate(orderListProvider);
      ref.invalidate(todaySalesProvider);
      ref.invalidate(todayOrderCountProvider);

      await ref
          .read(activityLoggerProvider)
          .log(
            action: 'CREATE',
            entityType: 'order',
            entityId: orderId,
            description:
                'Order #$orderNumber completed — \$${cart.afterDiscount.toStringAsFixed(2)}',
            shiftId: shiftId,
          );

      if (mounted) {
        Navigator.of(context).pop();
        final riderNote = assignedRiderId != null
            ? ' · assigned to online rider'
            : (cart.orderType == 'delivery'
                  ? ' · no online rider (will wait for pickup)'
                  : '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Order #$orderNumber completed — '
              '\$${cart.afterDiscount.toStringAsFixed(2)} ($syncNote)$riderNote',
              style: const TextStyle(fontFamily: 'Inter'),
            ),
            backgroundColor: AppTheme.success,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      AppLogger.instance.error('Payment failed: $e', tag: 'Payment');
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = 'Payment failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);

    return Dialog(
      backgroundColor: AppTheme.surfaceBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      child: Container(
        width: 480,
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                const Icon(
                  Icons.payment_rounded,
                  color: AppTheme.primaryColor,
                  size: 24,
                ),
                const SizedBox(width: 12),
                const Text(
                  'Payment',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(
                    Icons.close_rounded,
                    color: AppTheme.textTertiary,
                  ),
                  onPressed: _isProcessing
                      ? null
                      : () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Total display
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppTheme.primaryColor.withValues(alpha: 0.08),
                    AppTheme.accentColor.withValues(alpha: 0.04),
                  ],
                ),
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: Border.all(
                  color: AppTheme.primaryColor.withValues(alpha: 0.2),
                ),
              ),
              child: Column(
                children: [
                  const Text(
                    'Total Amount',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '\$${_total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                  Text(
                    '${cart.itemCount} items • ${cart.orderType.replaceAll('_', ' ')}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      color: AppTheme.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Payment method selector
            const Text(
              'Payment Method',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _MethodButton(
                  icon: Icons.money_rounded,
                  label: 'Cash',
                  isSelected: _paymentMethod == 'cash',
                  onTap: () => setState(() => _paymentMethod = 'cash'),
                ),
                const SizedBox(width: 10),
                _MethodButton(
                  icon: Icons.credit_card_rounded,
                  label: 'Card',
                  isSelected: _paymentMethod == 'card',
                  onTap: () => setState(() => _paymentMethod = 'card'),
                ),
                const SizedBox(width: 10),
                _MethodButton(
                  icon: Icons.account_balance_wallet_rounded,
                  label: 'Wallet',
                  isSelected: _paymentMethod == 'wallet',
                  onTap: () => setState(() => _paymentMethod = 'wallet'),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Cash tendered (only for cash)
            if (_paymentMethod == 'cash') ...[
              const Text(
                'Cash Tendered',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _cashTenderedController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                ],
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
                textAlign: TextAlign.center,
                decoration: InputDecoration(
                  hintText: _total.toStringAsFixed(2),
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(left: 16, top: 8),
                    child: Text(
                      '\$',
                      style: TextStyle(
                        fontSize: 20,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  filled: true,
                  fillColor: AppTheme.inputBg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    borderSide: const BorderSide(color: AppTheme.borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    borderSide: const BorderSide(
                      color: AppTheme.primaryColor,
                      width: 2,
                    ),
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),

              // Quick cash buttons
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: _getQuickCashAmounts().map((amount) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      _cashTenderedController.text = amount.toStringAsFixed(0);
                      setState(() {});
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.inputBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.borderColor),
                      ),
                      child: Text(
                        '\$${amount.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),

              // Change display
              if (_cashTendered > 0)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _canPay
                        ? AppTheme.success.withValues(alpha: 0.1)
                        : AppTheme.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _canPay ? 'Change' : 'Insufficient',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: _canPay ? AppTheme.success : AppTheme.error,
                        ),
                      ),
                      Text(
                        '\$${_change.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: _canPay ? AppTheme.success : AppTheme.error,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
            ],

            // Error
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.error.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Text(
                  _errorMessage!,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: AppTheme.error,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Confirm button
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: (_canPay && !_isProcessing) ? _processPayment : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.success,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppTheme.success.withValues(
                    alpha: 0.3,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                  elevation: 0,
                ),
                child: _isProcessing
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Confirm Payment',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<double> _getQuickCashAmounts() {
    final rounded = (_total / 5).ceil() * 5.0;
    final amounts = <double>{
      _total, // Exact amount
      rounded,
      (rounded + 5),
      (rounded + 10),
      (rounded + 20),
      50,
      100,
    };
    return (amounts.toList()..sort()).take(6).toList();
  }
}

class _MethodButton extends StatelessWidget {
  const _MethodButton({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppTheme.primaryColor.withValues(alpha: 0.15)
                  : AppTheme.inputBg,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(
                color: isSelected
                    ? AppTheme.primaryColor
                    : AppTheme.borderColor,
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Column(
              children: [
                Icon(
                  icon,
                  size: 24,
                  color: isSelected
                      ? AppTheme.primaryColor
                      : AppTheme.textTertiary,
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? AppTheme.primaryColor
                        : AppTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
