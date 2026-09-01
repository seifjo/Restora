/// Maps checkout/RPC errors to user-friendly messages.
library;

import 'package:restora_customer/utils/app_errors.dart';

String friendlyCheckoutError(Object error) {
  if (error is CheckoutException) return error.message;

  // Supabase RPC errors include the postgres message in toString().
  final raw = error.toString();
  if (raw.contains('PostgrestException') ||
      raw.contains('PGRST') ||
      raw.contains('EXCEPTION')) {
    return _fromRpcMessage(raw);
  }

  final mapped = friendlyAppError(error);
  if (mapped != 'Something went wrong. Please try again.') return mapped;

  return _fromRpcMessage(raw);
}

String _fromRpcMessage(String message) {
  final lower = message.toLowerCase();

  if (lower.contains('invalid order type')) {
    return 'Please choose delivery or pickup.';
  }
  if (lower.contains('customer authentication required')) {
    return 'Please sign in again to place your order.';
  }
  if (lower.contains('restaurant not available') ||
      lower.contains('not accepting orders')) {
    return 'This restaurant is not accepting orders right now.';
  }
  if (lower.contains('product unavailable')) {
    return 'An item in your cart is no longer available. Update your cart and try again.';
  }
  if (lower.contains('minimum order')) {
    final match = RegExp(r'minimum order amount is ([\d.]+)', caseSensitive: false)
        .firstMatch(message);
    if (match != null) {
      return 'Minimum order amount is \$${match.group(1)}.';
    }
    return 'Your order does not meet the minimum amount for this restaurant.';
  }
  if (lower.contains('delivery address')) {
    return 'Please select a delivery address.';
  }
  if (lower.contains('invalid coupon')) {
    return 'This coupon code is not valid for your order.';
  }
  if (lower.contains('invalid delivery address')) {
    return 'Please choose a valid saved address.';
  }
  if (lower.contains('order must contain')) {
    return 'Your cart is empty.';
  }

  final cleaned = message
      .replaceFirst(RegExp(r'^[^:]+:\s*'), '')
      .replaceAll('Exception:', '')
      .trim();

  if (cleaned.length > 4 && cleaned.length < 120 && !cleaned.contains('{')) {
    return cleaned;
  }

  return 'Could not place your order. Please try again.';
}

/// Customer app sends "pickup"; Supabase RPC expects "takeaway".
String checkoutOrderType(String cartOrderType) {
  if (cartOrderType == 'pickup') return 'takeaway';
  return cartOrderType;
}

class CheckoutException implements Exception {
  CheckoutException(this.message);
  final String message;
  @override
  String toString() => message;
}
