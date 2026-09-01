/// Rider reports filed against a specific delivery.
///
/// Reports stay attached to the order so support agents see them alongside the
/// order context, without the rider having to open a chat.
library;

import 'package:restora_rider/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A reportable problem. Keys match the order_reports.category check.
class ReportCategory {
  const ReportCategory(this.key, this.label, this.defaultSeverity);

  final String key;
  final String label;
  final String defaultSeverity;

  static const all = <ReportCategory>[
    ReportCategory('customer_unreachable', 'Customer not answering', 'normal'),
    ReportCategory('wrong_address', 'Address is wrong', 'high'),
    ReportCategory('customer_refused', 'Customer refused the order', 'high'),
    ReportCategory('restaurant_delay', 'Restaurant is delaying me', 'normal'),
    ReportCategory('order_not_ready', 'Order was not ready', 'normal'),
    ReportCategory('missing_item', 'Item missing from the order', 'normal'),
    ReportCategory('damaged_order', 'Order is damaged', 'high'),
    ReportCategory('payment_issue', 'Payment problem', 'high'),
    ReportCategory('vehicle_problem', 'My vehicle broke down', 'high'),
    ReportCategory('traffic_delay', 'Stuck in traffic', 'low'),
    ReportCategory('accident', 'I had an accident', 'critical'),
    ReportCategory('safety_concern', 'I feel unsafe', 'critical'),
    ReportCategory('other', 'Something else', 'normal'),
  ];

  static String labelFor(String key) => all
      .firstWhere(
        (c) => c.key == key,
        orElse: () => const ReportCategory('other', 'Other', 'normal'),
      )
      .label;
}

const kReportSeverities = <String>['low', 'normal', 'high', 'critical'];

class OrderReport {
  const OrderReport({
    required this.id,
    required this.orderId,
    required this.category,
    required this.severity,
    required this.description,
    required this.status,
    required this.createdAt,
    this.orderNumber,
    this.photoUrl,
    this.resolutionNote,
    this.resolvedAt,
  });

  factory OrderReport.fromMap(Map<String, dynamic> m) {
    return OrderReport(
      id: m['id'] as String? ?? '',
      orderId: m['order_id'] as String? ?? '',
      category: m['category'] as String? ?? 'other',
      severity: m['severity'] as String? ?? 'normal',
      description: m['description'] as String? ?? '',
      status: m['status'] as String? ?? 'open',
      createdAt:
          DateTime.tryParse(m['created_at'] as String? ?? '') ?? DateTime.now(),
      orderNumber: (m['order_number'] as num?)?.toInt(),
      photoUrl: m['photo_url'] as String?,
      resolutionNote: m['resolution_note'] as String?,
      resolvedAt: DateTime.tryParse(m['resolved_at'] as String? ?? ''),
    );
  }

  final String id;
  final String orderId;
  final String category;
  final String severity;
  final String description;
  final String status;
  final DateTime createdAt;
  final int? orderNumber;
  final String? photoUrl;
  final String? resolutionNote;
  final DateTime? resolvedAt;

  String get categoryLabel => ReportCategory.labelFor(category);

  String get statusLabel => switch (status) {
        'open' => 'Waiting for support',
        'acknowledged' => 'Support is on it',
        'resolved' => 'Resolved',
        _ => 'Dismissed',
      };

  bool get isOpen => status == 'open' || status == 'acknowledged';
}

class OrderReportService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<String> submit({
    required String orderId,
    required String riderId,
    required String category,
    required String description,
    String severity = 'normal',
    double? latitude,
    double? longitude,
  }) async {
    final result = await withTimeout(
      _client.rpc('submit_order_report', params: {
        'p_order_id': orderId,
        'p_rider_id': riderId,
        'p_category': category,
        'p_description': description,
        'p_severity': severity,
        'p_latitude': latitude,
        'p_longitude': longitude,
      }),
      seconds: 20,
    );
    return Map<String, dynamic>.from(result as Map)['report_id'] as String? ??
        '';
  }

  /// Reports for one order, or every recent report when [orderId] is null.
  Future<List<OrderReport>> list({
    required String riderId,
    String? orderId,
    int limit = 50,
  }) async {
    final result = await withTimeout(
      _client.rpc('get_rider_order_reports', params: {
        'p_rider_id': riderId,
        'p_order_id': orderId,
        'p_limit': limit,
      }),
    );
    final raw = result as List? ?? const [];
    return raw
        .map((e) => OrderReport.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }
}
