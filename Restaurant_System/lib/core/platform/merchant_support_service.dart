/// Merchant support conversations with the Support Center.
library;

import 'package:isis_market/core/platform/supabase_cloud_helper.dart';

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
      id: m['id']?.toString() ?? '',
      senderKind: m['sender_kind']?.toString() ?? 'requester',
      body: m['body']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(m['created_at']?.toString() ?? '') ?? DateTime.now(),
      senderName: m['sender_name']?.toString(),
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
      id: m['id']?.toString() ?? '',
      reference: m['reference']?.toString() ?? '',
      status: m['status']?.toString() ?? 'new',
      createdAt:
          DateTime.tryParse(m['created_at']?.toString() ?? '') ?? DateTime.now(),
      subject: m['subject']?.toString(),
      orderId: m['order_id']?.toString(),
      agentName: m['agent_name']?.toString(),
      lastMessage: m['last_message']?.toString(),
      lastMessageAt: DateTime.tryParse(m['last_message_at']?.toString() ?? ''),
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

  String get statusLabel => switch (status) {
        'new' || 'waiting' => 'Waiting for an agent',
        'active' => 'Agent is helping you',
        'pending' => 'In progress',
        'resolved' => 'Resolved',
        _ => 'Closed',
      };
}

/// Issue types a merchant can report. Keys match support_ticket_categories.key.
class SupportTopic {
  const SupportTopic(this.key, this.label);

  final String key;
  final String label;

  static const all = <SupportTopic>[
    SupportTopic('order_issue', 'Problem with an order'),
    SupportTopic('rider_issue', 'Rider problem'),
    SupportTopic('delivery_issue', 'Delivery problem'),
    SupportTopic('payment', 'Payments or payouts'),
    SupportTopic('wallet', 'Wallet or balance'),
    SupportTopic('coupon', 'Coupons and promotions'),
    SupportTopic('account_issue', 'Restaurant account'),
    SupportTopic('technical_issue', 'Technical issue'),
    SupportTopic('app_issue', 'App problem'),
    SupportTopic('other', 'Something else'),
  ];
}

class MerchantSupportService {
  static const _requesterType = 'merchant';

  /// Opens a conversation, reusing an existing open one for the same order.
  Future<String> openConversation({
    required String restaurantId,
    String? subject,
    String? orderId,
    String? categoryKey,
    String? firstMessage,
  }) async {
    final result = await cloudRpc(
      (client) => client.rpc('open_support_conversation', params: {
        'p_requester_type': _requesterType,
        'p_requester_id': restaurantId,
        'p_subject': subject,
        'p_order_id': orderId,
        'p_queue_key': 'merchant_support',
        'p_category_key': categoryKey,
        'p_first_message': firstMessage,
      }),
    );
    final map = Map<String, dynamic>.from(result as Map);
    return map['conversation_id']?.toString() ?? '';
  }

  Future<List<SupportConversation>> listConversations({
    required String restaurantId,
  }) async {
    final result = await cloudRpc(
      (client) => client.rpc('list_my_support_conversations', params: {
        'p_requester_type': _requesterType,
        'p_requester_id': restaurantId,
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
    required String restaurantId,
  }) async {
    final result = await cloudRpc(
      (client) => client.rpc('get_support_thread', params: {
        'p_conversation_id': conversationId,
        'p_requester_type': _requesterType,
        'p_requester_id': restaurantId,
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
    required String restaurantId,
    required String body,
    required String clientNonce,
  }) async {
    await cloudRpc(
      (client) => client.rpc('send_support_message', params: {
        'p_conversation_id': conversationId,
        'p_requester_type': _requesterType,
        'p_requester_id': restaurantId,
        'p_body': body,
        'p_client_nonce': clientNonce,
      }),
    );
  }

  Future<void> rate({
    required String conversationId,
    required String restaurantId,
    required int rating,
    String? comment,
  }) async {
    await cloudRpc(
      (client) => client.rpc('rate_support_conversation', params: {
        'p_conversation_id': conversationId,
        'p_requester_type': _requesterType,
        'p_requester_id': restaurantId,
        'p_rating': rating,
        'p_comment': comment,
      }),
    );
  }

  /// Recent orders, used to attach context to a new support request.
  Future<List<Map<String, dynamic>>> recentOrders({
    required String restaurantId,
  }) async {
    final rows = await cloudRpc(
      (client) => client
          .from('orders')
          .select('id, order_number, status, created_at')
          .eq('restaurant_id', restaurantId)
          .order('created_at', ascending: false)
          .limit(15),
    );
    return (rows as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }
}
