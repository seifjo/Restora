/// Rider delivery completion and earnings via Supabase RPCs.
library;

import 'package:restora_rider/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RiderEarningsSummary {
  const RiderEarningsSummary({
    required this.walletBalance,
    required this.totalEarnings,
    required this.deliveryCount,
    required this.driverCommissionRate,
  });

  factory RiderEarningsSummary.fromJson(Map<String, dynamic> json) {
    return RiderEarningsSummary(
      walletBalance: (json['wallet_balance'] as num?)?.toDouble() ?? 0,
      totalEarnings: (json['total_earnings'] as num?)?.toDouble() ?? 0,
      deliveryCount: (json['delivery_count'] as num?)?.toInt() ?? 0,
      driverCommissionRate:
          (json['driver_commission_rate'] as num?)?.toDouble() ?? 80,
    );
  }

  final double walletBalance;
  final double totalEarnings;
  final int deliveryCount;
  final double driverCommissionRate;
}

class DeliveryCompletionResult {
  const DeliveryCompletionResult({
    required this.orderId,
    required this.driverEarnings,
    required this.deliveryFee,
  });

  factory DeliveryCompletionResult.fromJson(Map<String, dynamic> json) {
    return DeliveryCompletionResult(
      orderId: json['order_id'] as String? ?? '',
      driverEarnings: (json['driver_earnings'] as num?)?.toDouble() ?? 0,
      deliveryFee: (json['delivery_fee'] as num?)?.toDouble() ?? 0,
    );
  }

  final String orderId;
  final double driverEarnings;
  final double deliveryFee;
}

class RiderEarningsService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<DeliveryCompletionResult> completeDelivery({
    required String orderId,
    required String riderId,
  }) async {
    final result = await withTimeout(
      _client.rpc('rider_complete_delivery', params: {
        'p_order_id': orderId,
        'p_rider_id': riderId,
      }),
    );
    return DeliveryCompletionResult.fromJson(
      Map<String, dynamic>.from(result as Map),
    );
  }

  Future<RiderEarningsSummary> fetchSummary(String riderId) async {
    final result = await withTimeout(
      _client.rpc('get_rider_earnings_summary', params: {
        'p_rider_id': riderId,
      }),
    );
    return RiderEarningsSummary.fromJson(
      Map<String, dynamic>.from(result as Map),
    );
  }

  Future<List<Map<String, dynamic>>> fetchDeliveryHistory({
    required String riderId,
    int limit = 50,
  }) async {
    final rows = await withTimeout(
      _client.rpc('get_rider_delivery_history', params: {
        'p_rider_id': riderId,
        'p_limit': limit,
      }),
    );
    return List<Map<String, dynamic>>.from(
      (rows as List).map((row) => Map<String, dynamic>.from(row as Map)),
    );
  }
}
