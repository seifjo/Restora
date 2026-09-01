/// Restaurant coupon CRUD via Supabase.
library;

import 'package:isis_market/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CouponSummary {
  CouponSummary({
    required this.id,
    required this.code,
    required this.discountType,
    required this.discountValue,
    this.minOrderAmount = 0,
    this.maxDiscountAmount,
    this.usageLimit,
    this.usageCount = 0,
    this.isActive = true,
    this.description,
    this.startsAt,
    this.expiresAt,
  });

  factory CouponSummary.fromMap(Map<String, dynamic> m) {
    return CouponSummary(
      id: m['id'] as String,
      code: m['code'] as String,
      discountType: m['discount_type'] as String,
      discountValue: (m['discount_value'] as num).toDouble(),
      minOrderAmount: (m['min_order_amount'] as num?)?.toDouble() ?? 0,
      maxDiscountAmount: (m['max_discount_amount'] as num?)?.toDouble(),
      usageLimit: (m['usage_limit'] as num?)?.toInt(),
      usageCount: (m['usage_count'] as num?)?.toInt() ?? 0,
      isActive: m['is_active'] as bool? ?? true,
      description: m['description'] as String?,
      startsAt: m['starts_at'] != null
          ? DateTime.parse(m['starts_at'] as String)
          : null,
      expiresAt: m['expires_at'] != null
          ? DateTime.parse(m['expires_at'] as String)
          : null,
    );
  }

  final String id;
  final String code;
  final String discountType;
  final double discountValue;
  final double minOrderAmount;
  final double? maxDiscountAmount;
  final int? usageLimit;
  final int usageCount;
  final bool isActive;
  final String? description;
  final DateTime? startsAt;
  final DateTime? expiresAt;

  String get discountLabel => discountType == 'percentage'
      ? '${discountValue.toStringAsFixed(0)}% off'
      : '\$${discountValue.toStringAsFixed(2)} off';
}

class CouponService {
  SupabaseClient? get _client =>
      AppConfig.isSupabaseConfigured ? Supabase.instance.client : null;

  Future<List<CouponSummary>> fetchForRestaurant(String restaurantId) async {
    final client = _client;
    if (client == null) return [];

    final rows = await client
        .from('coupons')
        .select()
        .eq('restaurant_id', restaurantId)
        .order('created_at', ascending: false);

    return (rows as List)
        .map((r) => CouponSummary.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<void> create({
    required String restaurantId,
    required String code,
    required String discountType,
    required double discountValue,
    double minOrderAmount = 0,
    double? maxDiscountAmount,
    int? usageLimit,
    String? description,
  }) async {
    final client = _client;
    if (client == null) throw Exception('Cloud not configured');

    await client.from('coupons').insert({
      'restaurant_id': restaurantId,
      'code': code.trim().toUpperCase(),
      'discount_type': discountType,
      'discount_value': discountValue,
      'min_order_amount': minOrderAmount,
      'max_discount_amount': maxDiscountAmount,
      'usage_limit': usageLimit,
      'description': description,
      'is_active': true,
    });
  }

  Future<void> setActive(String id, bool active) async {
    final client = _client;
    if (client == null) return;
    await client.from('coupons').update({'is_active': active}).eq('id', id);
  }

  Future<void> delete(String id) async {
    final client = _client;
    if (client == null) return;
    await client.from('coupons').delete().eq('id', id);
  }
}
