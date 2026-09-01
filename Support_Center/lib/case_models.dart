/// Models for the case console: the taxonomy, the enriched case row shared by
/// every result table, the message centre, callbacks and saved searches.
library;

int _int(Object? v) => v is int ? v : int.tryParse('${v ?? ''}') ?? 0;
int? _intOrNull(Object? v) =>
    v == null ? null : (v is int ? v : int.tryParse(v.toString()));
DateTime? _date(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString());
String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString();
  return s.isEmpty || s == 'null' ? null : s;
}

List<String> _strList(Object? v) {
  if (v is List) {
    return v.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }
  return const [];
}

/// One node of the FAQ taxonomy. The console holds the flat list and resolves
/// parents locally, which is cheaper than a request per level while the agent
/// drills down.
class FaqNode {
  const FaqNode({
    required this.id,
    required this.name,
    required this.level,
    required this.appliesTo,
    this.parentId,
  });

  factory FaqNode.fromMap(Map<String, dynamic> m) => FaqNode(
        id: m['id']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        level: _int(m['level']),
        appliesTo: m['applies_to']?.toString() ?? 'any',
        parentId: _str(m['parent_id']),
      );

  final String id;
  final String name;
  final int level;
  final String appliesTo;
  final String? parentId;
}

class FaqTree {
  FaqTree(this.nodes);

  final List<FaqNode> nodes;

  Iterable<FaqNode> get roots => nodes.where((n) => n.parentId == null);

  Iterable<FaqNode> childrenOf(String? parentId) =>
      nodes.where((n) => n.parentId == parentId);

  FaqNode? byId(String? id) {
    if (id == null) return null;
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  /// Root-first names leading to [id], for a breadcrumb.
  List<String> pathTo(String? id) {
    final out = <String>[];
    var node = byId(id);
    while (node != null) {
      out.insert(0, node.name);
      node = byId(node.parentId);
    }
    return out;
  }
}

/// A case as shown in Case Search and My Case. Mirrors `support_case_rows`.
class CaseRow {
  const CaseRow({
    required this.id,
    required this.reference,
    required this.requesterType,
    required this.status,
    required this.priority,
    required this.tier,
    required this.urgencyMinutes,
    required this.unreadForAgent,
    required this.myTags,
    required this.faqPath,
    this.requesterName,
    this.requesterPhone,
    this.caseType,
    this.subject,
    this.queueName,
    this.ownerName,
    this.assignedAgentId,
    this.faqNodeId,
    this.orderId,
    this.orderReference,
    this.orderNumber,
    this.orderStatus,
    this.restaurantName,
    this.createdAt,
    this.lastMessageAt,
    this.visitMinutesLeft,
    this.processingMinutesLeft,
    this.callbackId,
    this.callbackAt,
    this.callbackMinutesLeft,
    this.reminderAt,
    this.myNote,
    this.slaResolutionDueAt,
    this.slaBreached = false,
  });

  factory CaseRow.fromMap(Map<String, dynamic> m) => CaseRow(
        id: m['id']?.toString() ?? '',
        reference: m['reference']?.toString() ?? '',
        requesterType: m['requester_type']?.toString() ?? 'customer',
        status: m['status']?.toString() ?? 'new',
        priority: m['priority']?.toString() ?? 'medium',
        tier: _int(m['tier']) == 0 ? 1 : _int(m['tier']),
        urgencyMinutes: _int(m['urgency_minutes']),
        unreadForAgent: _int(m['unread_for_agent']),
        myTags: _strList(m['my_tags']),
        faqPath: _strList(m['faq_path']),
        requesterName: _str(m['requester_name']),
        requesterPhone: _str(m['requester_phone']),
        caseType: _str(m['case_type']),
        subject: _str(m['subject']),
        queueName: _str(m['queue_name']),
        ownerName: _str(m['owner_name']),
        assignedAgentId: _str(m['assigned_agent_id']),
        faqNodeId: _str(m['faq_node_id']),
        orderId: _str(m['order_id']),
        orderReference: _str(m['order_reference']),
        orderNumber: _intOrNull(m['order_number']),
        orderStatus: _str(m['order_status']),
        restaurantName: _str(m['restaurant_name']),
        createdAt: _date(m['created_at']),
        lastMessageAt: _date(m['last_message_at']),
        visitMinutesLeft: _intOrNull(m['visit_minutes_left']),
        processingMinutesLeft: _intOrNull(m['processing_minutes_left']),
        callbackId: _str(m['callback_id']),
        callbackAt: _date(m['callback_at']),
        callbackMinutesLeft: _intOrNull(m['callback_minutes_left']),
        reminderAt: _date(m['reminder_at']),
        myNote: _str(m['my_note']),
        slaResolutionDueAt: _date(m['sla_resolution_due_at']),
        slaBreached: m['sla_resolution_breached'] == true,
      );

  final String id;
  final String reference;
  final String requesterType;
  final String status;
  final String priority;
  final int tier;
  final int urgencyMinutes;
  final int unreadForAgent;
  final List<String> myTags;
  final List<String> faqPath;
  final String? requesterName;
  final String? requesterPhone;
  final String? caseType;
  final String? subject;
  final String? queueName;
  final String? ownerName;
  final String? assignedAgentId;
  final String? faqNodeId;
  final String? orderId;
  final String? orderReference;
  final int? orderNumber;
  final String? orderStatus;
  final String? restaurantName;
  final DateTime? createdAt;
  final DateTime? lastMessageAt;
  final int? visitMinutesLeft;
  final int? processingMinutesLeft;
  final String? callbackId;
  final DateTime? callbackAt;
  final int? callbackMinutesLeft;
  final DateTime? reminderAt;
  final String? myNote;
  final DateTime? slaResolutionDueAt;
  final bool slaBreached;

  /// "Tier 1 processing" or "Closed", the way the status column reads.
  String get statusLabel => switch (status) {
        'closed' => 'Closed',
        'resolved' => 'Resolved',
        'pending' => 'Tier $tier pending',
        _ => 'Tier $tier processing',
      };

  String get requesterLabel => switch (requesterType) {
        'rider' => 'Courier',
        'merchant' => 'Merchant',
        _ => 'Customer',
      };

  bool get isOverdue =>
      slaBreached ||
      (visitMinutesLeft != null && visitMinutesLeft! < 0) ||
      (processingMinutesLeft != null && processingMinutesLeft! < 0);

  String get orderLabel {
    if (orderReference != null && orderReference!.length >= 4) {
      return '#${orderReference!.substring(orderReference!.length - 4)}';
    }
    if (orderNumber != null) return '#$orderNumber';
    return '';
  }
}

class CasePage {
  const CasePage({required this.total, required this.rows});

  factory CasePage.fromMap(Map<String, dynamic> m) => CasePage(
        total: _int(m['total']),
        rows: ((m['rows'] as List?) ?? const [])
            .map((e) => CaseRow.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  final int total;
  final List<CaseRow> rows;

  static const empty = CasePage(total: 0, rows: []);
}

/// The seven work buckets on the My Case screen.
enum CaseBucket {
  unsolved('unsolved', 'My unsolved cases'),
  upgraded('upgraded', 'Upgraded not closed'),
  timeout('timeout', 'Timeout'),
  callback('callback', 'Follow-up callback'),
  reminded('reminded', 'Being reminded'),
  updated('updated', 'Being updated'),
  all('all', 'All');

  const CaseBucket(this.key, this.label);

  final String key;
  final String label;
}

class CaseCounts {
  const CaseCounts(this._byKey);

  factory CaseCounts.fromMap(Map<String, dynamic> m) => CaseCounts(
        {for (final e in m.entries) e.key: _int(e.value)},
      );

  final Map<String, int> _byKey;

  static const empty = CaseCounts({});

  int of(CaseBucket bucket) => _byKey[bucket.key] ?? 0;
}

/// The five channels of the message centre.
enum MessageChannel {
  callbackAppointment('callback_appointment', 'Callback appointment'),
  system('system', 'System message'),
  sms('sms', 'SMS notification'),
  reminder('reminder', 'Reminder message'),
  outboundResult('outbound_result', 'Outbound result notification');

  const MessageChannel(this.key, this.label);

  final String key;
  final String label;
}

class AgentMessage {
  const AgentMessage({
    required this.id,
    required this.channel,
    required this.title,
    required this.isRead,
    this.body,
    this.conversationId,
    this.caseReference,
    this.createdAt,
  });

  factory AgentMessage.fromMap(Map<String, dynamic> m) => AgentMessage(
        id: m['id']?.toString() ?? '',
        channel: m['channel']?.toString() ?? 'system',
        title: m['title']?.toString() ?? '',
        isRead: m['read_at'] != null,
        body: _str(m['body']),
        conversationId: _str(m['conversation_id']),
        caseReference: _str(m['case_reference']),
        createdAt: _date(m['created_at']),
      );

  final String id;
  final String channel;
  final String title;
  final bool isRead;
  final String? body;
  final String? conversationId;
  final String? caseReference;
  final DateTime? createdAt;
}

class MessageCentre {
  const MessageCentre({required this.rows, required this.unread});

  factory MessageCentre.fromMap(Map<String, dynamic> m) => MessageCentre(
        rows: ((m['rows'] as List?) ?? const [])
            .map((e) =>
                AgentMessage.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList(),
        unread: {
          for (final e in ((m['unread'] as Map?) ?? const {}).entries)
            e.key.toString(): _int(e.value),
        },
      );

  final List<AgentMessage> rows;
  final Map<String, int> unread;

  static const empty = MessageCentre(rows: [], unread: {});

  int unreadOf(MessageChannel channel) => unread[channel.key] ?? 0;

  int get unreadTotal => unread.values.fold(0, (a, b) => a + b);
}

class SavedSearch {
  const SavedSearch({
    required this.id,
    required this.name,
    required this.filters,
  });

  factory SavedSearch.fromMap(Map<String, dynamic> m) => SavedSearch(
        id: m['id']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        filters: Map<String, dynamic>.from(
          (m['filters'] as Map?) ?? const {},
        ),
      );

  final String id;
  final String name;
  final Map<String, dynamic> filters;
}
