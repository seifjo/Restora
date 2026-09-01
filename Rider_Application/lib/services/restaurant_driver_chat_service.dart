/// Order-scoped chat between restaurant and assigned driver.
library;

import 'dart:async';

import 'package:restora_rider/config.dart';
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

  bool get isMine => senderType == 'driver';
}

class RestaurantDriverChatService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<({String threadId, List<RestaurantDriverChatMessage> messages})> load({
    required String orderId,
    required String riderId,
  }) async {
    final result = await withTimeout(
      _client.rpc('get_restaurant_driver_chat', params: {
        'p_order_id': orderId,
        'p_participant_type': 'driver',
        'p_participant_id': riderId,
        'p_limit': 50,
      }),
    );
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

  Future<void> send({
    required String orderId,
    required String riderId,
    required String body,
  }) async {
    await withTimeout(
      _client.rpc('send_restaurant_driver_chat', params: {
        'p_order_id': orderId,
        'p_participant_type': 'driver',
        'p_participant_id': riderId,
        'p_body': body,
      }),
    );
  }

  RealtimeChannel subscribe({
    required String threadId,
    required void Function() onNewMessage,
  }) {
    return _client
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
