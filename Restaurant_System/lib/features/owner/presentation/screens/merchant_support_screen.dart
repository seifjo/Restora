/// Merchant support — chat with the platform Support Center.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/platform/merchant_support_service.dart';
import 'package:isis_market/core/platform/supabase_cloud_helper.dart';
import 'package:uuid/uuid.dart';

final merchantSupportServiceProvider =
    Provider((_) => MerchantSupportService());

class MerchantSupportScreen extends ConsumerStatefulWidget {
  const MerchantSupportScreen({super.key});

  @override
  ConsumerState<MerchantSupportScreen> createState() =>
      _MerchantSupportScreenState();
}

class _MerchantSupportScreenState
    extends ConsumerState<MerchantSupportScreen> {
  static const _uuid = Uuid();
  final _composer = TextEditingController();
  final _scroll = ScrollController();

  List<SupportConversation> _conversations = const [];
  List<Map<String, dynamic>> _recentOrders = const [];
  bool _loadingList = true;
  String? _listError;

  String? _selectedId;
  SupportConversation? _conversation;
  List<SupportMessage> _messages = const [];
  bool _loadingThread = false;
  bool _sending = false;
  bool _starting = false;
  String? _threadError;

  Timer? _poll;

  String get _restaurantId {
    final auth = ref.read(authStateProvider);
    return auth is Authenticated ? auth.restaurantId : '';
  }

  MerchantSupportService get _support =>
      ref.read(merchantSupportServiceProvider);

  @override
  void initState() {
    super.initState();
    _loadList();
    _poll = Timer.periodic(const Duration(seconds: 6), (_) {
      _loadList(silent: true);
      if (_selectedId != null) _loadThread(silent: true);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _composer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadList({bool silent = false}) async {
    final restaurantId = _restaurantId;
    if (restaurantId.isEmpty) {
      setState(() => _loadingList = false);
      return;
    }
    if (!silent) {
      setState(() {
        _loadingList = true;
        _listError = null;
      });
    }
    try {
      final conversations =
          await _support.listConversations(restaurantId: restaurantId);

      // Orders only feed the "related order" picker, so a failure there must
      // not block the support list.
      var orders = const <Map<String, dynamic>>[];
      try {
        orders = await _support.recentOrders(restaurantId: restaurantId);
      } catch (_) {
        orders = const [];
      }

      if (!mounted) return;
      setState(() {
        _conversations = conversations;
        _recentOrders = orders;
        _loadingList = false;
        _listError = null;
      });
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _loadingList = false;
        _listError = e is CloudRequestException
            ? e.message
            : friendlyCloudError(e);
      });
    }
  }

  Future<void> _select(String conversationId) async {
    if (_selectedId == conversationId) return;
    setState(() {
      _selectedId = conversationId;
      _conversation = null;
      _messages = const [];
      _threadError = null;
      _loadingThread = true;
    });
    await _loadThread();
  }

  Future<void> _loadThread({bool silent = false}) async {
    final id = _selectedId;
    final restaurantId = _restaurantId;
    if (id == null || restaurantId.isEmpty) return;
    try {
      final data = await _support.loadThread(
        conversationId: id,
        restaurantId: restaurantId,
      );
      if (!mounted || _selectedId != id) return;

      final changed = _messages.length != data.messages.length ||
          (data.messages.isNotEmpty &&
              _messages.isNotEmpty &&
              data.messages.last.id != _messages.last.id);

      final wasOpen = _conversation?.isClosed != true;

      setState(() {
        _conversation = data.conversation;
        _messages = data.messages;
        _loadingThread = false;
        _threadError = null;
      });

      // Support closing the chat ends it here too, so surface it once rather
      // than letting the merchant discover a dead composer.
      if (data.conversation.isClosed && wasOpen && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Support closed this conversation.')),
        );
      }

      if (changed || !silent) _scrollToBottom();
    } catch (e) {
      if (!mounted || _selectedId != id || silent) return;
      setState(() {
        _loadingThread = false;
        _threadError =
            e is CloudRequestException ? e.message : friendlyCloudError(e);
      });
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send() async {
    final id = _selectedId;
    final restaurantId = _restaurantId;
    final text = _composer.text.trim();
    if (id == null || restaurantId.isEmpty || text.isEmpty || _sending) return;

    final nonce = _uuid.v4();
    setState(() => _sending = true);
    _composer.clear();

    try {
      await _support.sendMessage(
        conversationId: id,
        restaurantId: restaurantId,
        body: text,
        clientNonce: nonce,
      );
      await _loadThread(silent: true);
      await _loadList(silent: true);
    } catch (e) {
      if (!mounted) return;
      // Never lose what the merchant typed.
      _composer.text = text;
      _showError(e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _startNewRequest() async {
    final restaurantId = _restaurantId;
    if (restaurantId.isEmpty || _starting) return;

    final draft = await showDialog<_SupportDraft>(
      context: context,
      builder: (_) => _NewRequestDialog(orders: _recentOrders),
    );
    if (draft == null || !mounted) return;

    setState(() => _starting = true);
    try {
      final conversationId = await _support.openConversation(
        restaurantId: restaurantId,
        subject: draft.topic.label,
        orderId: draft.orderId,
        categoryKey: draft.topic.key,
        firstMessage: draft.message,
      );
      if (!mounted) return;
      setState(() => _starting = false);
      await _loadList(silent: true);
      if (conversationId.isNotEmpty) await _select(conversationId);
    } catch (e) {
      if (!mounted) return;
      setState(() => _starting = false);
      _showError(e);
    }
  }

  Future<void> _rate() async {
    final id = _selectedId;
    final restaurantId = _restaurantId;
    if (id == null || restaurantId.isEmpty) return;

    final rating = await showDialog<int>(
      context: context,
      builder: (_) => const _RatingDialog(),
    );
    if (rating == null || !mounted) return;

    try {
      await _support.rate(
        conversationId: id,
        restaurantId: restaurantId,
        rating: rating,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Thanks for your feedback!')),
      );
      await _loadThread(silent: true);
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  void _showError(Object error) {
    final message =
        error is CloudRequestException ? error.message : friendlyCloudError(error);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppTheme.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Column(
        children: [
          _header(),
          const Divider(height: 1),
          Expanded(
            child: Row(
              children: [
                SizedBox(width: 320, child: _conversationList()),
                const VerticalDivider(width: 1),
                Expanded(child: _threadPane()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      color: AppTheme.surfaceBg,
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
      child: Row(
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Support',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'Chat directly with the platform support team about orders, '
                  'riders, payouts and your restaurant account.',
                  style: TextStyle(fontSize: 12.5, color: AppTheme.textTertiary),
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => _loadList(),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Reload'),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: _starting ? null : _startNewRequest,
            icon: _starting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.support_agent_rounded, size: 18),
            label: const Text('New request'),
          ),
        ],
      ),
    );
  }

  Widget _conversationList() {
    if (_loadingList && _conversations.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }
    if (_listError != null && _conversations.isEmpty) {
      return _Placeholder(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load support',
        message: _listError,
        actionLabel: 'Reload',
        onAction: () => _loadList(),
        isError: true,
      );
    }
    if (_conversations.isEmpty) {
      return const _Placeholder(
        icon: Icons.support_agent_rounded,
        title: 'No support requests yet',
        message: 'Start a request and an agent will reply here.',
      );
    }

    return ColoredBox(
      color: AppTheme.surfaceBg,
      child: ListView.builder(
        itemCount: _conversations.length,
        itemBuilder: (_, i) {
          final c = _conversations[i];
          final selected = c.id == _selectedId;
          final color = c.isOpen ? AppTheme.success : AppTheme.textTertiary;
          final when = c.lastMessageAt ?? c.createdAt;

          return InkWell(
            onTap: () => _select(c.id),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: selected
                    ? AppTheme.primaryColor.withValues(alpha: 0.1)
                    : Colors.transparent,
                border: Border(
                  left: BorderSide(
                    color:
                        selected ? AppTheme.primaryColor : Colors.transparent,
                    width: 2.5,
                  ),
                  bottom: const BorderSide(color: AppTheme.elevatedBg, width: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.subject ?? 'Support request',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      if (c.unread > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.error,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            '${c.unread}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          c.statusLabel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        DateFormat('d MMM, HH:mm').format(when.toLocal()),
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppTheme.textTertiary,
                        ),
                      ),
                    ],
                  ),
                  if (c.lastMessage != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      c.lastMessage!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textTertiary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _threadPane() {
    if (_selectedId == null) {
      return const _Placeholder(
        icon: Icons.forum_outlined,
        title: 'Select a request',
        message: 'Pick a conversation on the left, or start a new request.',
      );
    }
    if (_loadingThread && _conversation == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }
    if (_threadError != null && _conversation == null) {
      return _Placeholder(
        icon: Icons.cloud_off_rounded,
        title: 'Could not open this request',
        message: _threadError,
        actionLabel: 'Reload',
        onAction: () => _loadThread(),
        isError: true,
      );
    }

    final conversation = _conversation!;
    return Column(
      children: [
        Container(
          color: AppTheme.surfaceBg,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      conversation.subject ?? 'Support request',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${conversation.reference} · '
                      '${conversation.agentName ?? conversation.statusLabel}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (conversation.canRate)
                OutlinedButton.icon(
                  onPressed: _rate,
                  icon: const Icon(Icons.star_rounded, size: 16),
                  label: const Text('Rate support'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _messages.isEmpty
              ? const _Placeholder(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'No messages yet',
                  message: 'Send a message to start the conversation.',
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 16,
                  ),
                  itemCount: _messages.length,
                  itemBuilder: (_, i) => _Bubble(message: _messages[i]),
                ),
        ),
        _composerBar(conversation),
      ],
    );
  }

  Widget _composerBar(SupportConversation conversation) {
    if (conversation.isClosed) {
      return Container(
        width: double.infinity,
        color: AppTheme.surfaceBg,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: Column(
          children: [
            const Icon(Icons.lock_outline_rounded,
                size: 20, color: AppTheme.textTertiary),
            const SizedBox(height: 8),
            const Text(
              'This conversation has ended',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
            ),
            const SizedBox(height: 4),
            const Text(
              'Support closed this chat. Start a new request if you still '
              'need help.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppTheme.textTertiary,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _starting ? null : _startNewRequest,
              icon: const Icon(Icons.add_comment_outlined, size: 16),
              label: const Text('Start a new request'),
            ),
          ],
        ),
      );
    }

    return Container(
      color: AppTheme.surfaceBg,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _composer,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              style: const TextStyle(fontSize: 13.5),
              decoration: const InputDecoration(hintText: 'Write a message…'),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            height: 44,
            child: FilledButton(
              onPressed: _sending ? null : _send,
              child: _sending
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final SupportMessage message;

  @override
  Widget build(BuildContext context) {
    if (message.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Text(
            message.body,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppTheme.textTertiary,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      );
    }

    final mine = message.isMine;
    final time = DateFormat('HH:mm').format(message.createdAt.toLocal());

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: mine ? AppTheme.primaryDark : AppTheme.cardBg,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(14),
                  topRight: const Radius.circular(14),
                  bottomLeft: Radius.circular(mine ? 14 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 14),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!mine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        message.senderName ?? 'Support',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.accentColor,
                        ),
                      ),
                    ),
                  Text(
                    message.body,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.42,
                      color: mine
                          ? AppTheme.textOnPrimary
                          : AppTheme.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 3),
            Text(
              time,
              style: const TextStyle(
                fontSize: 10,
                color: AppTheme.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.isError = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final accent = isError ? AppTheme.error : AppTheme.textTertiary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: accent),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppTheme.textSecondary,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textTertiary,
                  height: 1.4,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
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

class _NewRequestDialog extends StatefulWidget {
  const _NewRequestDialog({required this.orders});

  final List<Map<String, dynamic>> orders;

  @override
  State<_NewRequestDialog> createState() => _NewRequestDialogState();
}

class _NewRequestDialogState extends State<_NewRequestDialog> {
  final _message = TextEditingController();
  SupportTopic? _topic = SupportTopic.all.first;
  String? _orderId;
  String? _error;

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
    return AlertDialog(
      backgroundColor: AppTheme.surfaceBg,
      title: const Text('New support request', style: TextStyle(fontSize: 17)),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _topic?.key,
                dropdownColor: AppTheme.elevatedBg,
                decoration: const InputDecoration(labelText: 'Issue'),
                style: const TextStyle(fontSize: 13.5),
                items: [
                  for (final topic in SupportTopic.all)
                    DropdownMenuItem(value: topic.key, child: Text(topic.label)),
                ],
                onChanged: (v) => setState(() {
                  _topic = SupportTopic.all.firstWhere((t) => t.key == v);
                  _error = null;
                }),
              ),
              if (widget.orders.isNotEmpty) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String?>(
                  initialValue: _orderId,
                  isExpanded: true,
                  dropdownColor: AppTheme.elevatedBg,
                  decoration: const InputDecoration(
                    labelText: 'Related order (optional)',
                  ),
                  style: const TextStyle(fontSize: 13.5),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('No specific order'),
                    ),
                    for (final o in widget.orders)
                      DropdownMenuItem(
                        value: o['id']?.toString(),
                        child: Text(
                          '#${o['order_number']} · ${o['status']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _orderId = v),
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _message,
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                style: const TextStyle(fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'What happened?',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: AppTheme.error,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Start chat')),
      ],
    );
  }
}

class _RatingDialog extends StatefulWidget {
  const _RatingDialog();

  @override
  State<_RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<_RatingDialog> {
  int _rating = 0;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surfaceBg,
      title: const Text('How was our support?', style: TextStyle(fontSize: 17)),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            IconButton(
              onPressed: () => setState(() => _rating = i),
              icon: Icon(
                i <= _rating ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 32,
                color: i <= _rating
                    ? AppTheme.primaryColor
                    : AppTheme.textTertiary,
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _rating == 0 ? null : () => Navigator.pop(context, _rating),
          child: const Text('Submit'),
        ),
      ],
    );
  }
}
