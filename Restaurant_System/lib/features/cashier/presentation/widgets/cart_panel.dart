/// ISIS MARKET — Cart Panel
///
/// Right-side cart panel for the POS screen.
/// Shows cart items, quantity controls, order type, totals, and payment button.
///
/// Reference: PDF Section 5 (Steps 3-4), Section 6
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/database/daos/product_dao.dart';
import 'package:isis_market/features/cashier/state/cart_state.dart';
import 'package:isis_market/features/cashier/presentation/widgets/payment_dialog.dart';

final availableTablesProvider =
    StreamProvider.autoDispose<List<RestaurantTable>>((ref) {
  final authState = ref.watch(authStateProvider);
  if (authState is! Authenticated) return const Stream.empty();
  return ProductDao(ref.watch(appDatabaseProvider))
      .watchAvailableTables(authState.restaurantId);
});

class CartPanel extends ConsumerWidget {
  const CartPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);

    return Container(
      color: AppTheme.surfaceBg,
      child: Column(
        children: [
          // Cart header
          _CartHeader(itemCount: cart.itemCount),

          // Order type selector
          _OrderTypeSelector(
            current: cart.orderType,
            onChanged: (type) {
              ref.read(cartProvider.notifier).setOrderType(type);
            },
          ),

          if (cart.orderType == 'dine_in') const _TablePicker(),
          if (cart.orderType == 'delivery') const _DeliveryInfoForm(),

          const Divider(
            height: 1,
            color: AppTheme.borderColor,
          ),

          // Cart items list
          Expanded(
            child: cart.isEmpty
                ? _EmptyCart()
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: cart.items.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: AppTheme.borderColor),
                    itemBuilder: (context, index) {
                      return _CartItemTile(
                        item: cart.items[index],
                        index: index,
                      );
                    },
                  ),
          ),

          // Totals and payment
          _CartFooter(cart: cart),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Cart Header
// ---------------------------------------------------------------------------

class _CartHeader extends StatelessWidget {
  const _CartHeader({required this.itemCount});
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppTheme.borderColor),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.shopping_cart_rounded,
              color: AppTheme.primaryColor, size: 20),
          const SizedBox(width: 10),
          const Text(
            'Current Order',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
          const Spacer(),
          if (itemCount > 0)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: AppTheme.primaryColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '$itemCount',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Order Type Selector
// ---------------------------------------------------------------------------

class _OrderTypeSelector extends StatelessWidget {
  const _OrderTypeSelector({required this.current, required this.onChanged});
  final String current;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          _OrderTypeChip(
            label: 'Dine In',
            icon: Icons.restaurant_rounded,
            isSelected: current == 'dine_in',
            onTap: () => onChanged('dine_in'),
          ),
          const SizedBox(width: 6),
          _OrderTypeChip(
            label: 'Takeaway',
            icon: Icons.takeout_dining_rounded,
            isSelected: current == 'takeaway',
            onTap: () => onChanged('takeaway'),
          ),
          const SizedBox(width: 6),
          _OrderTypeChip(
            label: 'Delivery',
            icon: Icons.delivery_dining_rounded,
            isSelected: current == 'delivery',
            onTap: () => onChanged('delivery'),
          ),
        ],
      ),
    );
  }
}

class _OrderTypeChip extends StatelessWidget {
  const _OrderTypeChip({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppTheme.primaryColor.withValues(alpha: 0.15)
                  : AppTheme.inputBg,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              border: Border.all(
                color: isSelected
                    ? AppTheme.primaryColor
                    : AppTheme.borderColor,
              ),
            ),
            child: Column(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: isSelected
                      ? AppTheme.primaryColor
                      : AppTheme.textTertiary,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight:
                        isSelected ? FontWeight.w700 : FontWeight.w500,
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

class _TablePicker extends ConsumerWidget {
  const _TablePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authStateProvider);
    final selectedId = ref.watch(cartProvider).tableId;

    if (authState is! Authenticated) return const SizedBox.shrink();

    final tablesAsync = ref.watch(availableTablesProvider);
    return tablesAsync.when(
      data: (tables) {
        if (tables.isEmpty) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(
              'No available tables — free a table in Table Management.',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                color: AppTheme.warning,
              ),
            ),
          );
        }

        final value =
            tables.any((t) => t.id == selectedId) ? selectedId : null;

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: DropdownButtonFormField<String>(
            key: ValueKey('table-$value-${tables.length}'),
            initialValue: value,
            dropdownColor: AppTheme.surfaceBg,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: AppTheme.inputBg,
              prefixIcon: const Icon(Icons.table_restaurant_rounded,
                  size: 18, color: AppTheme.textTertiary),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                borderSide: const BorderSide(color: AppTheme.borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                borderSide: const BorderSide(color: AppTheme.borderColor),
              ),
            ),
            hint: const Text(
              'Select available table',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                color: AppTheme.textTertiary,
              ),
            ),
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: AppTheme.textPrimary,
            ),
            items: tables
                .map((t) => DropdownMenuItem(
                      value: t.id,
                      child: Text('${t.name} (${t.capacity} seats)'),
                    ))
                .toList(),
            onChanged: (id) {
              final table = tables.where((t) => t.id == id).firstOrNull;
              ref.read(cartProvider.notifier).setTable(id, table?.name);
            },
          ),
        );
      },
      loading: () => const Padding(
        padding: EdgeInsets.all(12),
        child: LinearProgressIndicator(),
      ),
      error: (_, __) => const SizedBox.shrink(),
    );
  }
}

// ---------------------------------------------------------------------------
// Delivery info (required for delivery orders)
// ---------------------------------------------------------------------------

class _DeliveryInfoForm extends ConsumerStatefulWidget {
  const _DeliveryInfoForm();

  @override
  ConsumerState<_DeliveryInfoForm> createState() => _DeliveryInfoFormState();
}

class _DeliveryInfoFormState extends ConsumerState<_DeliveryInfoForm> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;

  @override
  void initState() {
    super.initState();
    final cart = ref.read(cartProvider);
    _nameCtrl = TextEditingController(text: cart.customerName ?? '');
    _phoneCtrl = TextEditingController(text: cart.customerPhone ?? '');
    _addressCtrl = TextEditingController(text: cart.deliveryAddress ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  void _push() {
    ref.read(cartProvider.notifier).setCustomerInfo(
          name: _nameCtrl.text.trim(),
          phone: _phoneCtrl.text.trim(),
          deliveryAddress: _addressCtrl.text.trim(),
        );
  }

  @override
  Widget build(BuildContext context) {
    final complete = ref.watch(cartProvider).hasDeliveryInfo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.inputBg,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: complete ? AppTheme.borderColor : AppTheme.warning,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 16,
                  color: complete ? AppTheme.primaryColor : AppTheme.warning,
                ),
                const SizedBox(width: 6),
                Text(
                  complete
                      ? 'Delivery details'
                      : 'Delivery details required',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: complete ? AppTheme.textPrimary : AppTheme.warning,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _nameCtrl,
              style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: AppTheme.textPrimary),
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Customer name *',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => _push(),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: AppTheme.textPrimary),
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Phone *',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => _push(),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _addressCtrl,
              maxLines: 2,
              style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: AppTheme.textPrimary),
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Delivery location / address *',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => _push(),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty Cart
// ---------------------------------------------------------------------------

class _EmptyCart extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add_shopping_cart_rounded,
              size: 48, color: AppTheme.textTertiary.withValues(alpha: 0.3)),
          const SizedBox(height: 12),
          const Text(
            'Cart is empty',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppTheme.textTertiary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tap products to add them',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              color: AppTheme.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Cart Item Tile
// ---------------------------------------------------------------------------

class _CartItemTile extends ConsumerWidget {
  const _CartItemTile({required this.item, required this.index});
  final CartItem item;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Dismissible(
      key: ValueKey('${item.productId}_$index'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: AppTheme.error.withValues(alpha: 0.15),
        child: const Icon(Icons.delete_rounded,
            color: AppTheme.error, size: 22),
      ),
      onDismissed: (_) {
        ref.read(cartProvider.notifier).removeItem(index);
      },
      child: Padding(
        padding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Product info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.productName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '\$${item.unitPrice.toStringAsFixed(2)} each',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppTheme.textTertiary,
                    ),
                  ),
                  if (item.modifiers.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    ...item.modifiers.map((m) => Text(
                          '+ ${m.name} (\$${m.priceAdjustment.toStringAsFixed(2)})',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            color: AppTheme.accentColor,
                          ),
                        )),
                  ],
                ],
              ),
            ),

            const SizedBox(width: 8),

            // Quantity controls
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Line total
                Text(
                  '\$${item.lineTotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                // Qty controls
                Container(
                  decoration: BoxDecoration(
                    color: AppTheme.inputBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.borderColor),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _QtyButton(
                        icon: Icons.remove,
                        onTap: () {
                          ref
                              .read(cartProvider.notifier)
                              .decrementQuantity(index);
                        },
                      ),
                      Container(
                        width: 36,
                        alignment: Alignment.center,
                        child: Text(
                          '${item.quantity}',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      _QtyButton(
                        icon: Icons.add,
                        onTap: () {
                          ref
                              .read(cartProvider.notifier)
                              .incrementQuantity(index);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QtyButton extends StatelessWidget {
  const _QtyButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 16, color: AppTheme.textSecondary),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Cart Footer (Totals + Payment)
// ---------------------------------------------------------------------------

class _CartFooter extends ConsumerWidget {
  const _CartFooter({required this.cart});
  final CartState cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg,
        border: const Border(
          top: BorderSide(color: AppTheme.borderColor),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Subtotal
          _TotalRow(label: 'Subtotal', value: cart.subtotal),

          if (cart.discountPercent > 0) ...[
            const SizedBox(height: 6),
            _TotalRow(
              label: 'Discount (${cart.discountPercent.toStringAsFixed(0)}%)',
              value: -cart.discountAmount,
              valueColor: AppTheme.success,
            ),
          ],

          const SizedBox(height: 8),
          const Divider(height: 1, color: AppTheme.borderColor),
          const SizedBox(height: 8),

          // Total
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Total',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
              Text(
                '\$${cart.afterDiscount.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primaryColor,
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Action buttons
          Row(
            children: [
              // Clear cart
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    onPressed: cart.isEmpty
                        ? null
                        : () {
                            ref.read(cartProvider.notifier).clear();
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.error,
                      side: BorderSide(
                        color: cart.isEmpty
                            ? AppTheme.borderColor
                            : AppTheme.error.withValues(alpha: 0.5),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusMd),
                      ),
                    ),
                    child: const Icon(Icons.delete_outline_rounded,
                        size: 20),
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Pay button
              Expanded(
                flex: 5,
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    onPressed: cart.isEmpty
                        ? null
                        : () {
                            showDialog(
                              context: context,
                              barrierDismissible: false,
                              builder: (_) => const PaymentDialog(),
                            );
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.success,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor:
                          AppTheme.success.withValues(alpha: 0.3),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusMd),
                      ),
                      elevation: 0,
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.payment_rounded, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Pay Now',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final double value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            color: AppTheme.textSecondary,
          ),
        ),
        Text(
          '\$${value.toStringAsFixed(2)}',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: valueColor ?? AppTheme.textPrimary,
          ),
        ),
      ],
    );
  }
}
