/// Platform admin API calls.
library;

import 'package:master_system_dash/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PlatformStats {
  const PlatformStats({
    required this.restaurants,
    required this.ordersToday,
    required this.ordersTotal,
    required this.pendingRestaurantApps,
    required this.pendingDriverApps,
    required this.activeDrivers,
    required this.revenueToday,
    required this.customers,
  });

  factory PlatformStats.fromJson(Map<String, dynamic> json) {
    return PlatformStats(
      restaurants: (json['restaurants'] as num?)?.toInt() ?? 0,
      ordersToday: (json['orders_today'] as num?)?.toInt() ?? 0,
      ordersTotal: (json['orders_total'] as num?)?.toInt() ?? 0,
      pendingRestaurantApps:
          (json['pending_restaurant_apps'] as num?)?.toInt() ?? 0,
      pendingDriverApps: (json['pending_driver_apps'] as num?)?.toInt() ?? 0,
      activeDrivers: (json['active_drivers'] as num?)?.toInt() ?? 0,
      revenueToday: (json['revenue_today'] as num?)?.toDouble() ?? 0,
      customers: (json['customers'] as num?)?.toInt() ?? 0,
    );
  }

  final int restaurants;
  final int ordersToday;
  final int ordersTotal;
  final int pendingRestaurantApps;
  final int pendingDriverApps;
  final int activeDrivers;
  final double revenueToday;
  final int customers;
}

class AdminService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<PlatformStats> fetchStats() async {
    final result = await withTimeout(
      _client.rpc('get_platform_dashboard_stats'),
    );
    return PlatformStats.fromJson(Map<String, dynamic>.from(result as Map));
  }

  Future<List<Map<String, dynamic>>> fetchRestaurantApplications({
    String status = 'pending',
  }) async {
    final rows = await withTimeout(
      _client.rpc('list_restaurant_applications', params: {
        'p_status': status,
        'p_limit': 50,
      }),
    );
    return List<Map<String, dynamic>>.from(
      (rows as List).map((r) => Map<String, dynamic>.from(r as Map)),
    );
  }

  Future<List<Map<String, dynamic>>> fetchDriverApplications({
    String status = 'pending',
  }) async {
    final rows = await withTimeout(
      _client.rpc('list_driver_applications', params: {
        'p_status': status,
        'p_limit': 50,
      }),
    );
    return List<Map<String, dynamic>>.from(
      (rows as List).map((r) => Map<String, dynamic>.from(r as Map)),
    );
  }

  Future<void> reviewRestaurantApplication({
    required String applicationId,
    required String action,
    String? rejectionReason,
  }) async {
    await withTimeout(
      _client.rpc('review_restaurant_application', params: {
        'p_application_id': applicationId,
        'p_action': action,
        'p_rejection_reason': rejectionReason,
      }),
    );
  }

  Future<void> reviewDriverApplication({
    required String applicationId,
    required String action,
    String? rejectionReason,
  }) async {
    await withTimeout(
      _client.rpc('review_driver_application', params: {
        'p_application_id': applicationId,
        'p_action': action,
        'p_rejection_reason': rejectionReason,
      }),
    );
  }

  Future<bool> isPlatformAdmin() async {
    try {
      await fetchStats();
      return true;
    } catch (_) {
      return false;
    }
  }
}
