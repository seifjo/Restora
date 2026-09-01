import 'package:supabase_flutter/supabase_flutter.dart';

import 'case_models.dart';
import 'config.dart';
import 'models.dart';

/// Every call the Support Center makes against the backend.
///
/// All writes go through SECURITY DEFINER RPCs so conversation counters, SLA
/// timers and the audit log stay consistent — the UI never writes tables
/// directly.
class SupportService {
  SupportService._();
  static final instance = SupportService._();

  SupabaseClient get _client => Supabase.instance.client;

  Session? get session => _client.auth.currentSession;
  bool get isSignedIn => session != null;

  // -------------------------------------------------------------------------
  // Auth
  // -------------------------------------------------------------------------
  Future<void> signIn(String email, String password) async {
    await withTimeout(
      _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      ),
    );
  }

  /// Agents accept their invite by signing up with the invited email; a
  /// database trigger promotes them into support_agents.
  Future<void> signUp(String email, String password) async {
    await withTimeout(
      _client.auth.signUp(email: email.trim(), password: password),
    );
  }

  Future<void> signOut() async {
    try {
      await setPresence('offline');
    } catch (_) {
      // Presence is best-effort; never block sign-out on it.
    }
    await _client.auth.signOut();
  }

  Future<void> sendPasswordReset(String email) async {
    await withTimeout(_client.auth.resetPasswordForEmail(email.trim()));
  }

  // -------------------------------------------------------------------------
  // Bootstrap / dashboard
  // -------------------------------------------------------------------------
  Future<SupportBootstrap> bootstrap() async {
    final res = await withTimeout(_client.rpc('get_support_bootstrap'));
    return SupportBootstrap.fromMap(Map<String, dynamic>.from(res as Map));
  }

  Future<DashboardStats> dashboardStats() async {
    final res = await withTimeout(_client.rpc('get_support_dashboard_stats'));
    return DashboardStats.fromMap(Map<String, dynamic>.from(res as Map));
  }

  Future<void> setPresence(String presence) async {
    await withTimeout(
      _client.rpc('set_support_agent_presence', params: {
        'p_presence': presence,
      }),
    );
  }

  // -------------------------------------------------------------------------
  // Inbox
  // -------------------------------------------------------------------------
  Future<List<InboxItem>> inbox({
    String? status,
    String? queueId,
    String? requesterType,
    String? priority,
    bool assignedToMe = false,
    String? search,
    int limit = 60,
    int offset = 0,
  }) async {
    final res = await withTimeout(
      _client.rpc('list_support_inbox', params: {
        'p_status': status,
        'p_queue_id': queueId,
        'p_requester_type': requesterType,
        'p_priority': priority,
        'p_assigned_to_me': assignedToMe,
        'p_search': search,
        'p_limit': limit,
        'p_offset': offset,
      }),
    );
    final raw = res as List? ?? const [];
    return raw
        .map((e) => InboxItem.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  // -------------------------------------------------------------------------
  // Workspace
  // -------------------------------------------------------------------------
  Future<Workspace> workspace(String conversationId) async {
    final res = await withTimeout(
      _client.rpc('get_support_workspace', params: {
        'p_conversation_id': conversationId,
      }),
    );
    return Workspace.fromMap(Map<String, dynamic>.from(res as Map));
  }

  Future<void> claim(String conversationId) async {
    await withTimeout(
      _client.rpc('claim_support_conversation', params: {
        'p_conversation_id': conversationId,
      }),
    );
  }

  Future<void> assign(String conversationId, String agentId) async {
    await withTimeout(
      _client.rpc('assign_support_conversation', params: {
        'p_conversation_id': conversationId,
        'p_agent_id': agentId,
      }),
    );
  }

  /// [clientNonce] makes a retry after a network failure idempotent.
  Future<void> sendMessage({
    required String conversationId,
    required String body,
    required String clientNonce,
  }) async {
    await withTimeout(
      _client.rpc('agent_send_support_message', params: {
        'p_conversation_id': conversationId,
        'p_body': body,
        'p_client_nonce': clientNonce,
      }),
    );
  }

  Future<void> setStatus(String conversationId, String status) async {
    await withTimeout(
      _client.rpc('set_support_conversation_status', params: {
        'p_conversation_id': conversationId,
        'p_status': status,
      }),
    );
  }

  Future<void> addInternalNote(String conversationId, String body) async {
    await withTimeout(
      _client.rpc('add_support_internal_note', params: {
        'p_conversation_id': conversationId,
        'p_body': body,
      }),
    );
  }

  Future<void> markRead(String conversationId) async {
    await withTimeout(
      _client.rpc('mark_support_conversation_read', params: {
        'p_conversation_id': conversationId,
      }),
    );
  }

  Future<String> createTicket({
    required String conversationId,
    required String categoryKey,
    required String subject,
    String? description,
    String? priority,
  }) async {
    final res = await withTimeout(
      _client.rpc('create_support_ticket', params: {
        'p_conversation_id': conversationId,
        'p_category_key': categoryKey,
        'p_subject': subject,
        'p_description': description,
        'p_priority': priority,
      }),
    );
    final map = Map<String, dynamic>.from(res as Map);
    return map['reference']?.toString() ?? '';
  }

  Future<void> setTicketStatus(
    String ticketId,
    String status, {
    String? resolution,
  }) async {
    await withTimeout(
      _client.rpc('set_support_ticket_status', params: {
        'p_ticket_id': ticketId,
        'p_status': status,
        'p_resolution': resolution,
      }),
    );
  }

  Future<void> transfer({
    required String conversationId,
    String? toAgentId,
    String? toQueueId,
    String? reason,
  }) async {
    await withTimeout(
      _client.rpc('transfer_support_conversation', params: {
        'p_conversation_id': conversationId,
        'p_to_agent_id': toAgentId,
        'p_to_queue_id': toQueueId,
        'p_reason': reason,
      }),
    );
  }

  Future<void> escalate({
    required String conversationId,
    required String reason,
    String priority = 'high',
    String? toAgentId,
  }) async {
    await withTimeout(
      _client.rpc('escalate_support_conversation', params: {
        'p_conversation_id': conversationId,
        'p_reason': reason,
        'p_priority': priority,
        'p_to_agent_id': toAgentId,
      }),
    );
  }

  // -------------------------------------------------------------------------
  // Global search
  // -------------------------------------------------------------------------

  /// One query across customers, riders, merchants, orders, conversations and
  /// tickets so an agent can paste anything they have and find the record.
  /// [types] narrows the search to specific entity groups; the other
  /// parameters filter by status, creation date and restaurant.
  Future<GlobalSearchResults> globalSearch(
    String query, {
    int limit = 10,
    List<String>? types,
    String? status,
    DateTime? from,
    DateTime? to,
    String? restaurantId,
  }) async {
    final res = await withTimeout(
      _client.rpc('support_global_search', params: {
        'p_query': query,
        'p_limit': limit,
        if (types != null && types.isNotEmpty) 'p_types': types,
        if (status != null && status.isNotEmpty) 'p_status': status,
        if (from != null) 'p_from': from.toUtc().toIso8601String(),
        if (to != null) 'p_to': to.toUtc().toIso8601String(),
        if (restaurantId != null && restaurantId.isNotEmpty)
          'p_restaurant_id': restaurantId,
      }),
    );
    return GlobalSearchResults.fromMap(Map<String, dynamic>.from(res as Map));
  }

  /// Vouchers a customer can still redeem, for the context panel.
  Future<List<CustomerVoucher>> customerVouchers(
    String customerId, {
    bool includeExpired = false,
  }) async {
    final res = await withTimeout(
      _client.rpc('get_customer_vouchers', params: {
        'p_customer_id': customerId,
        'p_include_expired': includeExpired,
      }),
    );
    final map = Map<String, dynamic>.from(res as Map);
    return (map['vouchers'] as List? ?? const [])
        .map((r) => CustomerVoucher.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  /// Full support profile behind a search result.
  Future<EntityProfile> entityProfile(String entityType, String entityId) async {
    final res = await withTimeout(
      _client.rpc('get_support_entity_profile', params: {
        'p_entity_type': entityType,
        'p_entity_id': entityId,
      }),
    );
    return EntityProfile.fromMap(Map<String, dynamic>.from(res as Map));
  }

  // -------------------------------------------------------------------------
  // Order reports filed by riders
  // -------------------------------------------------------------------------
  Future<List<OrderReport>> orderReports(String orderId) async {
    final res = await withTimeout(
      _client.rpc('get_order_reports_for_support', params: {
        'p_order_id': orderId,
      }),
    );
    final raw = res as List? ?? const [];
    return raw
        .map((e) => OrderReport.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> resolveOrderReport(
    String reportId,
    String status, {
    String? note,
  }) async {
    await withTimeout(
      _client.rpc('resolve_order_report', params: {
        'p_report_id': reportId,
        'p_status': status,
        'p_note': note,
      }),
    );
  }

  // -------------------------------------------------------------------------
  // Case taxonomy
  // -------------------------------------------------------------------------
  Future<FaqTree> faqTree() async {
    final res = await withTimeout(_client.rpc('get_support_faq_tree'));
    final raw = res as List? ?? const [];
    return FaqTree(
      raw
          .map((e) => FaqNode.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  Future<void> setCaseFaqNode(String conversationId, String faqNodeId) async {
    await withTimeout(
      _client.rpc('set_case_faq_node', params: {
        'p_conversation_id': conversationId,
        'p_faq_node_id': faqNodeId,
      }),
    );
  }

  // -------------------------------------------------------------------------
  // Case search and the agent's own work
  // -------------------------------------------------------------------------
  Future<CasePage> searchCases({
    String? search,
    String? faqNodeId,
    String? status,
    String? requesterType,
    String? ownerAgentId,
    String? queueId,
    String? priority,
    int? tier,
    String? phone,
    String? caseReference,
    String? orderReference,
    DateTime? from,
    DateTime? to,
    String? restaurantId,
    String? assignment,
    String? email,
    String? tag,
    bool breachedOnly = false,
    bool callbackOnly = false,
    bool unreadOnly = false,
    bool unclassifiedOnly = false,
    DateTime? updatedFrom,
    DateTime? updatedTo,
    String sort = 'created_desc',
    int limit = 40,
    int offset = 0,
  }) async {
    final res = await withTimeout(
      _client.rpc('list_support_cases', params: {
        'p_search': search,
        'p_faq_node_id': faqNodeId,
        'p_status': status,
        'p_requester_type': requesterType,
        'p_owner_agent_id': ownerAgentId,
        'p_queue_id': queueId,
        'p_priority': priority,
        'p_tier': tier,
        'p_phone': phone,
        'p_case_reference': caseReference,
        'p_order_reference': orderReference,
        'p_from': from?.toUtc().toIso8601String(),
        'p_to': to?.toUtc().toIso8601String(),
        'p_restaurant_id': restaurantId,
        'p_assignment': assignment,
        'p_email': email,
        'p_tag': tag,
        'p_breached_only': breachedOnly,
        'p_callback_only': callbackOnly,
        'p_unread_only': unreadOnly,
        'p_unclassified_only': unclassifiedOnly,
        'p_updated_from': updatedFrom?.toUtc().toIso8601String(),
        'p_updated_to': updatedTo?.toUtc().toIso8601String(),
        'p_sort': sort,
        'p_limit': limit,
        'p_offset': offset,
      }),
    );
    return CasePage.fromMap(Map<String, dynamic>.from(res as Map));
  }

  /// Merchants that at least one case has been filed against.
  Future<List<(String id, String name)>> caseRestaurants() async {
    final res = await withTimeout(_client.rpc('list_support_case_restaurants'));
    final raw = res as List? ?? const [];
    return raw
        .map(
          (e) => (
            (e as Map)['id'].toString(),
            e['name']?.toString() ?? 'Unnamed',
          ),
        )
        .toList();
  }

  Future<CasePage> myCases({
    required CaseBucket bucket,
    String? status,
    String? tag,
    int limit = 40,
    int offset = 0,
  }) async {
    final res = await withTimeout(
      _client.rpc('list_my_support_cases', params: {
        'p_bucket': bucket.key,
        'p_status': status,
        'p_tag': tag,
        'p_limit': limit,
        'p_offset': offset,
      }),
    );
    return CasePage.fromMap(Map<String, dynamic>.from(res as Map));
  }

  Future<CaseCounts> myCaseCounts() async {
    final res = await withTimeout(_client.rpc('get_my_case_counts'));
    return CaseCounts.fromMap(Map<String, dynamic>.from(res as Map));
  }

  // -------------------------------------------------------------------------
  // Tags and private notes
  // -------------------------------------------------------------------------
  Future<void> addCaseTag(String conversationId, String tag) async {
    await withTimeout(
      _client.rpc('add_case_tag', params: {
        'p_conversation_id': conversationId,
        'p_tag': tag,
      }),
    );
  }

  Future<void> removeCaseTag(String conversationId, String tag) async {
    await withTimeout(
      _client.rpc('remove_case_tag', params: {
        'p_conversation_id': conversationId,
        'p_tag': tag,
      }),
    );
  }

  Future<void> saveCaseNote(String conversationId, String note) async {
    await withTimeout(
      _client.rpc('upsert_case_note', params: {
        'p_conversation_id': conversationId,
        'p_note': note,
      }),
    );
  }

  // -------------------------------------------------------------------------
  // Callbacks and reminders
  // -------------------------------------------------------------------------
  Future<void> scheduleCallback({
    required String conversationId,
    required DateTime scheduledFor,
    String? phone,
  }) async {
    await withTimeout(
      _client.rpc('schedule_support_callback', params: {
        'p_conversation_id': conversationId,
        'p_scheduled_for': scheduledFor.toUtc().toIso8601String(),
        'p_phone': phone,
      }),
    );
  }

  Future<void> completeCallback(
    String callbackId, {
    String status = 'completed',
    String? result,
  }) async {
    await withTimeout(
      _client.rpc('complete_support_callback', params: {
        'p_callback_id': callbackId,
        'p_status': status,
        'p_result': result,
      }),
    );
  }

  Future<void> createReminder({
    required String conversationId,
    required DateTime remindAt,
    required String body,
  }) async {
    await withTimeout(
      _client.rpc('create_support_reminder', params: {
        'p_conversation_id': conversationId,
        'p_remind_at': remindAt.toUtc().toIso8601String(),
        'p_body': body,
      }),
    );
  }

  // -------------------------------------------------------------------------
  // Message centre
  // -------------------------------------------------------------------------
  Future<MessageCentre> messages({
    MessageChannel? channel,
    String? caseReference,
    bool unreadOnly = false,
  }) async {
    final res = await withTimeout(
      _client.rpc('list_agent_messages', params: {
        'p_channel': channel?.key,
        'p_case_reference': caseReference,
        'p_unread_only': unreadOnly,
      }),
    );
    return MessageCentre.fromMap(Map<String, dynamic>.from(res as Map));
  }

  /// Passing null marks everything read, which is what the All read button does.
  Future<void> markMessagesRead(List<String>? ids) async {
    await withTimeout(
      _client.rpc('mark_agent_messages_read', params: {'p_ids': ids}),
    );
  }

  // -------------------------------------------------------------------------
  // Saved searches
  // -------------------------------------------------------------------------
  Future<List<SavedSearch>> savedSearches() async {
    final res = await withTimeout(_client.rpc('list_support_searches'));
    final raw = res as List? ?? const [];
    return raw
        .map((e) => SavedSearch.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> saveSearch(String name, Map<String, dynamic> filters) async {
    await withTimeout(
      _client.rpc('save_support_search', params: {
        'p_name': name,
        'p_filters': filters,
      }),
    );
  }

  Future<void> deleteSearch(String id) async {
    await withTimeout(
      _client.rpc('delete_support_search', params: {'p_id': id}),
    );
  }

  // -------------------------------------------------------------------------
  // Quick replies
  // -------------------------------------------------------------------------
  // Written straight to the table: RLS already restricts writes to supervisors
  // and managers, and there are no counters or timers to keep in step.
  Future<List<QuickReply>> quickReplies() async {
    final res = await withTimeout(
      _client
          .from('support_quick_replies')
          .select('id, title, body, shortcut, is_active, sort_order')
          .order('sort_order'),
    );
    return (res as List)
        .map((e) => QuickReply.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> saveQuickReply({
    String? id,
    required String title,
    required String body,
    String? shortcut,
    bool isActive = true,
    int sortOrder = 0,
  }) async {
    final values = {
      'title': title.trim(),
      'body': body.trim(),
      'shortcut': shortcut?.trim().isEmpty ?? true ? null : shortcut!.trim(),
      'is_active': isActive,
      'sort_order': sortOrder,
    };

    if (id == null) {
      await withTimeout(
        _client.from('support_quick_replies').insert({
          ...values,
          'created_by_agent_id': session?.user.id,
        }),
      );
    } else {
      await withTimeout(
        _client.from('support_quick_replies').update(values).eq('id', id),
      );
    }
  }

  Future<void> deleteQuickReply(String id) async {
    await withTimeout(
      _client.from('support_quick_replies').delete().eq('id', id),
    );
  }

  // -------------------------------------------------------------------------
  // Agent settings
  // -------------------------------------------------------------------------
  Future<void> setMaxConcurrentChats(int value) async {
    final agentId = session?.user.id;
    if (agentId == null) return;
    await withTimeout(
      _client
          .from('support_agents')
          .update({'max_concurrent_chats': value})
          .eq('id', agentId),
    );
  }

  // -------------------------------------------------------------------------
  // Realtime
  // -------------------------------------------------------------------------

  /// Streams inserts on messages for one conversation.
  RealtimeChannel subscribeToConversation({
    required String conversationId,
    required void Function() onChange,
  }) {
    return _client
        .channel('support-conv-$conversationId')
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

  /// Streams any conversation change so the inbox stays live.
  RealtimeChannel subscribeToInbox({required void Function() onChange}) {
    return _client
        .channel('support-inbox')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'support_conversations',
          callback: (_) => onChange(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'support_messages',
          callback: (_) => onChange(),
        )
        .subscribe();
  }

  void removeChannel(RealtimeChannel channel) {
    _client.removeChannel(channel);
  }
}
