/// Rider wallet balance, transactions, and payout requests.
library;

import 'package:restora_rider/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RiderWalletSummary {
  const RiderWalletSummary({
    required this.walletId,
    required this.balance,
    required this.pendingPayout,
    required this.available,
  });

  factory RiderWalletSummary.fromJson(Map<String, dynamic> json) {
    return RiderWalletSummary(
      walletId: json['wallet_id'] as String? ?? '',
      balance: (json['balance'] as num?)?.toDouble() ?? 0,
      pendingPayout: (json['pending_payout'] as num?)?.toDouble() ?? 0,
      available: (json['available'] as num?)?.toDouble() ?? 0,
    );
  }

  final String walletId;
  final double balance;
  final double pendingPayout;
  final double available;
}

/// A payout the rider already requested.
class PayoutRequest {
  const PayoutRequest({
    required this.id,
    required this.amount,
    required this.status,
    required this.paymentMethod,
    required this.createdAt,
    this.riderNotes,
    this.adminNotes,
    this.processedAt,
  });

  factory PayoutRequest.fromMap(Map<String, dynamic> m) {
    return PayoutRequest(
      id: m['id'] as String? ?? '',
      amount: (m['amount'] as num?)?.toDouble() ?? 0,
      status: m['status'] as String? ?? 'pending',
      paymentMethod: m['payment_method'] as String? ?? 'bank_transfer',
      createdAt:
          DateTime.tryParse(m['created_at'] as String? ?? '') ?? DateTime.now(),
      riderNotes: m['rider_notes'] as String?,
      adminNotes: m['admin_notes'] as String?,
      processedAt: DateTime.tryParse(m['processed_at'] as String? ?? ''),
    );
  }

  final String id;
  final double amount;
  final String status;
  final String paymentMethod;
  final DateTime createdAt;
  final String? riderNotes;
  final String? adminNotes;
  final DateTime? processedAt;

  bool get isPending => status == 'pending' || status == 'approved';

  String get statusLabel => switch (status) {
        'pending' => 'Awaiting review',
        'approved' => 'Approved — paying out',
        'paid' => 'Paid',
        _ => 'Rejected',
      };
}

/// How the rider wants to be paid. Keys match payout_requests.payment_method.
class PayoutMethod {
  const PayoutMethod(this.key, this.label, this.fieldLabel, this.hint);

  final String key;
  final String label;

  /// Label for the single account-reference field this method needs.
  final String fieldLabel;
  final String hint;

  static const all = <PayoutMethod>[
    PayoutMethod(
      'bank_transfer',
      'Bank transfer',
      'IBAN / account number',
      'e.g. EG12 3456 7890 1234',
    ),
    PayoutMethod(
      'mobile_wallet',
      'Mobile wallet',
      'Wallet phone number',
      'e.g. 010 1234 5678',
    ),
    PayoutMethod('cash', 'Cash at the restaurant', 'Pickup note', 'Optional'),
  ];

  static String labelFor(String key) => all
      .firstWhere(
        (m) => m.key == key,
        orElse: () => const PayoutMethod('other', 'Other', 'Details', ''),
      )
      .label;
}

/// Days worked and per-day delivery counts.
class RiderWorkStats {
  const RiderWorkStats({
    required this.windowDays,
    required this.daysWorked,
    required this.deliveries,
    required this.earnings,
    required this.avgPerDay,
    required this.bestDayDeliveries,
    required this.openReports,
    required this.daily,
    this.bestDay,
    this.memberSince,
    this.firstDeliveryAt,
  });

  factory RiderWorkStats.fromMap(Map<String, dynamic> m) {
    final daily = (m['daily'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .map(
          (e) => RiderWorkDay(
            day: DateTime.tryParse(e['day'] as String? ?? '') ?? DateTime.now(),
            deliveries: (e['deliveries'] as num?)?.toInt() ?? 0,
            earnings: (e['earnings'] as num?)?.toDouble() ?? 0,
          ),
        )
        .toList();

    return RiderWorkStats(
      windowDays: (m['window_days'] as num?)?.toInt() ?? 30,
      daysWorked: (m['days_worked'] as num?)?.toInt() ?? 0,
      deliveries: (m['deliveries'] as num?)?.toInt() ?? 0,
      earnings: (m['earnings'] as num?)?.toDouble() ?? 0,
      avgPerDay: (m['avg_per_day'] as num?)?.toDouble() ?? 0,
      bestDayDeliveries: (m['best_day_deliveries'] as num?)?.toInt() ?? 0,
      openReports: (m['open_reports'] as num?)?.toInt() ?? 0,
      daily: daily,
      bestDay: DateTime.tryParse(m['best_day'] as String? ?? ''),
      memberSince: DateTime.tryParse(m['member_since'] as String? ?? ''),
      firstDeliveryAt: DateTime.tryParse(m['first_delivery_at'] as String? ?? ''),
    );
  }

  final int windowDays;
  final int daysWorked;
  final int deliveries;
  final double earnings;
  final double avgPerDay;
  final int bestDayDeliveries;
  final int openReports;
  final List<RiderWorkDay> daily;
  final DateTime? bestDay;
  final DateTime? memberSince;
  final DateTime? firstDeliveryAt;
}

class RiderWorkDay {
  const RiderWorkDay({
    required this.day,
    required this.deliveries,
    required this.earnings,
  });

  final DateTime day;
  final int deliveries;
  final double earnings;
}

class RiderWalletService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<RiderWalletSummary> fetchSummary(String riderId) async {
    final result = await withTimeout(
      _client.rpc('get_rider_wallet_summary', params: {'p_rider_id': riderId}),
    );
    return RiderWalletSummary.fromJson(Map<String, dynamic>.from(result as Map));
  }

  Future<List<Map<String, dynamic>>> fetchTransactions({
    required String riderId,
    int limit = 30,
  }) async {
    final rows = await withTimeout(
      _client.rpc('get_rider_wallet_transactions', params: {
        'p_rider_id': riderId,
        'p_limit': limit,
      }),
    );
    return List<Map<String, dynamic>>.from(
      (rows as List).map((row) => Map<String, dynamic>.from(row as Map)),
    );
  }

  Future<String> requestPayout({
    required String riderId,
    required double amount,
    String paymentMethod = 'bank_transfer',
    Map<String, dynamic>? paymentDetails,
    String? notes,
  }) async {
    final result = await withTimeout(
      _client.rpc('request_rider_payout', params: {
        'p_rider_id': riderId,
        'p_amount': amount,
        'p_payment_method': paymentMethod,
        'p_payment_details': paymentDetails ?? {},
        'p_rider_notes': notes,
      }),
    );
    return Map<String, dynamic>.from(result as Map)['request_id'] as String? ??
        '';
  }

  Future<List<PayoutRequest>> fetchPayoutHistory({
    required String riderId,
    int limit = 30,
  }) async {
    final result = await withTimeout(
      _client.rpc('get_rider_payout_history', params: {
        'p_rider_id': riderId,
        'p_limit': limit,
      }),
    );
    final raw = result as List? ?? const [];
    return raw
        .map((e) => PayoutRequest.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<RiderWorkStats> fetchWorkStats({
    required String riderId,
    int days = 30,
  }) async {
    final result = await withTimeout(
      _client.rpc('get_rider_work_stats', params: {
        'p_rider_id': riderId,
        'p_days': days,
      }),
    );
    return RiderWorkStats.fromMap(Map<String, dynamic>.from(result as Map));
  }
}
