import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:restora_rider/services/support_service.dart';
import 'package:restora_rider/utils/app_errors.dart';
import 'package:restora_rider/widgets/app_state_view.dart';
import 'package:restora_rider/widgets/live_dot.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// Live chat with a support agent for one rider conversation.
class SupportChatScreen extends StatefulWidget {
  const SupportChatScreen({
    super.key,
    required this.conversationId,
    required this.riderId,
  });

  final String conversationId;
  final String riderId;

  @override
  State<SupportChatScreen> createState() => _SupportChatScreenState();
}

class _SupportChatScreenState extends State<SupportChatScreen> {
  final _support = SupportService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  static const _uuid = Uuid();

  SupportConversation? _conversation;
  List<SupportMessage> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  bool _fetching = false;
  String? _error;
  RealtimeChannel? _channel;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    final channel = _channel;
    if (channel != null) {
      Supabase.instance.client.removeChannel(channel);
    }
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _reload();

    // The rider app runs without a Supabase auth session, so RLS hides
    // support_messages from realtime. Poll to keep the thread live.
    _poll = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _reload(silent: true),
    );

    try {
      _channel = _support.subscribe(
        conversationId: widget.conversationId,
        onChange: () => _reload(silent: true),
      );
    } catch (_) {
      // Realtime is best-effort; the poll above is the real mechanism.
    }
  }

  /// Returns true when the incoming list differs from what is on screen.
  bool _hasChanged(List<SupportMessage> incoming) {
    if (incoming.length != _messages.length) return true;
    if (incoming.isEmpty) return false;
    return incoming.last.id != _messages.last.id;
  }

  Future<void> _reload({bool silent = false}) async {
    if (_fetching) return;
    _fetching = true;
    try {
      final data = await _support.loadThread(
        conversationId: widget.conversationId,
        riderId: widget.riderId,
      );
      if (!mounted) return;

      final changed = _hasChanged(data.messages);
      final wasOpen = _conversation?.isClosed != true;
      setState(() {
        _conversation = data.conversation;
        if (changed) _messages = data.messages;
        _loading = false;
        _error = null;
      });

      // Once support closes the conversation nothing further can arrive, so
      // stop polling and tell the rider the chat has ended.
      if (data.conversation.isClosed) {
        _poll?.cancel();
        _poll = null;
        if (wasOpen && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Support closed this conversation.'),
            ),
          );
        }
      }

      if (changed) _scrollToBottom();
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _loading = false;
        _error = friendlyAppError(e);
      });
    } finally {
      _fetching = false;
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;

    final nonce = _uuid.v4();
    setState(() => _sending = true);
    _input.clear();

    try {
      await _support.sendMessage(
        conversationId: widget.conversationId,
        riderId: widget.riderId,
        body: text,
        clientNonce: nonce,
      );
      await _reload(silent: true);
    } catch (e) {
      if (!mounted) return;
      // Never lose what the rider typed.
      _input.text = text;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyAppError(e))),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _rate() async {
    final rating = await showModalBottomSheet<int>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _RatingSheet(),
    );
    if (rating == null || !mounted) return;

    try {
      await _support.rate(
        conversationId: widget.conversationId,
        riderId: widget.riderId,
        rating: rating,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Thanks for your feedback!')),
      );
      await _reload(silent: true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyAppError(e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final conversation = _conversation;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Support',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  if (conversation != null)
                    Text(
                      conversation.agentName ?? 'Connecting you to an agent…',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.hintColor,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                ],
              ),
            ),
            const LiveDot(),
          ],
        ),
      ),
      body: _loading
          ? const AppStateView.loading()
          : _error != null && _messages.isEmpty
              ? (isOfflineMessage(_error!)
                  ? AppStateView.offline(
                      onReload: () {
                        setState(() {
                          _error = null;
                          _loading = true;
                        });
                        _reload();
                      },
                    )
                  : AppStateView.error(
                      message: _error!,
                      onAction: () {
                        setState(() {
                          _error = null;
                          _loading = true;
                        });
                        _reload();
                      },
                    ))
              : Column(
                  children: [
                    if (conversation != null)
                      _StatusBar(conversation: conversation),
                    Expanded(
                      child: _messages.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(28),
                                child: Text(
                                  'Describe the problem and a support agent '
                                  'will reply shortly.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : ListView.builder(
                              controller: _scroll,
                              padding: const EdgeInsets.all(16),
                              itemCount: _messages.length,
                              itemBuilder: (_, i) =>
                                  _Bubble(message: _messages[i]),
                            ),
                    ),
                    if (conversation != null && conversation.canRate)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: FilledButton.icon(
                          onPressed: _rate,
                          icon: const Icon(Icons.star_rounded, size: 18),
                          label: const Text('Rate this support'),
                        ),
                      ),
                    _composer(conversation),
                  ],
                ),
    );
  }

  Widget _composer(SupportConversation? conversation) {
    if (conversation != null && conversation.isClosed) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 22,
                color: Theme.of(context).hintColor,
              ),
              const SizedBox(height: 8),
              const Text(
                'This conversation has ended',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
              const SizedBox(height: 5),
              Text(
                'Support closed this chat. Start a new request if you still '
                'need help.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: Theme.of(context).hintColor,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                // Back to the support tab, where a new request can be opened.
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: const Text('Start a new request'),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: 'Type a message…',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: _sending ? null : _send,
              icon: _sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.conversation});

  final SupportConversation conversation;

  @override
  Widget build(BuildContext context) {
    final color = switch (conversation.status) {
      'active' || 'resolved' => Colors.green,
      'new' || 'waiting' || 'pending' => Colors.orange,
      _ => Theme.of(context).hintColor,
    };

    return Container(
      width: double.infinity,
      color: color.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Row(
        children: [
          Icon(Icons.support_agent_rounded, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              conversation.statusLabel,
              style: TextStyle(
                color: color,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            conversation.reference,
            style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor),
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
    final theme = Theme.of(context);

    if (message.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Text(
            message.body,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              color: theme.hintColor,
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
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        decoration: BoxDecoration(
          color: mine
              ? theme.colorScheme.primary
              : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (!mine)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  message.senderName ?? 'Support',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            Text(
              message.body,
              style: TextStyle(
                color: mine
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onSurface,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              time,
              style: TextStyle(
                fontSize: 10,
                color: mine
                    ? theme.colorScheme.onPrimary.withValues(alpha: 0.7)
                    : theme.hintColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RatingSheet extends StatefulWidget {
  const _RatingSheet();

  @override
  State<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<_RatingSheet> {
  int _rating = 0;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'How was our support?',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  onPressed: () => setState(() => _rating = i),
                  icon: Icon(
                    i <= _rating
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    size: 34,
                    color: i <= _rating ? Colors.amber : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed:
                _rating == 0 ? null : () => Navigator.pop(context, _rating),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }
}
