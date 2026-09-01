/// Help & Support conversations with the Support Center, via Supabase RPCs.
library;

import 'package:restora_customer/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupportMessage {
  const SupportMessage({
    required this.id,
    required this.senderKind,
    required this.body,
    required this.createdAt,
    this.senderName,
  });

  factory SupportMessage.fromMap(Map<String, dynamic> m) {
    return SupportMessage(
      id: m['id'] as String? ?? '',
      senderKind: m['sender_kind'] as String? ?? 'requester',
      body: m['body'] as String? ?? '',
      createdAt:
          DateTime.tryParse(m['created_at'] as String? ?? '') ?? DateTime.now(),
      senderName: m['sender_name'] as String?,
    );
  }

  final String id;
  final String senderKind;
  final String body;
  final DateTime createdAt;
  final String? senderName;

  bool get isMine => senderKind == 'requester';
  bool get isSystem => senderKind == 'system';
}

class SupportConversation {
  const SupportConversation({
    required this.id,
    required this.reference,
    required this.status,
    required this.createdAt,
    this.subject,
    this.orderId,
    this.agentName,
    this.lastMessage,
    this.lastMessageAt,
    this.unread = 0,
    this.canRate = false,
  });

  factory SupportConversation.fromMap(Map<String, dynamic> m) {
    return SupportConversation(
      id: m['id'] as String? ?? '',
      reference: m['reference'] as String? ?? '',
      status: m['status'] as String? ?? 'new',
      createdAt:
          DateTime.tryParse(m['created_at'] as String? ?? '') ?? DateTime.now(),
      subject: m['subject'] as String?,
      orderId: m['order_id'] as String?,
      agentName: m['agent_name'] as String?,
      lastMessage: m['last_message'] as String?,
      lastMessageAt: DateTime.tryParse(m['last_message_at'] as String? ?? ''),
      unread: (m['unread'] as num?)?.toInt() ?? 0,
      canRate: m['can_rate'] == true,
    );
  }

  final String id;
  final String reference;
  final String status;
  final DateTime createdAt;
  final String? subject;
  final String? orderId;
  final String? agentName;
  final String? lastMessage;
  final DateTime? lastMessageAt;
  final int unread;
  final bool canRate;

  bool get isOpen => status != 'resolved' && status != 'closed';
  bool get isClosed => status == 'closed';
}

/// Issue categories offered to the customer. Keys match
/// support_ticket_categories.key so the agent sees the right priority.
class SupportTopic {
  const SupportTopic(this.key, this.en, this.ar);

  final String key;
  final String en;
  final String ar;

  static const all = <SupportTopic>[
    SupportTopic('late_delivery', 'Late delivery', 'التوصيل متأخر'),
    SupportTopic('missing_item', 'Missing item', 'عنصر ناقص'),
    SupportTopic('wrong_item', 'Wrong item', 'عنصر خطأ'),
    SupportTopic('order_issue', 'Problem with my order', 'مشكلة في الطلب'),
    SupportTopic('cancel_order', 'Cancel my order', 'إلغاء الطلب'),
    SupportTopic('refund', 'Refund request', 'طلب استرداد'),
    SupportTopic('payment', 'Payment problem', 'مشكلة في الدفع'),
    SupportTopic('account_issue', 'Account problem', 'مشكلة في الحساب'),
    SupportTopic('app_issue', 'App problem', 'مشكلة في التطبيق'),
    SupportTopic('other', 'Something else', 'شيء آخر'),
  ];
}

class SupportService {
  SupabaseClient get _client => Supabase.instance.client;

  static const _requesterType = 'customer';

  /// Opens a conversation, or reuses the customer's existing open one for the
  /// same order so tapping Help twice does not create duplicate work.
  Future<String> openConversation({
    required String customerId,
    String? subject,
    String? orderId,
    String? categoryKey,
    String? firstMessage,
  }) async {
    final result = await withTimeout(
      _client.rpc('open_support_conversation', params: {
        'p_requester_type': _requesterType,
        'p_requester_id': customerId,
        'p_subject': subject,
        'p_order_id': orderId,
        'p_queue_key': 'customer_support',
        'p_category_key': categoryKey,
        'p_first_message': firstMessage,
      }),
    );
    final map = Map<String, dynamic>.from(result as Map);
    return map['conversation_id'] as String? ?? '';
  }

  Future<List<SupportConversation>> listConversations({
    required String customerId,
  }) async {
    final result = await withTimeout(
      _client.rpc('list_my_support_conversations', params: {
        'p_requester_type': _requesterType,
        'p_requester_id': customerId,
        'p_limit': 30,
      }),
    );
    final raw = result as List? ?? const [];
    return raw
        .map((e) =>
            SupportConversation.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<({SupportConversation conversation, List<SupportMessage> messages})>
      loadThread({
    required String conversationId,
    required String customerId,
  }) async {
    final result = await withTimeout(
      _client.rpc('get_support_thread', params: {
        'p_conversation_id': conversationId,
        'p_requester_type': _requesterType,
        'p_requester_id': customerId,
        'p_limit': 100,
      }),
    );
    final map = Map<String, dynamic>.from(result as Map);
    final conversation = SupportConversation.fromMap(
      Map<String, dynamic>.from(map['conversation'] as Map),
    );
    final messages = (map['messages'] as List? ?? const [])
        .map((e) => SupportMessage.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
    return (conversation: conversation, messages: messages);
  }

  /// [clientNonce] makes a retry after a network failure idempotent.
  Future<void> sendMessage({
    required String conversationId,
    required String customerId,
    required String body,
    required String clientNonce,
  }) async {
    await withTimeout(
      _client.rpc('send_support_message', params: {
        'p_conversation_id': conversationId,
        'p_requester_type': _requesterType,
        'p_requester_id': customerId,
        'p_body': body,
        'p_client_nonce': clientNonce,
      }),
    );
  }

  Future<void> rate({
    required String conversationId,
    required String customerId,
    required int rating,
    String? comment,
  }) async {
    await withTimeout(
      _client.rpc('rate_support_conversation', params: {
        'p_conversation_id': conversationId,
        'p_requester_type': _requesterType,
        'p_requester_id': customerId,
        'p_rating': rating,
        'p_comment': comment,
      }),
    );
  }

  RealtimeChannel subscribe({
    required String conversationId,
    required void Function() onChange,
  }) {
    return _client
        .channel('support-$conversationId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'support_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (_) => onChange(),
        )
        .subscribe();
  }
}
