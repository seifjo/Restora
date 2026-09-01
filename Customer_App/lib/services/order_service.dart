/// Customer order history & tracking.
library;

import 'dart:async';

import 'package:restora_customer/config.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class OrderService {
  SupabaseClient get _client => Supabase.instance.client;

  static const _pollInterval = Duration(seconds: 8);

  Future<List<CustomerOrder>> fetchMyOrders() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return [];

    final rows = await withTimeout(
      _client
          .from('orders')
          .select()
          .eq('customer_id', uid)
          // An order held for a card payment is not a placed order, so it never
          // appears in history. Abandoned ones are discarded at checkout; this
          // also hides any left behind by an app crash mid-payment.
          .eq('awaiting_payment', false)
          .order('created_at', ascending: false)
          .limit(50),
    );
    return (rows as List)
        .map((r) => CustomerOrder.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<CustomerOrder?> fetchOrder(String orderId) async {
    final row = await withTimeout(
      _client.from('orders').select().eq('id', orderId).maybeSingle(),
    );
    if (row == null) return null;
    return CustomerOrder.fromMap(Map<String, dynamic>.from(row));
  }

  Future<List<OrderStatusEvent>> fetchStatusTimeline(String orderId) async {
    final rows = await withTimeout(
      _client
          .from('order_status_events')
          .select()
          .eq('order_id', orderId)
          .order('created_at'),
    );
    return (rows as List)
        .map((r) => OrderStatusEvent.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchOrderItems(String orderId) async {
    final rows = await withTimeout(
      _client.from('order_items').select().eq('order_id', orderId),
    );
    return (rows as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
  }

  /// Live rider position when order is out for delivery.
  Future<Map<String, dynamic>?> fetchRiderLocation(String riderId) async {
    final row = await withTimeout(
      _client
          .from('rider_locations')
          .select()
          .eq('rider_id', riderId)
          .maybeSingle(),
    );
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  /// Polls orders every 8s (works without Supabase Realtime enabled).
  Stream<List<CustomerOrder>> watchActiveOrders() {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const Stream.empty();

    late StreamController<List<CustomerOrder>> controller;
    Timer? timer;
    var active = true;

    Future<void> poll() async {
      if (!active) return;
      try {
        final orders = await fetchMyOrders();
        if (active && !controller.isClosed) controller.add(orders);
      } catch (e, st) {
        if (active && !controller.isClosed) controller.addError(e, st);
      }
    }

    controller = StreamController<List<CustomerOrder>>(
      onListen: () {
        poll();
        timer = Timer.periodic(_pollInterval, (_) => poll());
      },
      onCancel: () {
        active = false;
        timer?.cancel();
      },
    );

    return controller.stream;
  }
}
