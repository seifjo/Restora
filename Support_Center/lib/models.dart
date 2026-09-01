/// Plain models mapped from the support RPC payloads.
library;

int _int(Object? v) => v is int ? v : int.tryParse('${v ?? ''}') ?? 0;
double _double(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
DateTime? _date(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString());
String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString();
  return s.isEmpty || s == 'null' ? null : s;
}

class SupportAgent {
  const SupportAgent({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.presence,
    required this.maxConcurrentChats,
    required this.isSupervisor,
    required this.isManager,
    this.activeChats = 0,
  });

  factory SupportAgent.fromMap(Map<String, dynamic> m) => SupportAgent(
        id: m['id']?.toString() ?? '',
        name: m['name']?.toString() ?? 'Agent',
        email: m['email']?.toString() ?? '',
        role: m['role']?.toString() ?? 'agent',
        presence: m['presence']?.toString() ?? 'offline',
        maxConcurrentChats: _int(m['max_concurrent_chats']),
        isSupervisor: m['is_supervisor'] == true ||
            const {'supervisor', 'manager', 'admin'}
                .contains(m['role']?.toString()),
        isManager: m['is_manager'] == true ||
            const {'manager', 'admin'}.contains(m['role']?.toString()),
        activeChats: _int(m['active_chats']),
      );

  final String id;
  final String name;
  final String email;
  final String role;
  final String presence;
  final int maxConcurrentChats;
  final bool isSupervisor;
  final bool isManager;
  final int activeChats;

  String get roleLabel => switch (role) {
        'senior_agent' => 'Senior Agent',
        'supervisor' => 'Supervisor',
        'manager' => 'Support Manager',
        'admin' => 'Administrator',
        _ => 'Support Agent',
      };
}

class SupportQueue {
  const SupportQueue({
    required this.id,
    required this.key,
    required this.name,
    required this.waiting,
  });

  factory SupportQueue.fromMap(Map<String, dynamic> m) => SupportQueue(
        id: m['id']?.toString() ?? '',
        key: m['key']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        waiting: _int(m['waiting']),
      );

  final String id;
  final String key;
  final String name;
  final int waiting;
}

class QuickReply {
  const QuickReply({
    required this.title,
    required this.body,
    this.id,
    this.shortcut,
    this.isActive = true,
    this.sortOrder = 0,
  });

  factory QuickReply.fromMap(Map<String, dynamic> m) => QuickReply(
        title: m['title']?.toString() ?? '',
        body: m['body']?.toString() ?? '',
        // The bootstrap payload omits the id; the editor's own query includes
        // it, and only rows that have one can be edited in place.
        id: _str(m['id']),
        shortcut: _str(m['shortcut']),
        isActive: m['is_active'] != false,
        sortOrder: _int(m['sort_order']),
      );

  final String title;
  final String body;
  final String? id;
  final String? shortcut;
  final bool isActive;
  final int sortOrder;
}

class TicketCategory {
  const TicketCategory({
    required this.key,
    required this.name,
    required this.defaultPriority,
  });

  factory TicketCategory.fromMap(Map<String, dynamic> m) => TicketCategory(
        key: m['key']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        defaultPriority: m['default_priority']?.toString() ?? 'medium',
      );

  final String key;
  final String name;
  final String defaultPriority;
}

/// Everything the app chrome needs, fetched once at sign-in.
class SupportBootstrap {
  const SupportBootstrap({
    required this.me,
    required this.queues,
    required this.quickReplies,
    required this.categories,
    required this.agents,
  });

  factory SupportBootstrap.fromMap(Map<String, dynamic> m) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) build) {
      final raw = m[key] as List? ?? const [];
      return raw
          .map((e) => build(Map<String, dynamic>.from(e as Map)))
          .toList();
    }

    return SupportBootstrap(
      me: SupportAgent.fromMap(
        Map<String, dynamic>.from((m['me'] as Map?) ?? const {}),
      ),
      queues: list('queues', SupportQueue.fromMap),
      quickReplies: list('quick_replies', QuickReply.fromMap),
      categories: list('categories', TicketCategory.fromMap),
      agents: list('agents', SupportAgent.fromMap),
    );
  }

  final SupportAgent me;
  final List<SupportQueue> queues;
  final List<QuickReply> quickReplies;
  final List<TicketCategory> categories;
  final List<SupportAgent> agents;
}

class DashboardStats {
  const DashboardStats({
    required this.waiting,
    required this.active,
    required this.pendingTickets,
    required this.resolvedToday,
    required this.avgFirstResponseSeconds,
    required this.avgResolutionSeconds,
    required this.onlineAgents,
    required this.slaBreaches,
    required this.satisfaction,
  });

  factory DashboardStats.fromMap(Map<String, dynamic> m) => DashboardStats(
        waiting: _int(m['waiting']),
        active: _int(m['active']),
        pendingTickets: _int(m['pending_tickets']),
        resolvedToday: _int(m['resolved_today']),
        avgFirstResponseSeconds: _int(m['avg_first_response_seconds']),
        avgResolutionSeconds: _int(m['avg_resolution_seconds']),
        onlineAgents: _int(m['online_agents']),
        slaBreaches: _int(m['sla_breaches']),
        satisfaction: _double(m['satisfaction']),
      );

  final int waiting;
  final int active;
  final int pendingTickets;
  final int resolvedToday;
  final int avgFirstResponseSeconds;
  final int avgResolutionSeconds;
  final int onlineAgents;
  final int slaBreaches;
  final double satisfaction;
}

/// A row in the agent inbox.
class InboxItem {
  const InboxItem({
    required this.id,
    required this.reference,
    required this.requesterType,
    required this.requesterName,
    required this.status,
    required this.priority,
    required this.unread,
    this.requesterPhone,
    this.subject,
    this.lastMessage,
    this.lastMessageAt,
    this.queueName,
    this.agentName,
    this.assignedAgentId,
    this.orderNumber,
    this.orderStatus,
    this.slaDueAt,
    this.slaBreached = false,
    this.firstResponseAt,
  });

  factory InboxItem.fromMap(Map<String, dynamic> m) => InboxItem(
        id: m['id']?.toString() ?? '',
        reference: m['reference']?.toString() ?? '',
        requesterType: m['requester_type']?.toString() ?? 'customer',
        requesterName: m['requester_name']?.toString() ?? 'Unknown',
        status: m['status']?.toString() ?? 'new',
        priority: m['priority']?.toString() ?? 'medium',
        unread: _int(m['unread_for_agent']),
        requesterPhone: _str(m['requester_phone']),
        subject: _str(m['subject']),
        lastMessage: _str(m['last_message']),
        lastMessageAt: _date(m['last_message_at']),
        queueName: _str(m['queue_name']),
        agentName: _str(m['agent_name']),
        assignedAgentId: _str(m['assigned_agent_id']),
        orderNumber: _str(m['order_number']),
        orderStatus: _str(m['order_status']),
        slaDueAt: _date(m['sla_first_response_due_at']),
        slaBreached: m['sla_first_response_breached'] == true,
        firstResponseAt: _date(m['first_response_at']),
      );

  final String id;
  final String reference;
  final String requesterType;
  final String requesterName;
  final String status;
  final String priority;
  final int unread;
  final String? requesterPhone;
  final String? subject;
  final String? lastMessage;
  final DateTime? lastMessageAt;
  final String? queueName;
  final String? agentName;
  final String? assignedAgentId;
  final String? orderNumber;
  final String? orderStatus;
  final DateTime? slaDueAt;
  final bool slaBreached;
  final DateTime? firstResponseAt;

  /// True when the first-response clock has run out and nobody has replied.
  bool get slaAtRisk =>
      firstResponseAt == null &&
      (slaBreached ||
          (slaDueAt != null && DateTime.now().isAfter(slaDueAt!.toLocal())));

  String get requesterLabel => switch (requesterType) {
        'rider' => 'Rider',
        'merchant' => 'Merchant',
        _ => 'Customer',
      };
}

class SupportMessage {
  const SupportMessage({
    required this.id,
    required this.senderKind,
    required this.messageType,
    required this.createdAt,
    this.senderName,
    this.body,
    this.attachmentUrl,
    this.readAt,
  });

  factory SupportMessage.fromMap(Map<String, dynamic> m) => SupportMessage(
        id: m['id']?.toString() ?? '',
        senderKind: m['sender_kind']?.toString() ?? 'requester',
        messageType: m['message_type']?.toString() ?? 'text',
        createdAt: _date(m['created_at']) ?? DateTime.now(),
        senderName: _str(m['sender_name']),
        body: _str(m['body']),
        attachmentUrl: _str(m['attachment_url']),
        readAt: _date(m['read_at']),
      );

  final String id;
  final String senderKind;
  final String messageType;
  final DateTime createdAt;
  final String? senderName;
  final String? body;
  final String? attachmentUrl;
  final DateTime? readAt;

  bool get isAgent => senderKind == 'agent';
  bool get isSystem => senderKind == 'system';
}

class InternalNote {
  const InternalNote({
    required this.id,
    required this.body,
    required this.createdAt,
    this.agentName,
  });

  factory InternalNote.fromMap(Map<String, dynamic> m) => InternalNote(
        id: m['id']?.toString() ?? '',
        body: m['body']?.toString() ?? '',
        createdAt: _date(m['created_at']) ?? DateTime.now(),
        agentName: _str(m['agent_name']),
      );

  final String id;
  final String body;
  final DateTime createdAt;
  final String? agentName;
}

class TicketSummary {
  const TicketSummary({
    required this.id,
    required this.reference,
    required this.subject,
    required this.status,
    required this.priority,
    required this.createdAt,
    this.category,
  });

  factory TicketSummary.fromMap(Map<String, dynamic> m) => TicketSummary(
        id: m['id']?.toString() ?? '',
        reference: m['reference']?.toString() ?? '',
        subject: m['subject']?.toString() ?? '',
        status: m['status']?.toString() ?? 'open',
        priority: m['priority']?.toString() ?? 'medium',
        createdAt: _date(m['created_at']) ?? DateTime.now(),
        category: _str(m['category']),
      );

  final String id;
  final String reference;
  final String subject;
  final String status;
  final String priority;
  final DateTime createdAt;
  final String? category;
}

class OrderItemLine {
  const OrderItemLine({
    required this.name,
    required this.quantity,
    required this.totalPrice,
  });

  factory OrderItemLine.fromMap(Map<String, dynamic> m) => OrderItemLine(
        name: m['name']?.toString() ?? '',
        quantity: _int(m['quantity']),
        totalPrice: _double(m['total_price']),
      );

  final String name;
  final int quantity;
  final double totalPrice;
}

class OrderContext {
  const OrderContext({
    required this.id,
    required this.orderNumber,
    required this.status,
    required this.total,
    required this.subtotal,
    required this.deliveryFee,
    required this.taxAmount,
    required this.discountAmount,
    required this.items,
    required this.timeline,
    this.orderType,
    this.restaurantId,
    this.restaurantName,
    this.restaurantPhone,
    this.customerId,
    this.customerName,
    this.customerPhone,
    this.riderId,
    this.riderName,
    this.riderPhone,
    this.deliveryAddress,
    this.createdAt,
    this.paymentMethod,
    this.paymentStatus,
  });

  factory OrderContext.fromMap(Map<String, dynamic> m) {
    Map<String, dynamic> nested(String key) {
      final v = m[key];
      if (v is Map) return Map<String, dynamic>.from(v);
      return const {};
    }

    final restaurant = nested('restaurant');
    final customer = nested('customer');
    final rider = nested('rider');
    final payments = (m['payment'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return OrderContext(
      id: m['id']?.toString() ?? '',
      orderNumber: m['order_number']?.toString() ?? '',
      status: m['status']?.toString() ?? '',
      total: _double(m['total']),
      subtotal: _double(m['subtotal']),
      deliveryFee: _double(m['delivery_fee']),
      taxAmount: _double(m['tax_amount']),
      discountAmount: _double(m['discount_amount']),
      orderType: _str(m['order_type']),
      restaurantId: _str(restaurant['id']),
      restaurantName: _str(restaurant['name']),
      restaurantPhone: _str(restaurant['phone']),
      customerId: _str(customer['id']),
      customerName: _str(customer['name']),
      customerPhone: _str(customer['phone']),
      riderId: _str(rider['id']),
      riderName: _str(rider['name']),
      riderPhone: _str(rider['phone']),
      deliveryAddress: _str(m['delivery_address']),
      createdAt: _date(m['created_at']),
      paymentMethod: payments.isEmpty ? null : _str(payments.first['method']),
      paymentStatus: payments.isEmpty ? null : _str(payments.first['status']),
      items: (m['items'] as List? ?? const [])
          .map((e) => OrderItemLine.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      timeline: (m['timeline'] as List? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .map((e) => (
                status: e['status']?.toString() ?? '',
                at: _date(e['created_at']),
              ))
          .toList(),
    );
  }

  final String id;
  final String orderNumber;
  final String status;
  final double total;
  final double subtotal;
  final double deliveryFee;
  final double taxAmount;
  final double discountAmount;
  final String? orderType;
  final String? restaurantId;
  final String? restaurantName;
  final String? restaurantPhone;
  final String? customerId;
  final String? customerName;
  final String? customerPhone;
  final String? riderId;
  final String? riderName;
  final String? riderPhone;
  final String? deliveryAddress;
  final DateTime? createdAt;
  final String? paymentMethod;
  final String? paymentStatus;
  final List<OrderItemLine> items;
  final List<({String status, DateTime? at})> timeline;
}

/// The requester profile shown in the right-hand context panel.
class RequesterProfile {
  const RequesterProfile({
    required this.type,
    required this.id,
    required this.name,
    required this.stats,
    this.email,
    this.phone,
    this.status,
    this.avatarUrl,
    this.isOnline,
    this.address,
    this.createdAt,
  });

  factory RequesterProfile.fromMap(Map<String, dynamic> m) => RequesterProfile(
        type: m['type']?.toString() ?? 'customer',
        id: m['id']?.toString() ?? '',
        name: m['name']?.toString() ?? 'Unknown',
        email: _str(m['email']),
        phone: _str(m['phone']),
        status: _str(m['status']),
        avatarUrl: _str(m['avatar_url']),
        isOnline: m['is_online'] == true,
        address: _str(m['address']),
        createdAt: _date(m['created_at']),
        stats: m['stats'] is Map
            ? Map<String, dynamic>.from(m['stats'] as Map)
            : const {},
      );

  final String type;
  final String id;
  final String name;
  final String? email;
  final String? phone;
  final String? status;
  final String? avatarUrl;
  final bool? isOnline;
  final String? address;
  final DateTime? createdAt;
  final Map<String, dynamic> stats;

  num statOf(String key) {
    final v = stats[key];
    return v is num ? v : num.tryParse('${v ?? 0}') ?? 0;
  }
}

class ConversationHeader {
  const ConversationHeader({
    required this.id,
    required this.reference,
    required this.requesterType,
    required this.status,
    required this.priority,
    this.subject,
    this.orderId,
    this.assignedAgentId,
    this.queueId,
    this.createdAt,
    this.firstResponseAt,
    this.slaFirstResponseDueAt,
    this.slaBreached = false,
    this.resolvedAt,
  });

  factory ConversationHeader.fromMap(Map<String, dynamic> m) =>
      ConversationHeader(
        id: m['id']?.toString() ?? '',
        reference: m['reference']?.toString() ?? '',
        requesterType: m['requester_type']?.toString() ?? 'customer',
        status: m['status']?.toString() ?? 'new',
        priority: m['priority']?.toString() ?? 'medium',
        subject: _str(m['subject']),
        orderId: _str(m['order_id']),
        assignedAgentId: _str(m['assigned_agent_id']),
        queueId: _str(m['queue_id']),
        createdAt: _date(m['created_at']),
        firstResponseAt: _date(m['first_response_at']),
        slaFirstResponseDueAt: _date(m['sla_first_response_due_at']),
        slaBreached: m['sla_first_response_breached'] == true,
        resolvedAt: _date(m['resolved_at']),
      );

  final String id;
  final String reference;
  final String requesterType;
  final String status;
  final String priority;
  final String? subject;
  final String? orderId;
  final String? assignedAgentId;
  final String? queueId;
  final DateTime? createdAt;
  final DateTime? firstResponseAt;
  final DateTime? slaFirstResponseDueAt;
  final bool slaBreached;
  final DateTime? resolvedAt;

  bool get isClosed => status == 'closed';
  bool get isResolved => status == 'resolved' || status == 'closed';
}

/// Full payload behind the three-panel workspace.
class Workspace {
  const Workspace({
    required this.conversation,
    required this.requester,
    required this.messages,
    required this.internalNotes,
    required this.supportHistory,
    required this.tickets,
    this.order,
  });

  factory Workspace.fromMap(Map<String, dynamic> m) {
    final orderRaw = m['order'];
    return Workspace(
      conversation: ConversationHeader.fromMap(
        Map<String, dynamic>.from((m['conversation'] as Map?) ?? const {}),
      ),
      requester: RequesterProfile.fromMap(
        Map<String, dynamic>.from((m['requester'] as Map?) ?? const {}),
      ),
      order: orderRaw is Map
          ? OrderContext.fromMap(Map<String, dynamic>.from(orderRaw))
          : null,
      messages: (m['messages'] as List? ?? const [])
          .map((e) => SupportMessage.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      internalNotes: (m['internal_notes'] as List? ?? const [])
          .map((e) => InternalNote.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      supportHistory: (m['support_history'] as List? ?? const [])
          .map((e) => TicketSummary.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      tickets: (m['tickets'] as List? ?? const [])
          .map((e) => TicketSummary.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  final ConversationHeader conversation;
  final RequesterProfile requester;
  final OrderContext? order;
  final List<SupportMessage> messages;
  final List<InternalNote> internalNotes;
  final List<TicketSummary> supportHistory;
  final List<TicketSummary> tickets;
}

// ---------------------------------------------------------------------------
// Global search
// ---------------------------------------------------------------------------

/// One row in the search results, flattened so a single widget can render any
/// entity type. [fields] are label/value pairs the agent can copy.
class SearchHit {
  const SearchHit({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.fields,
    this.badge,
  });

  final String id;

  /// `customer`, `rider`, `merchant`, `order`, `conversation` or `ticket`.
  final String kind;
  final String title;
  final String subtitle;
  final List<(String, String)> fields;
  final String? badge;
}

class GlobalSearchResults {
  const GlobalSearchResults({
    required this.query,
    required this.customers,
    required this.riders,
    required this.merchants,
    required this.orders,
    required this.conversations,
    required this.tickets,
    required this.products,
    required this.vouchers,
    required this.reports,
  });

  factory GlobalSearchResults.fromMap(Map<String, dynamic> m) {
    List<Map<String, dynamic>> rows(String key) =>
        (m[key] as List? ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

    return GlobalSearchResults(
      query: m['query']?.toString() ?? '',
      customers: rows('customers')
          .map(
            (r) => SearchHit(
              id: r['id']?.toString() ?? '',
              kind: 'customer',
              title: _str(r['name']) ?? 'Unnamed customer',
              subtitle: [
                _str(r['phone']),
                _str(r['email']),
              ].whereType<String>().join(' · '),
              badge: '${_int(r['order_count'])} orders',
              fields: [
                ('Customer ID', r['id']?.toString() ?? ''),
                ('Name', _str(r['name']) ?? ''),
                ('Phone', _str(r['phone']) ?? ''),
                ('Email', _str(r['email']) ?? ''),
                ('Status', _str(r['status']) ?? ''),
              ],
            ),
          )
          .toList(),
      riders: rows('riders')
          .map(
            (r) => SearchHit(
              id: r['id']?.toString() ?? '',
              kind: 'rider',
              title: _str(r['name']) ?? 'Unnamed rider',
              subtitle: [
                _str(r['phone']),
                r['is_online'] == true ? 'Online' : 'Offline',
              ].whereType<String>().join(' · '),
              badge: '${_int(r['delivery_count'])} deliveries',
              fields: [
                ('Rider ID', r['id']?.toString() ?? ''),
                ('Name', _str(r['name']) ?? ''),
                ('Phone', _str(r['phone']) ?? ''),
                ('Status', _str(r['status']) ?? ''),
              ],
            ),
          )
          .toList(),
      merchants: rows('restaurants')
          .map(
            (r) => SearchHit(
              id: r['id']?.toString() ?? '',
              kind: 'merchant',
              title: _str(r['name']) ?? 'Unnamed restaurant',
              subtitle: [
                _str(r['phone']),
                _str(r['email']),
              ].whereType<String>().join(' · '),
              badge: '${_int(r['order_count'])} orders',
              fields: [
                ('Restaurant ID', r['id']?.toString() ?? ''),
                ('Name', _str(r['name']) ?? ''),
                ('Phone', _str(r['phone']) ?? ''),
                ('Email', _str(r['email']) ?? ''),
                ('Status', _str(r['status']) ?? ''),
              ],
            ),
          )
          .toList(),
      orders: rows('orders')
          .map(
            (r) => SearchHit(
              id: r['id']?.toString() ?? '',
              kind: 'order',
              title: 'Order #${_int(r['order_number'])}',
              subtitle: [
                _str(r['restaurant_name']),
                _str(r['customer_name']),
              ].whereType<String>().join(' · '),
              badge: _str(r['status']),
              fields: [
                ('Order ID', r['id']?.toString() ?? ''),
                ('Order number', '${_int(r['order_number'])}'),
                ('Status', _str(r['status']) ?? ''),
                ('Total', _double(r['total']).toStringAsFixed(2)),
                ('Customer', _str(r['customer_name']) ?? ''),
                ('Customer ID', r['customer_id']?.toString() ?? ''),
                ('Restaurant', _str(r['restaurant_name']) ?? ''),
                ('Restaurant ID', r['restaurant_id']?.toString() ?? ''),
                ('Rider', _str(r['rider_name']) ?? ''),
                ('Rider ID', r['rider_id']?.toString() ?? ''),
              ],
            ),
          )
          .toList(),
      conversations: rows('conversations')
          .map(
            (r) => SearchHit(
              id: r['id']?.toString() ?? '',
              kind: 'conversation',
              title: _str(r['reference']) ?? 'Conversation',
              subtitle: [
                _str(r['requester_type']),
                _str(r['subject']),
              ].whereType<String>().join(' · '),
              badge: _str(r['status']),
              fields: [
                ('Conversation ID', r['id']?.toString() ?? ''),
                ('Reference', _str(r['reference']) ?? ''),
                ('Status', _str(r['status']) ?? ''),
                ('Priority', _str(r['priority']) ?? ''),
                ('Subject', _str(r['subject']) ?? ''),
              ],
            ),
          )
          .toList(),
      tickets: rows('tickets')
          .map(
            (r) => SearchHit(
              id: r['id']?.toString() ?? '',
              kind: 'ticket',
              title: _str(r['reference']) ?? 'Ticket',
              subtitle: _str(r['subject']) ?? '',
              badge: _str(r['status']),
              fields: [
                ('Ticket ID', r['id']?.toString() ?? ''),
                ('Reference', _str(r['reference']) ?? ''),
                ('Status', _str(r['status']) ?? ''),
                ('Priority', _str(r['priority']) ?? ''),
                ('Conversation ID', r['conversation_id']?.toString() ?? ''),
              ],
            ),
          )
          .toList(),
      products: rows('products')
          .map(
            (r) => SearchHit(
              id: r['id']?.toString() ?? '',
              kind: 'product',
              title: _str(r['name']) ?? 'Item',
              subtitle: _str(r['restaurant_name']) ?? '',
              badge: r['is_available'] == true ? 'available' : 'unavailable',
              fields: [
                ('Product ID', r['id']?.toString() ?? ''),
                ('Name', _str(r['name']) ?? ''),
                ('Price', _double(r['price']).toStringAsFixed(2)),
                ('Restaurant', _str(r['restaurant_name']) ?? ''),
                ('Restaurant ID', r['restaurant_id']?.toString() ?? ''),
              ],
            ),
          )
          .toList(),
      vouchers: rows('vouchers')
          .map(
            (r) => SearchHit(
              id: r['id']?.toString() ?? '',
              kind: 'voucher',
              title: _str(r['code']) ?? 'Voucher',
              subtitle: [
                _str(r['description']),
                _str(r['restaurant_name']) ?? 'All restaurants',
              ].whereType<String>().join(' · '),
              badge: r['is_expired'] == true
                  ? 'expired'
                  : (r['is_active'] == true ? 'active' : 'inactive'),
              fields: [
                ('Voucher ID', r['id']?.toString() ?? ''),
                ('Code', _str(r['code']) ?? ''),
                (
                  'Discount',
                  r['discount_type'] == 'percentage'
                      ? '${_double(r['discount_value']).toStringAsFixed(0)}%'
                      : _double(r['discount_value']).toStringAsFixed(2),
                ),
                (
                  'Min order paid',
                  _double(r['min_order_amount']).toStringAsFixed(2),
                ),
                (
                  'Max discount',
                  r['max_discount_amount'] == null
                      ? 'No cap'
                      : _double(r['max_discount_amount']).toStringAsFixed(2),
                ),
                ('Expires at', _str(r['expires_at']) ?? 'No expiry'),
                (
                  'Used',
                  '${_int(r['usage_count'])}'
                      '${r['usage_limit'] == null ? '' : ' / ${_int(r['usage_limit'])}'}',
                ),
                ('Restaurant', _str(r['restaurant_name']) ?? 'All restaurants'),
              ],
            ),
          )
          .toList(),
      reports: rows('reports')
          .map(
            (r) => SearchHit(
              id: r['id']?.toString() ?? '',
              kind: 'report',
              title: '${_str(r['category']) ?? 'Report'} · '
                  'Order #${_int(r['order_number'])}',
              subtitle: _str(r['description']) ?? '',
              badge: _str(r['status']),
              fields: [
                ('Report ID', r['id']?.toString() ?? ''),
                ('Order ID', r['order_id']?.toString() ?? ''),
                ('Order number', '${_int(r['order_number'])}'),
                ('Category', _str(r['category']) ?? ''),
                ('Severity', _str(r['severity']) ?? ''),
                ('Status', _str(r['status']) ?? ''),
                ('Rider', _str(r['rider_name']) ?? ''),
                ('Rider ID', r['rider_id']?.toString() ?? ''),
              ],
            ),
          )
          .toList(),
    );
  }

  final String query;
  final List<SearchHit> customers;
  final List<SearchHit> riders;
  final List<SearchHit> merchants;
  final List<SearchHit> orders;
  final List<SearchHit> conversations;
  final List<SearchHit> tickets;
  final List<SearchHit> products;
  final List<SearchHit> vouchers;
  final List<SearchHit> reports;

  int get total => allGroups.fold(0, (sum, g) => sum + g.$2.length);

  bool get isEmpty => total == 0;

  /// Every group with its backend type key, in a stable display order.
  List<(String, List<SearchHit>, String)> get allGroups => [
        ('Customers', customers, 'customers'),
        ('Riders', riders, 'riders'),
        ('Merchants', merchants, 'restaurants'),
        ('Orders', orders, 'orders'),
        ('Conversations', conversations, 'conversations'),
        ('Tickets', tickets, 'tickets'),
        ('Menu items', products, 'products'),
        ('Vouchers', vouchers, 'vouchers'),
        ('Rider reports', reports, 'reports'),
      ];

  /// Non-empty groups only, for rendering.
  List<(String, List<SearchHit>)> get groups =>
      allGroups.where((g) => g.$2.isNotEmpty).map((g) => (g.$1, g.$2)).toList();
}

/// Entity types the advanced search can be narrowed to.
const kSearchTypes = <(String, String)>[
  ('customers', 'Customers'),
  ('riders', 'Riders'),
  ('restaurants', 'Merchants'),
  ('orders', 'Orders'),
  ('conversations', 'Conversations'),
  ('tickets', 'Tickets'),
  ('products', 'Menu items'),
  ('vouchers', 'Vouchers'),
  ('reports', 'Rider reports'),
];

/// The record behind a search result, with recent orders and support history.
class EntityProfile {
  const EntityProfile({
    required this.entityType,
    required this.fields,
    required this.title,
    required this.recentOrders,
    required this.supportHistory,
  });

  factory EntityProfile.fromMap(Map<String, dynamic> m) {
    final p = Map<String, dynamic>.from((m['profile'] as Map?) ?? const {});
    final type = m['entity_type']?.toString() ?? 'customer';

    final fields = <(String, String)>[
      ('ID', p['id']?.toString() ?? ''),
      ('Name', _str(p['name']) ?? ''),
      if (p.containsKey('phone')) ('Phone', _str(p['phone']) ?? ''),
      if (p.containsKey('email')) ('Email', _str(p['email']) ?? ''),
      ('Status', _str(p['status']) ?? ''),
    ];

    switch (type) {
      case 'customer':
        fields.addAll([
          ('Total orders', '${_int(p['total_orders'])}'),
          ('Completed', '${_int(p['completed_orders'])}'),
          ('Cancelled', '${_int(p['cancelled_orders'])}'),
          ('Total spend', _double(p['total_spend']).toStringAsFixed(2)),
        ]);
      case 'rider':
        fields.addAll([
          ('Online', p['is_online'] == true ? 'Yes' : 'No'),
          ('Deliveries', '${_int(p['total_deliveries'])}'),
          ('Wallet', _double(p['wallet_balance']).toStringAsFixed(2)),
          ('Open reports', '${_int(p['open_reports'])}'),
          ('Restaurant', _str(p['restaurant_name']) ?? '—'),
        ]);
      case 'merchant':
        fields.addAll([
          ('Total orders', '${_int(p['total_orders'])}'),
          ('Active orders', '${_int(p['active_orders'])}'),
          ('Revenue', _double(p['revenue']).toStringAsFixed(2)),
          ('Wallet', _double(p['wallet_balance']).toStringAsFixed(2)),
        ]);
    }

    return EntityProfile(
      entityType: type,
      title: _str(p['name']) ?? 'Profile',
      fields: fields,
      recentOrders: (m['recent_orders'] as List? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      supportHistory: (m['support_history'] as List? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }

  final String entityType;
  final String title;
  final List<(String, String)> fields;
  final List<Map<String, dynamic>> recentOrders;
  final List<Map<String, dynamic>> supportHistory;
}

// ---------------------------------------------------------------------------
// Rider order reports
// ---------------------------------------------------------------------------
/// A voucher on a customer's account, as the agent needs to see it: expiry,
/// the minimum order value that must be paid, and the discount cap.
class CustomerVoucher {
  const CustomerVoucher({
    required this.id,
    required this.code,
    required this.discountType,
    required this.discountValue,
    required this.minOrderAmount,
    required this.isUsable,
    required this.isExpired,
    required this.isScheduled,
    required this.usedByCustomer,
    this.description,
    this.maxDiscountAmount,
    this.expiresAt,
    this.startsAt,
    this.restaurantId,
    this.restaurantName,
    this.usagePerUser,
    this.usesLeftForCustomer,
  });

  factory CustomerVoucher.fromMap(Map<String, dynamic> m) {
    return CustomerVoucher(
      id: m['id']?.toString() ?? '',
      code: m['code']?.toString() ?? '',
      description: _str(m['description']),
      discountType: m['discount_type']?.toString() ?? 'fixed',
      discountValue: _double(m['discount_value']),
      minOrderAmount: _double(m['min_order_amount']),
      maxDiscountAmount:
          m['max_discount_amount'] == null ? null : _double(m['max_discount_amount']),
      startsAt: _date(m['starts_at']),
      expiresAt: _date(m['expires_at']),
      restaurantId: _str(m['restaurant_id']),
      restaurantName: _str(m['restaurant_name']),
      usagePerUser: m['usage_per_user'] == null ? null : _int(m['usage_per_user']),
      usesLeftForCustomer: m['uses_left_for_customer'] == null
          ? null
          : _int(m['uses_left_for_customer']),
      usedByCustomer: _int(m['used_by_customer']),
      isUsable: m['is_usable'] == true,
      isExpired: m['is_expired'] == true,
      isScheduled: m['is_scheduled'] == true,
    );
  }

  final String id;
  final String code;
  final String? description;
  final String discountType;
  final double discountValue;
  final double minOrderAmount;
  final double? maxDiscountAmount;
  final DateTime? startsAt;
  final DateTime? expiresAt;
  final String? restaurantId;
  final String? restaurantName;
  final int? usagePerUser;
  final int? usesLeftForCustomer;
  final int usedByCustomer;
  final bool isUsable;
  final bool isExpired;
  final bool isScheduled;

  bool get isPercentage => discountType == 'percentage';

  String get discountLabel => isPercentage
      ? '${discountValue.toStringAsFixed(discountValue % 1 == 0 ? 0 : 1)}%'
      : discountValue.toStringAsFixed(2);

  String get stateLabel {
    if (isExpired) return 'expired';
    if (isScheduled) return 'scheduled';
    if (isUsable) return 'usable';
    return 'used up';
  }
}

class OrderReport {
  const OrderReport({
    required this.id,
    required this.orderId,
    required this.category,
    required this.severity,
    required this.description,
    required this.status,
    required this.reporterType,
    this.reporterName,
    this.photoUrl,
    this.latitude,
    this.longitude,
    this.orderStatusAtReport,
    this.resolutionNote,
    this.createdAt,
    this.resolvedAt,
  });

  factory OrderReport.fromMap(Map<String, dynamic> m) {
    return OrderReport(
      id: m['id']?.toString() ?? '',
      orderId: m['order_id']?.toString() ?? '',
      category: m['category']?.toString() ?? 'other',
      severity: m['severity']?.toString() ?? 'normal',
      description: m['description']?.toString() ?? '',
      status: m['status']?.toString() ?? 'open',
      reporterType: m['reporter_type']?.toString() ?? 'rider',
      reporterName: _str(m['reporter_name']),
      photoUrl: _str(m['photo_url']),
      latitude: m['latitude'] == null ? null : _double(m['latitude']),
      longitude: m['longitude'] == null ? null : _double(m['longitude']),
      orderStatusAtReport: _str(m['order_status_at_report']),
      resolutionNote: _str(m['resolution_note']),
      createdAt: _date(m['created_at']),
      resolvedAt: _date(m['resolved_at']),
    );
  }

  final String id;
  final String orderId;
  final String category;
  final String severity;
  final String description;
  final String status;
  final String reporterType;
  final String? reporterName;
  final String? photoUrl;
  final double? latitude;
  final double? longitude;
  final String? orderStatusAtReport;
  final String? resolutionNote;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  bool get isOpen => status == 'open' || status == 'acknowledged';

  String get categoryLabel => switch (category) {
        'customer_unreachable' => 'Customer unreachable',
        'wrong_address' => 'Wrong address',
        'customer_refused' => 'Customer refused',
        'restaurant_delay' => 'Restaurant delay',
        'order_not_ready' => 'Order not ready',
        'missing_item' => 'Missing item',
        'damaged_order' => 'Damaged order',
        'payment_issue' => 'Payment issue',
        'vehicle_problem' => 'Vehicle problem',
        'accident' => 'Accident',
        'traffic_delay' => 'Traffic delay',
        'safety_concern' => 'Safety concern',
        _ => 'Other',
      };

  /// Coordinates as a copyable `lat, lng` pair, when the rider attached them.
  String? get coordinates => latitude == null || longitude == null
      ? null
      : '${latitude!.toStringAsFixed(6)}, ${longitude!.toStringAsFixed(6)}';
}
