import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:restora_rider/config.dart';
import 'package:restora_rider/screens/support_chat_screen.dart';
import 'package:restora_rider/services/support_service.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/utils/app_errors.dart';
import 'package:restora_rider/widgets/app_state_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Rider support hub: start a request or continue an existing conversation.
class SupportTab extends StatefulWidget {
  const SupportTab({super.key});

  @override
  State<SupportTab> createState() => _SupportTabState();
}

class _SupportTabState extends State<SupportTab> {
  final _support = SupportService();

  List<SupportConversation> _conversations = const [];
  List<Map<String, dynamic>> _activeOrders = const [];
  bool _loading = true;
  bool _starting = false;
  String? _error;

  String? get _riderId => RiderSession.instance.riderId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final riderId = _riderId;
    if (riderId == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final conversations = await _support.listConversations(riderId: riderId);

      // Active deliveries only populate the picker, so a failure here must not
      // block the support list.
      var orders = const <Map<String, dynamic>>[];
      try {
        final rows = await withTimeout(
          Supabase.instance.client
              .from('orders')
              .select('id, order_number, status')
              .eq('rider_id', riderId)
              .inFilter('status', [
            'confirmed',
            'preparing',
            'ready',
            'out_for_delivery',
          ]).order('updated_at', ascending: false),
        );
        orders = (rows as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      } catch (_) {
        orders = const [];
      }

      if (!mounted) return;
      setState(() {
        _conversations = conversations;
        _activeOrders = orders;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyAppError(e);
      });
    }
  }

  Future<void> _openConversation(String conversationId) async {
    final riderId = _riderId;
    if (riderId == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SupportChatScreen(
          conversationId: conversationId,
          riderId: riderId,
        ),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _startNewRequest() async {
    final riderId = _riderId;
    if (riderId == null || _starting) return;

    final draft = await showModalBottomSheet<_SupportDraft>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _NewRequestSheet(orders: _activeOrders),
    );
    if (draft == null || !mounted) return;

    setState(() => _starting = true);
    try {
      final conversationId = await _support.openConversation(
        riderId: riderId,
        subject: draft.topic.label,
        orderId: draft.orderId,
        categoryKey: draft.topic.key,
        firstMessage: draft.message,
      );
      if (!mounted) return;
      setState(() => _starting = false);
      if (conversationId.isEmpty) return;
      await _openConversation(conversationId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _starting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyAppError(e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Support')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _starting ? null : _startNewRequest,
        icon: _starting
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.support_agent_rounded),
        label: const Text('New request'),
      ),
      body: _loading
          ? const AppStateView.loading()
          : _error != null
              ? (isOfflineMessage(_error!)
                  ? AppStateView.offline(onReload: _load)
                  : AppStateView.error(message: _error!, onAction: _load))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _conversations.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.all(24),
                          children: [
                            const SizedBox(height: 48),
                            Icon(
                              Icons.support_agent_rounded,
                              size: 56,
                              color: Theme.of(context).hintColor,
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Need a hand?',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Start a request and a support agent will chat '
                              'with you about your delivery.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Theme.of(context).hintColor,
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                          itemCount: _conversations.length,
                          itemBuilder: (_, i) {
                            final c = _conversations[i];
                            return _ConversationTile(
                              conversation: c,
                              onTap: () => _openConversation(c.id),
                            );
                          },
                        ),
                ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({required this.conversation, required this.onTap});

  final SupportConversation conversation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = conversation.isOpen
        ? Colors.green
        : Theme.of(context).hintColor;
    final when = conversation.lastMessageAt ?? conversation.createdAt;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(Icons.support_agent_rounded, color: color, size: 21),
        ),
        title: Text(
          conversation.subject ?? 'Support request',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 3),
            if (conversation.lastMessage != null)
              Text(
                conversation.lastMessage!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5),
              ),
            const SizedBox(height: 5),
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    conversation.statusLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  DateFormat('d MMM, HH:mm').format(when.toLocal()),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Theme.of(context).hintColor,
                  ),
                ),
              ],
            ),
          ],
        ),
        trailing: conversation.unread > 0
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.redAccent,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  '${conversation.unread}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              )
            : const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}

class _SupportDraft {
  const _SupportDraft({
    required this.topic,
    required this.message,
    this.orderId,
  });

  final SupportTopic topic;
  final String message;
  final String? orderId;
}

class _NewRequestSheet extends StatefulWidget {
  const _NewRequestSheet({required this.orders});

  final List<Map<String, dynamic>> orders;

  @override
  State<_NewRequestSheet> createState() => _NewRequestSheetState();
}

class _NewRequestSheetState extends State<_NewRequestSheet> {
  final _message = TextEditingController();
  SupportTopic? _topic;
  String? _orderId;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Riders almost always contact support about the delivery in their hands.
    if (widget.orders.length == 1) {
      _orderId = widget.orders.first['id'] as String?;
    }
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  void _submit() {
    final topic = _topic;
    if (topic == null) {
      setState(() => _error = 'Choose an issue.');
      return;
    }
    final message = _message.text.trim();
    if (message.length < 5) {
      setState(() => _error = 'Describe the problem in a few words.');
      return;
    }
    Navigator.pop(
      context,
      _SupportDraft(topic: topic, message: message, orderId: _orderId),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 22,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'What do you need help with?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final topic in SupportTopic.all)
                  ChoiceChip(
                    label: Text(topic.label),
                    selected: _topic?.key == topic.key,
                    onSelected: (_) => setState(() {
                      _topic = topic;
                      _error = null;
                    }),
                  ),
              ],
            ),
            if (widget.orders.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'Related delivery',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: _orderId,
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('No specific delivery'),
                  ),
                  for (final o in widget.orders)
                    DropdownMenuItem(
                      value: o['id'] as String?,
                      child: Text(
                        '#${o['order_number']} · '
                        '${formatStatus(o['status'] as String? ?? '')}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _orderId = v),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _message,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: 'Tell us what happened…',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              child: const Text('Start chat'),
            ),
          ],
        ),
      ),
    );
  }
}
