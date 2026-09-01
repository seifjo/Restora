/// Order-scoped chat with customer via Supabase RPCs.
library;

import 'package:restora_rider/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderType,
    required this.body,
    required this.createdAt,
  });

  factory ChatMessage.fromMap(Map<String, dynamic> m) {
    return ChatMessage(
      id: m['id'] as String? ?? '',
      senderType: m['sender_type'] as String? ?? '',
      body: m['body'] as String? ?? '',
      createdAt: DateTime.tryParse(m['created_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  final String id;
  final String senderType;
  final String body;
  final DateTime createdAt;

  bool get isMine => senderType == 'driver';
}

class OrderChatService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<({String threadId, List<ChatMessage> messages})> load({
    required String orderId,
    required String riderId,
  }) async {
    final result = await withTimeout(
      _client.rpc('get_order_chat', params: {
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
        .map((m) => ChatMessage.fromMap(Map<String, dynamic>.from(m as Map)))
        .toList();
    return (threadId: threadId, messages: messages);
  }

  Future<void> send({
    required String orderId,
    required String riderId,
    required String body,
  }) async {
    await withTimeout(
      _client.rpc('send_order_chat', params: {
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
        .channel('rider-order-chat-$threadId')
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
