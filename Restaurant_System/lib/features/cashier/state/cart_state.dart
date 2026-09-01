/// ISIS MARKET — POS Cart State Management
///
/// Manages the order cart using Riverpod.
/// Immutable state with add/remove/update/clear operations.
///
/// Reference: PDF Section 5 (Steps 3-4), Section 6
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A single item in the cart.
class CartItem {
  final String productId;
  final String productName;
  final double unitPrice;
  int quantity;
  final List<CartModifier> modifiers;
  final String? notes;

  CartItem({
    required this.productId,
    required this.productName,
    required this.unitPrice,
    this.quantity = 1,
    this.modifiers = const [],
    this.notes,
  });

  double get modifierTotal =>
      modifiers.fold(0.0, (sum, m) => sum + m.priceAdjustment);

  double get lineTotal => (unitPrice + modifierTotal) * quantity;

  CartItem copyWith({
    int? quantity,
    List<CartModifier>? modifiers,
    String? notes,
  }) {
    return CartItem(
      productId: productId,
      productName: productName,
      unitPrice: unitPrice,
      quantity: quantity ?? this.quantity,
      modifiers: modifiers ?? this.modifiers,
      notes: notes ?? this.notes,
    );
  }
}

/// A modifier applied to a cart item.
class CartModifier {
  final String optionId;
  final String groupName;
  final String name;
  final double priceAdjustment;

  const CartModifier({
    required this.optionId,
    required this.groupName,
    required this.name,
    required this.priceAdjustment,
  });
}

/// The complete cart state.
class CartState {
  final List<CartItem> items;
  final String orderType; // dine_in, takeaway, delivery
  final String? tableId;
  final String? tableName;
  final String? customerName;
  final String? customerPhone;
  final String? deliveryAddress;
  final String? notes;
  final double discountPercent;
  final String? discountReason;

  const CartState({
    this.items = const [],
    this.orderType = 'dine_in',
    this.tableId,
    this.tableName,
    this.customerName,
    this.customerPhone,
    this.deliveryAddress,
    this.notes,
    this.discountPercent = 0,
    this.discountReason,
  });

  double get subtotal => items.fold(0.0, (sum, item) => sum + item.lineTotal);
  double get discountAmount => subtotal * (discountPercent / 100);
  double get afterDiscount => subtotal - discountAmount;
  int get itemCount => items.fold(0, (sum, item) => sum + item.quantity);
  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;

  bool get hasDeliveryInfo =>
      (customerName?.trim().isNotEmpty ?? false) &&
      (customerPhone?.trim().isNotEmpty ?? false) &&
      (deliveryAddress?.trim().isNotEmpty ?? false);

  CartState copyWith({
    List<CartItem>? items,
    String? orderType,
    String? tableId,
    String? tableName,
    String? customerName,
    String? customerPhone,
    String? deliveryAddress,
    String? notes,
    double? discountPercent,
    String? discountReason,
    bool clearTable = false,
    bool clearDelivery = false,
  }) {
    return CartState(
      items: items ?? this.items,
      orderType: orderType ?? this.orderType,
      tableId: clearTable ? null : (tableId ?? this.tableId),
      tableName: clearTable ? null : (tableName ?? this.tableName),
      customerName:
          clearDelivery ? null : (customerName ?? this.customerName),
      customerPhone:
          clearDelivery ? null : (customerPhone ?? this.customerPhone),
      deliveryAddress:
          clearDelivery ? null : (deliveryAddress ?? this.deliveryAddress),
      notes: notes ?? this.notes,
      discountPercent: discountPercent ?? this.discountPercent,
      discountReason: discountReason ?? this.discountReason,
    );
  }
}

/// Cart state notifier with all cart operations.
class CartNotifier extends StateNotifier<CartState> {
  CartNotifier() : super(const CartState());

  /// Add a product to the cart.
  /// If the same product (without modifiers) exists, increment quantity.
  void addItem(CartItem item) {
    final existingIndex = state.items.indexWhere(
      (i) => i.productId == item.productId && i.modifiers.isEmpty && item.modifiers.isEmpty,
    );

    if (existingIndex != -1) {
      final updatedItems = [...state.items];
      updatedItems[existingIndex] = updatedItems[existingIndex].copyWith(
        quantity: updatedItems[existingIndex].quantity + item.quantity,
      );
      state = state.copyWith(items: updatedItems);
    } else {
      state = state.copyWith(items: [...state.items, item]);
    }
  }

  /// Remove an item by index.
  void removeItem(int index) {
    final updatedItems = [...state.items];
    updatedItems.removeAt(index);
    state = state.copyWith(items: updatedItems);
  }

  /// Update quantity of an item.
  void updateQuantity(int index, int newQuantity) {
    if (newQuantity <= 0) {
      removeItem(index);
      return;
    }
    final updatedItems = [...state.items];
    updatedItems[index] = updatedItems[index].copyWith(quantity: newQuantity);
    state = state.copyWith(items: updatedItems);
  }

  /// Increment quantity by 1.
  void incrementQuantity(int index) {
    final updatedItems = [...state.items];
    updatedItems[index] = updatedItems[index].copyWith(
      quantity: updatedItems[index].quantity + 1,
    );
    state = state.copyWith(items: updatedItems);
  }

  /// Decrement quantity by 1 (remove if reaches 0).
  void decrementQuantity(int index) {
    final current = state.items[index].quantity;
    if (current <= 1) {
      removeItem(index);
    } else {
      updateQuantity(index, current - 1);
    }
  }

  /// Set order type.
  void setOrderType(String type) {
    if (type == 'delivery') {
      state = state.copyWith(orderType: type, clearTable: true);
    } else if (type == 'dine_in') {
      state = state.copyWith(orderType: type, clearDelivery: true);
    } else {
      state = state.copyWith(
        orderType: type,
        clearTable: true,
        clearDelivery: true,
      );
    }
  }

  /// Set table.
  void setTable(String? tableId, String? tableName) {
    state = state.copyWith(tableId: tableId, tableName: tableName);
  }

  /// Set customer / delivery info.
  void setCustomerInfo({
    String? name,
    String? phone,
    String? deliveryAddress,
  }) {
    state = state.copyWith(
      customerName: name,
      customerPhone: phone,
      deliveryAddress: deliveryAddress,
    );
  }

  /// Set order notes.
  void setNotes(String? notes) {
    state = state.copyWith(notes: notes);
  }

  /// Set discount.
  void setDiscount(double percent, String? reason) {
    state = state.copyWith(
      discountPercent: percent,
      discountReason: reason,
    );
  }

  /// Clear the entire cart.
  void clear() {
    state = const CartState();
  }
}

/// Provider for the cart state.
final cartProvider = StateNotifierProvider<CartNotifier, CartState>((ref) {
  return CartNotifier();
});
