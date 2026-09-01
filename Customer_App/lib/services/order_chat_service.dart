/// Order-scoped chat with driver via Supabase RPCs.
library;

import 'dart:async';

import 'package:restora_customer/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderType,
    required this.body,
    required this.createdAt,
    this.isRead = false,
  });

  factory ChatMessage.fromMap(Map<String, dynamic> m) {
    return ChatMessage(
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

  bool get isMine => senderType == 'customer';
}

class OrderChatService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<({String threadId, List<ChatMessage> messages})> load({
    required String orderId,
    required String customerId,
  }) async {
    final result = await withTimeout(
      _client.rpc('get_order_chat', params: {
        'p_order_id': orderId,
        'p_participant_type': 'customer',
        'p_participant_id': customerId,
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
    required String customerId,
    required String body,
  }) async {
    await withTimeout(
      _client.rpc('send_order_chat', params: {
        'p_order_id': orderId,
        'p_participant_type': 'customer',
        'p_participant_id': customerId,
        'p_body': body,
      }),
    );
  }

  RealtimeChannel subscribe({
    required String threadId,
    required void Function() onNewMessage,
  }) {
    return _client
        .channel('order-chat-$threadId')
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
