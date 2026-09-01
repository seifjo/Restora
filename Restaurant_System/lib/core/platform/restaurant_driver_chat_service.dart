/// Order-scoped chat between restaurant staff and assigned driver.
library;

import 'dart:async';

import 'package:isis_market/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RestaurantDriverChatMessage {
  const RestaurantDriverChatMessage({
    required this.id,
    required this.senderType,
    required this.body,
    required this.createdAt,
    this.isRead = false,
  });

  factory RestaurantDriverChatMessage.fromMap(Map<String, dynamic> m) {
    return RestaurantDriverChatMessage(
      id: m['id'] as String? ?? '',
      senderType: m['sender_type'] as String? ?? '',
      body: m['body'] as String? ?? '',
      createdAt: DateTime.tryParse(m['created_at'] as String? ?? '') ??
          DateTime.now(),
      isRead: m['is_read'] as bool? ?? false,
    );
  }

  final String id;
  final String senderType;
  final String body;
  final DateTime createdAt;
  final bool isRead;

  bool isMineForStaff(String staffUserId) =>
      senderType == 'restaurant_staff';

  bool isMineForDriver(String riderId) => senderType == 'driver';
}

class RestaurantDriverChatService {
  SupabaseClient? get _client {
    if (!AppConfig.isSupabaseConfigured) return null;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return null;
    return client;
  }

  Future<({String threadId, List<RestaurantDriverChatMessage> messages})> loadForStaff({
    required String orderId,
    required String staffUserId,
  }) async {
    final client = _client;
    if (client == null) {
      return (threadId: '', messages: const <RestaurantDriverChatMessage>[]);
    }

    final result = await client.rpc('get_restaurant_driver_chat', params: {
      'p_order_id': orderId,
      'p_participant_type': 'restaurant',
      'p_participant_id': staffUserId,
      'p_limit': 50,
    });

    final map = Map<String, dynamic>.from(result as Map);
    final threadId = map['thread_id'] as String? ?? '';
    final raw = map['messages'] as List? ?? const [];
    final messages = raw
        .map((m) => RestaurantDriverChatMessage.fromMap(
              Map<String, dynamic>.from(m as Map),
            ))
        .toList();
    return (threadId: threadId, messages: messages);
  }

  Future<void> sendAsStaff({
    required String orderId,
    required String staffUserId,
    required String body,
  }) async {
    final client = _client;
    if (client == null) return;

    await client.rpc('send_restaurant_driver_chat', params: {
      'p_order_id': orderId,
      'p_participant_type': 'restaurant',
      'p_participant_id': staffUserId,
      'p_body': body,
    });
  }

  RealtimeChannel? subscribe({
    required String threadId,
    required void Function() onNewMessage,
  }) {
    final client = _client;
    if (client == null || threadId.isEmpty) return null;

    return client
        .channel('restaurant-driver-chat-$threadId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'chat_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'thread_id',
            value: threadId,
          ),
          callback: (_) => onNewMessage(),
        )
        .subscribe();
  }
}
