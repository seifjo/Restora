/// Vouchers (coupons) the signed-in customer can still redeem.
library;

import 'package:restora_customer/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CustomerVoucher {
  const CustomerVoucher({
    required this.id,
    required this.code,
    required this.discountType,
    required this.discountValue,
    required this.minOrderAmount,
    this.description,
    this.maxDiscountAmount,
    this.startsAt,
    this.expiresAt,
    this.restaurantId,
    this.restaurantName,
    this.productName,
    this.usagePerUser,
    this.usesLeftForCustomer,
    this.usedByCustomer = 0,
    this.isUsable = false,
    this.isExpired = false,
    this.isScheduled = false,
  });

  factory CustomerVoucher.fromMap(Map<String, dynamic> m) {
    DateTime? parse(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toLocal() : null;

    return CustomerVoucher(
      id: m['id'] as String? ?? '',
      code: m['code'] as String? ?? '',
      description: m['description'] as String?,
      discountType: m['discount_type'] as String? ?? 'fixed',
      discountValue: (m['discount_value'] as num?)?.toDouble() ?? 0,
      minOrderAmount: (m['min_order_amount'] as num?)?.toDouble() ?? 0,
      maxDiscountAmount: (m['max_discount_amount'] as num?)?.toDouble(),
      startsAt: parse(m['starts_at']),
      expiresAt: parse(m['expires_at']),
      restaurantId: m['restaurant_id'] as String?,
      restaurantName: m['restaurant_name'] as String?,
      productName: m['product_name'] as String?,
      usagePerUser: (m['usage_per_user'] as num?)?.toInt(),
      usesLeftForCustomer: (m['uses_left_for_customer'] as num?)?.toInt(),
      usedByCustomer: (m['used_by_customer'] as num?)?.toInt() ?? 0,
      isUsable: m['is_usable'] as bool? ?? false,
      isExpired: m['is_expired'] as bool? ?? false,
      isScheduled: m['is_scheduled'] as bool? ?? false,
    );
  }

  final String id;
  final String code;
  final String? description;
  final String discountType;
  final double discountValue;

  /// Minimum order value that must be paid for the voucher to apply.
  final double minOrderAmount;

  /// Ceiling on the discount granted, for percentage vouchers.
  final double? maxDiscountAmount;

  final DateTime? startsAt;
  final DateTime? expiresAt;
  final String? restaurantId;
  final String? restaurantName;
  final String? productName;
  final int? usagePerUser;
  final int? usesLeftForCustomer;
  final int usedByCustomer;
  final bool isUsable;
  final bool isExpired;
  final bool isScheduled;

  bool get isPercentage => discountType == 'percentage';
  bool get isPlatformWide => restaurantId == null;

  /// True within a week of expiry, so the UI can nudge the customer.
  bool get isExpiringSoon {
    final expiry = expiresAt;
    if (expiry == null || isExpired) return false;
    return expiry.difference(DateTime.now()).inDays <= 7;
  }

  int? get daysUntilExpiry {
    final expiry = expiresAt;
    if (expiry == null) return null;
    return expiry.difference(DateTime.now()).inDays;
  }
}

class VoucherService {
  SupabaseClient get _client => Supabase.instance.client;

  /// Pass [customerId] only as a support agent looking at someone else's
  /// account; customers get their own list from the session.
  Future<List<CustomerVoucher>> fetchVouchers({
    String? customerId,
    bool includeExpired = false,
  }) async {
    final result = await withTimeout(
      _client.rpc('get_customer_vouchers', params: {
        if (customerId != null) 'p_customer_id': customerId,
        'p_include_expired': includeExpired,
      }),
    );
    final map = Map<String, dynamic>.from(result as Map);
    return (map['vouchers'] as List? ?? const [])
        .map((r) => CustomerVoucher.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }
}
