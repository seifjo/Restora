/// Shopping cart with local persistence.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:restora_customer/models/cart_models.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CartService extends ChangeNotifier {
  static const _guestKey = 'persisted_cart_guest';

  String? restaurantId;
  String? restaurantName;
  String orderType = 'delivery';
  final List<CartLine> lines = [];
  String? couponCode;
  bool _loaded = false;

  bool get isEmpty => lines.isEmpty;

  int get itemCount => lines.fold(0, (s, l) => s + l.quantity);

  double get subtotal => lines.fold(0.0, (s, l) => s + l.lineTotal);

  String _storageKey() {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    return uid == null ? _guestKey : 'persisted_cart_$uid';
  }

  Future<void> loadPersisted() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey());
    if (raw == null) return;

    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      restaurantId = map['restaurant_id'] as String?;
      restaurantName = map['restaurant_name'] as String?;
      orderType = map['order_type'] as String? ?? 'delivery';
      couponCode = map['coupon_code'] as String?;
      lines
        ..clear()
        ..addAll(
          (map['lines'] as List? ?? [])
              .map((e) => CartLine.fromJson(Map<String, dynamic>.from(e as Map))),
        );
      notifyListeners();
    } catch (_) {
      await prefs.remove(_storageKey());
    }
  }

  Future<void> reloadForUser() async {
    _loaded = false;
    lines.clear();
    restaurantId = null;
    restaurantName = null;
    couponCode = null;
    await loadPersisted();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final key = _storageKey();
    if (lines.isEmpty) {
      await prefs.remove(key);
      return;
    }
    await prefs.setString(
      key,
      jsonEncode({
        'restaurant_id': restaurantId,
        'restaurant_name': restaurantName,
        'order_type': orderType,
        'coupon_code': couponCode,
        'lines': lines.map((l) => l.toJson()).toList(),
      }),
    );
  }

  void _changed() {
    notifyListeners();
    _persist();
  }

  void setRestaurant(RestaurantSummary restaurant) {
    if (restaurantId != null &&
        restaurantId != restaurant.id &&
        lines.isNotEmpty) {
      throw StateError(
        'Cart already has items from $restaurantName. Clear cart first.',
      );
    }
    restaurantId = restaurant.id;
    restaurantName = restaurant.name;
    _changed();
  }

  void addProduct({
    required ProductSummary product,
    required List<SelectedModifier> modifiers,
    int quantity = 1,
    String? notes,
  }) {
    if (restaurantId == null) {
      restaurantId = product.restaurantId;
    } else if (restaurantId != product.restaurantId) {
      throw StateError('Cannot mix items from different restaurants.');
    }

    final line = CartLine(
      productId: product.id,
      productName: product.name,
      unitPrice: product.effectivePrice,
      imageUrl: product.imageUrl,
      quantity: quantity,
      modifiers: modifiers,
      notes: notes,
    );

    final existing = lines.where((l) => l.key == line.key).firstOrNull;
    if (existing != null) {
      existing.quantity += quantity;
    } else {
      lines.add(line);
    }
    _changed();
  }

  void updateQuantity(CartLine line, int qty) {
    if (qty <= 0) {
      lines.remove(line);
    } else {
      line.quantity = qty;
    }
    if (lines.isEmpty) {
      restaurantId = null;
      restaurantName = null;
    }
    _changed();
  }

  void removeLine(CartLine line) {
    lines.remove(line);
    if (lines.isEmpty) {
      restaurantId = null;
      restaurantName = null;
    }
    _changed();
  }

  void setOrderType(String type) {
    orderType = type;
    _changed();
  }

  void setCoupon(String? code) {
    couponCode = code?.trim().isEmpty == true ? null : code?.trim();
    _changed();
  }

  void clear() {
    lines.clear();
    restaurantId = null;
    restaurantName = null;
    couponCode = null;
    _changed();
  }

  List<Map<String, dynamic>> toCheckoutItems() =>
      lines.map((l) => l.toCheckoutJson()).toList();
}

extension _FirstOrNull<E> on Iterable<E> {
  E? get firstOrNull {
    final it = iterator;
    if (it.moveNext()) return it.current;
    return null;
  }
}
