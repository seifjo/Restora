/// Edit an open order: header fields + line items.
library;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/order_dao.dart';
import 'package:isis_market/core/database/daos/product_dao.dart';
import 'package:isis_market/core/logging/activity_logger.dart';
import 'package:isis_market/core/sync/cloud_sync_service.dart';
import 'package:uuid/uuid.dart';

Future<void> showEditOrderDialog(
  BuildContext context,
  WidgetRef ref,
  Order order,
) {
  return showDialog(
    context: context,
    builder: (_) => _EditOrderDialog(order: order),
  );
}

class _DraftItem {
  _DraftItem({
    required this.id,
    required this.productId,
    required this.name,
    required this.unitPrice,
    required this.quantity,
    required this.modifierTotal,
    required this.modifiers,
    this.notes,
  });

  final String id;
  final String productId;
  final String name;
  final double unitPrice;
  int quantity;
  final double modifierTotal;
  final String modifiers;
  final String? notes;

  double get lineTotal => (unitPrice + modifierTotal) * quantity;
}

class _EditOrderDialog extends ConsumerStatefulWidget {
  const _EditOrderDialog({required this.order});
  final Order order;

  @override
  ConsumerState<_EditOrderDialog> createState() => _EditOrderDialogState();
}

class _EditOrderDialogState extends ConsumerState<_EditOrderDialog> {
  late final TextEditingController _notesCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late String _orderType;
  List<_DraftItem> _items = [];
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _notesCtrl = TextEditingController(text: widget.order.notes ?? '');
    _nameCtrl = TextEditingController(text: widget.order.customerName ?? '');
    _phoneCtrl = TextEditingController(text: widget.order.customerPhone ?? '');
    _addressCtrl =
        TextEditingController(text: widget.order.deliveryAddress ?? '');
    _orderType = widget.order.orderType;
    _loadItems();
  }

  Future<void> _loadItems() async {
    final db = ref.read(appDatabaseProvider);
    final items = await OrderDao(db).getOrderItems(widget.order.id);
    if (!mounted) return;
    setState(() {
      _items = items
          .map((i) => _DraftItem(
                id: i.id,
                productId: i.productId,
                name: i.productName,
                unitPrice: i.unitPrice,
                quantity: i.quantity,
                modifierTotal: i.modifierTotal,
                modifiers: i.modifiers,
                notes: i.notes,
              ))
          .toList();
      _loading = false;
    });
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  double get _subtotal =>
      _items.fold(0.0, (sum, item) => sum + item.lineTotal);

  double get _discountAmount {
    final pct = widget.order.discountPercent ?? 0;
    if (pct > 0) return _subtotal * (pct / 100);
    return widget.order.discountAmount;
  }

  double get _total => (_subtotal - _discountAmount).clamp(0, double.infinity);

  Future<void> _addProduct() async {
    final auth = ref.read(authStateProvider);
    if (auth is! Authenticated) return;
    final db = ref.read(appDatabaseProvider);
    final products = await ProductDao(db).getAllProducts(auth.restaurantId);
    if (!mounted) return;

    final selected = await showDialog<Product>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.surfaceBg,
        child: SizedBox(
          width: 420,
          height: 480,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Add product',
                    style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary)),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: products.length,
                  itemBuilder: (_, i) {
                    final p = products[i];
                    return ListTile(
                      title: Text(p.name,
                          style: const TextStyle(
                              fontFamily: 'Inter',
                              color: AppTheme.textPrimary)),
                      trailing: Text('\$${p.price.toStringAsFixed(2)}',
                          style: const TextStyle(
                              fontFamily: 'Inter',
                              color: AppTheme.textSecondary)),
                      onTap: () => Navigator.pop(ctx, p),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (selected == null) return;
    setState(() {
      final existing = _items.indexWhere(
          (i) => i.productId == selected.id && i.modifierTotal == 0);
      if (existing >= 0) {
        _items[existing].quantity += 1;
      } else {
        _items.add(_DraftItem(
          id: const Uuid().v4(),
          productId: selected.id,
          name: selected.name,
          unitPrice: selected.price,
          quantity: 1,
          modifierTotal: 0,
          modifiers: '[]',
        ));
      }
    });
  }

  Future<void> _save() async {
    if (_items.isEmpty || _saving) return;
    setState(() => _saving = true);

    final db = ref.read(appDatabaseProvider);
    final dao = OrderDao(db);
    await dao.updateOrderDetails(
      widget.order.id,
      customerName: _nameCtrl.text.trim(),
      customerPhone: _phoneCtrl.text.trim(),
      deliveryAddress: _addressCtrl.text.trim(),
      notes: _notesCtrl.text.trim(),
      orderType: _orderType,
    );
    await dao.replaceOrderItems(
      orderId: widget.order.id,
      items: _items
          .map((i) => OrderItemsCompanion.insert(
                id: i.id,
                orderId: widget.order.id,
                productId: i.productId,
                productName: i.name,
                unitPrice: i.unitPrice,
                quantity: Value(i.quantity),
                totalPrice: i.lineTotal,
                modifiers: Value(i.modifiers),
                modifierTotal: Value(i.modifierTotal),
                notes: Value(i.notes),
              ))
          .toList(),
      subtotal: _subtotal,
      discountAmount: _discountAmount,
      total: _total,
    );

    await ref.read(activityLoggerProvider).log(
          action: 'UPDATE',
          entityType: 'order',
          entityId: widget.order.id,
          description:
              'Updated order #${widget.order.orderNumber} items and details',
        );

    try {
      final updated = await dao.getOrderById(widget.order.id);
      final items = await dao.getOrderItems(widget.order.id);
      final payment = await dao.getPaymentForOrder(widget.order.id);
      if (updated != null && payment != null) {
        await CloudSyncService(db).syncCompletedOrder(
          order: updated,
          items: items,
          payment: payment,
        );
      }
    } catch (_) {}

    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppTheme.surfaceBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      child: Container(
        width: 560,
        constraints: const BoxConstraints(maxHeight: 680),
        padding: const EdgeInsets.all(24),
        child: _loading
            ? const SizedBox(
                height: 200,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Edit Order #${widget.order.orderNumber}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _orderType,
                    dropdownColor: AppTheme.surfaceBg,
                    decoration: const InputDecoration(labelText: 'Order type'),
                    items: const [
                      DropdownMenuItem(value: 'dine_in', child: Text('Dine in')),
                      DropdownMenuItem(
                          value: 'takeaway', child: Text('Takeaway')),
                      DropdownMenuItem(
                          value: 'delivery', child: Text('Delivery')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _orderType = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Customer name'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _phoneCtrl,
                    decoration: const InputDecoration(labelText: 'Phone'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _addressCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                        labelText: 'Delivery location / address'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text('Items',
                          style: TextStyle(
                              fontFamily: 'Inter',
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textSecondary)),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _addProduct,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add product'),
                      ),
                    ],
                  ),
                  Expanded(
                    child: _items.isEmpty
                        ? const Center(
                            child: Text('No items',
                                style: TextStyle(color: AppTheme.textTertiary)))
                        : ListView.separated(
                            itemCount: _items.length,
                            separatorBuilder: (_, __) => const Divider(
                                height: 1, color: AppTheme.borderColor),
                            itemBuilder: (_, i) {
                              final item = _items[i];
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(item.name,
                                    style: const TextStyle(
                                        fontFamily: 'Inter',
                                        color: AppTheme.textPrimary)),
                                subtitle: Text(
                                  '\$${item.unitPrice.toStringAsFixed(2)} each',
                                  style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 12,
                                      color: AppTheme.textTertiary),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.remove_rounded,
                                          size: 18),
                                      onPressed: () => setState(() {
                                        if (item.quantity <= 1) {
                                          _items.removeAt(i);
                                        } else {
                                          item.quantity -= 1;
                                        }
                                      }),
                                    ),
                                    Text('${item.quantity}',
                                        style: const TextStyle(
                                            fontFamily: 'Inter',
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.textPrimary)),
                                    IconButton(
                                      icon: const Icon(Icons.add_rounded,
                                          size: 18),
                                      onPressed: () => setState(
                                          () => item.quantity += 1),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          size: 18, color: AppTheme.error),
                                      onPressed: () =>
                                          setState(() => _items.removeAt(i)),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Total  \$${_total.toStringAsFixed(2)}',
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: _items.isEmpty || _saving ? null : _save,
                        child: Text(_saving ? 'Saving…' : 'Save'),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
