/// Aggregated customer account figures for the profile screen.
library;

import 'package:restora_customer/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FavouriteRestaurant {
  const FavouriteRestaurant({
    required this.restaurantId,
    required this.name,
    required this.orderCount,
  });

  final String restaurantId;
  final String name;
  final int orderCount;
}

class CustomerAccountSummary {
  const CustomerAccountSummary({
    required this.id,
    required this.name,
    required this.totalOrders,
    required this.completedOrders,
    required this.cancelledOrders,
    required this.activeOrders,
    required this.totalSpend,
    required this.addressCount,
    required this.supportConversations,
    this.email,
    this.phone,
    this.status,
    this.memberSince,
    this.favourite,
  });

  factory CustomerAccountSummary.fromMap(Map<String, dynamic> m) {
    final fav = m['favourite_restaurant'];
    return CustomerAccountSummary(
      id: m['id'] as String? ?? '',
      name: m['name'] as String? ?? '',
      email: m['email'] as String?,
      phone: m['phone'] as String?,
      status: m['status'] as String?,
      memberSince: DateTime.tryParse(m['member_since'] as String? ?? ''),
      totalOrders: (m['total_orders'] as num?)?.toInt() ?? 0,
      completedOrders: (m['completed_orders'] as num?)?.toInt() ?? 0,
      cancelledOrders: (m['cancelled_orders'] as num?)?.toInt() ?? 0,
      activeOrders: (m['active_orders'] as num?)?.toInt() ?? 0,
      totalSpend: (m['total_spend'] as num?)?.toDouble() ?? 0,
      addressCount: (m['address_count'] as num?)?.toInt() ?? 0,
      supportConversations:
          (m['support_conversations'] as num?)?.toInt() ?? 0,
      favourite: fav is Map
          ? FavouriteRestaurant(
              restaurantId: fav['restaurant_id']?.toString() ?? '',
              name: fav['restaurant_name']?.toString() ?? '',
              orderCount: (fav['order_count'] as num?)?.toInt() ?? 0,
            )
          : null,
    );
  }

  final String id;
  final String name;
  final String? email;
  final String? phone;
  final String? status;
  final DateTime? memberSince;
  final int totalOrders;
  final int completedOrders;
  final int cancelledOrders;
  final int activeOrders;
  final double totalSpend;
  final int addressCount;
  final int supportConversations;
  final FavouriteRestaurant? favourite;

  bool get hasPhone => (phone ?? '').trim().length >= 6;
}

class CustomerAccountService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<CustomerAccountSummary> fetchSummary() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) {
      throw StateError('Not signed in');
    }
    final result = await withTimeout(
      _client.rpc('get_customer_account_summary', params: {
        'p_customer_id': uid,
      }),
    );
    return CustomerAccountSummary.fromMap(
      Map<String, dynamic>.from(result as Map),
    );
  }

  /// The phone currently stored on the customer row, if any.
  Future<String?> fetchPhone() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return null;
    final row = await withTimeout(
      _client.from('customers').select('phone').eq('id', uid).maybeSingle(),
    );
    return row == null ? null : row['phone'] as String?;
  }

  Future<void> savePhone(String phone) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    await withTimeout(
      _client.from('customers').update({
        'phone': phone.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', uid),
    );
  }
}
