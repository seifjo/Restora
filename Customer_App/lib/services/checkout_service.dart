/// Checkout via create_customer_order RPC.
library;

import 'package:restora_customer/config.dart';
import 'package:restora_customer/services/cart_service.dart';
import 'package:restora_customer/utils/checkout_errors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class CheckoutResult {
  CheckoutResult({
    required this.orderId,
    required this.orderNumber,
    required this.total,
    required this.status,
    this.orderReference,
    this.duplicate = false,
  });

  factory CheckoutResult.fromMap(Map<String, dynamic> m) {
    return CheckoutResult(
      orderId: m['order_id'] as String,
      orderNumber: (m['order_number'] as num).toInt(),
      orderReference: m['order_reference'] as String?,
      total: (m['total'] as num).toDouble(),
      status: m['status'] as String? ?? 'pending',
      duplicate: m['duplicate'] as bool? ?? false,
    );
  }

  final String orderId;
  final int orderNumber;
  final String? orderReference;
  final double total;
  final String status;
  final bool duplicate;
}

class CheckoutService {
  SupabaseClient get _client => Supabase.instance.client;
  static const _uuid = Uuid();

  Future<CheckoutResult> placeOrder({
    required CartService cart,
    String? addressId,
    String? deliveryAddress,
    String paymentMethod = 'cash',
    String? notes,
    bool awaitingPayment = false,
  }) async {
    if (cart.restaurantId == null || cart.isEmpty) {
      throw CheckoutException('Your cart is empty.');
    }

    final orderType = checkoutOrderType(cart.orderType);

    final params = <String, dynamic>{
      'p_restaurant_id': cart.restaurantId,
      'p_order_type': orderType,
      'p_items': cart.toCheckoutItems(),
      'p_payment_method': paymentMethod,
      'p_notes': notes,
      'p_idempotency_key': _uuid.v4(),
      // Held back from the restaurant until the card payment settles.
      'p_awaiting_payment': awaitingPayment,
    };

    if (cart.couponCode != null && cart.couponCode!.trim().isNotEmpty) {
      params['p_coupon_code'] = cart.couponCode!.trim();
    }

    if (orderType == 'delivery') {
      if (addressId != null) {
        params['p_address_id'] = addressId;
      } else if (deliveryAddress != null) {
        params['p_delivery_address'] = deliveryAddress;
      } else {
        throw CheckoutException('Please select a delivery address.');
      }
    }

    try {
      final result = await withTimeout(
        _client.rpc('create_customer_order', params: params),
      );

      final map = Map<String, dynamic>.from(result as Map);

      if (map['duplicate'] == true && map['order_id'] != null) {
        final orderId = map['order_id'] as String;
        final existing = await _client
            .from('orders')
            .select('order_number, total, status')
            .eq('id', orderId)
            .maybeSingle();
        if (existing != null) {
          map['order_number'] = existing['order_number'];
          map['total'] = existing['total'];
          map['status'] = existing['status'];
        }
      }

      return CheckoutResult.fromMap(map);
    } catch (e) {
      throw CheckoutException(friendlyCheckoutError(e));
    }
  }

  Future<Map<String, dynamic>> validateCoupon({
    required String code,
    required String restaurantId,
    required double subtotal,
  }) async {
    final uid = _client.auth.currentUser?.id;
    final rows = await withTimeout(
      _client.rpc('validate_coupon', params: {
        'p_code': code,
        'p_restaurant_id': restaurantId,
        'p_customer_id': uid,
        'p_subtotal': subtotal,
      }),
    );
    if (rows is List && rows.isNotEmpty) {
      return Map<String, dynamic>.from(rows.first as Map);
    }
    return {'is_valid': false, 'error_message': 'Invalid coupon'};
  }
}
