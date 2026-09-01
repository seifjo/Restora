import 'dart:async';

import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:intl/intl.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/support_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/widgets/app_state_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// Live chat with a support agent for one conversation.
class SupportChatScreen extends StatefulWidget {
  const SupportChatScreen({
    super.key,
    required this.conversationId,
    required this.customerId,
  });

  final String conversationId;
  final String customerId;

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
    if (!mounted) return;

    try {
      _channel = _support.subscribe(
        conversationId: widget.conversationId,
        onChange: () => _reload(silent: true),
      );
    } catch (_) {
      // Realtime is a bonus; the poll below keeps the thread live regardless.
    }
    _poll = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _reload(silent: true),
    );
  }

  Future<void> _reload({bool silent = false}) async {
    try {
      final data = await _support.loadThread(
        conversationId: widget.conversationId,
        customerId: widget.customerId,
      );
      if (!mounted) return;

      final changed = _hasChanged(data.messages);
      final wasOpen = _conversation?.isClosed != true;
      setState(() {
        _conversation = data.conversation;
        _messages = data.messages;
        _loading = false;
        _error = null;
      });

      // Once support closes the conversation nothing further can arrive, so
      // stop polling and tell the customer the chat has ended.
      if (data.conversation.isClosed) {
        _poll?.cancel();
        _poll = null;
        if (wasOpen && mounted) {
          AppToast.info(
            context,
            AppLocalizations.of(context).t(
              'Support closed this conversation.',
              'قام الدعم بإغلاق هذه المحادثة.',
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
    }
  }

  /// Avoids rebuild flicker when the poll returns an identical thread.
  bool _hasChanged(List<SupportMessage> next) {
    if (next.length != _messages.length) return true;
    for (var i = 0; i < next.length; i++) {
      if (next[i].id != _messages[i].id) return true;
    }
    return false;
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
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
        customerId: widget.customerId,
        body: text,
        clientNonce: nonce,
      );
      await _reload(silent: true);
    } catch (e) {
      if (!mounted) return;
      // Never lose what the customer typed.
      _input.text = text;
      AppToast.error(context, friendlyAppError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _rate() async {
    final l10n = AppLocalizations.of(context);
    final rating = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: kLightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _RatingSheet(l10n: l10n),
    );
    if (rating == null || !mounted) return;

    try {
      await _support.rate(
        conversationId: widget.conversationId,
        customerId: widget.customerId,
        rating: rating,
      );
      if (!mounted) return;
      AppToast.success(
        context,
        l10n.t('Thanks for your feedback!', 'شكرًا لتقييمك!'),
      );
      await _reload(silent: true);
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyAppError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final conversation = _conversation;

    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.t('Support', 'الدعم'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            if (conversation != null)
              Text(
                conversation.agentName ??
                    l10n.t('Connecting you to an agent…', 'جاري توصيلك بموظف…'),
                style: const TextStyle(fontSize: 12, color: kTextSecondary),
              ),
          ],
        ),
      ),
      body: _loading
          ? const AppStateView.loading()
          : _error != null && _messages.isEmpty
              ? AppStateView.error(
                  message: _error!,
                  onAction: () {
                    setState(() {
                      _error = null;
                      _loading = true;
                    });
                    _reload();
                  },
                )
              : Column(
                  children: [
                    if (conversation != null)
                      _StatusBar(conversation: conversation, l10n: l10n),
                    Expanded(
                      child: _messages.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: Text(
                                  l10n.t(
                                    'Tell us what went wrong and an agent will '
                                    'reply shortly.',
                                    'قولنا إيه المشكلة وموظف الدعم هيرد عليك '
                                    'في أقرب وقت.',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: kTextSecondary),
                                ),
                              ),
                            )
                          : ListView.builder(
                              controller: _scroll,
                              padding: const EdgeInsets.all(16),
                              itemCount: _messages.length,
                              itemBuilder: (_, i) => _Bubble(
                                message: _messages[i],
                                l10n: l10n,
                              ),
                            ),
                    ),
                    if (conversation != null && conversation.canRate)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: FilledButton.icon(
                          onPressed: _rate,
                          icon: const Icon(Icons.star_rounded, size: 18),
                          label: Text(
                            l10n.t('Rate this support', 'قيّم خدمة الدعم'),
                          ),
                        ),
                      ),
                    _composer(l10n, conversation),
                  ],
                ),
    );
  }

  Widget _composer(AppLocalizations l10n, SupportConversation? conversation) {
    if (conversation != null && conversation.isClosed) {
      return Container(
        width: double.infinity,
        color: kLightSurface,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const Icon(Icons.lock_outline_rounded,
                  size: 22, color: kTextSecondary),
              const SizedBox(height: 8),
              Text(
                l10n.t(
                  'This conversation has ended',
                  'انتهت هذه المحادثة',
                ),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: kTextPrimary,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                l10n.t(
                  'Support closed this chat. Start a new request if you '
                  'still need help.',
                  'قام الدعم بإغلاق هذه المحادثة. ابدأ طلبًا جديدًا لو لسه '
                  'محتاج مساعدة.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: kTextSecondary,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                // Back to the support hub, where a new request can be opened.
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: Text(
                  l10n.t('Start a new request', 'ابدأ طلبًا جديدًا'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      color: kLightSurface,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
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
                  hintText: l10n.t('Type a message…', 'اكتب رسالة…'),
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
  const _StatusBar({required this.conversation, required this.l10n});

  final SupportConversation conversation;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (conversation.status) {
      'new' => (
          l10n.t('Waiting for an agent', 'في انتظار موظف'),
          kAccentOrange
        ),
      'waiting' => (
          l10n.t(
            'All agents are busy — you are in the queue',
            'كل الموظفين مشغولين — أنت في قائمة الانتظار',
          ),
          kAccentOrange
        ),
      'active' => (l10n.t('Agent is helping you', 'الموظف بيساعدك'), kAccentGreen),
      'pending' => (
          l10n.t('We are working on it', 'بنشتغل على المشكلة'),
          kAccentOrange
        ),
      'resolved' => (l10n.t('Resolved', 'تم الحل'), kAccentGreen),
      _ => (l10n.t('Closed', 'مقفولة'), kTextSecondary),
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
              label,
              style: TextStyle(
                color: color,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            conversation.reference,
            style: const TextStyle(fontSize: 11, color: kTextSecondary),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.l10n});

  final SupportMessage message;
  final AppLocalizations l10n;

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
              color: kTextSecondary,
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
          maxWidth: MediaQuery.sizeOf(context).width * 0.75,
        ),
        decoration: BoxDecoration(
          color: mine ? kPrimaryColor : kLightSurface,
          borderRadius: BorderRadius.circular(14),
          border: mine ? null : Border.all(color: kBorderLight),
        ),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (!mine)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  message.senderName ?? l10n.t('Support', 'الدعم'),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: kPrimaryColor,
                  ),
                ),
              ),
            Text(
              message.body,
              style: TextStyle(
                color: mine ? Colors.white : kTextPrimary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              time,
              style: TextStyle(
                fontSize: 10,
                color: mine ? Colors.white70 : kTextSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RatingSheet extends StatefulWidget {
  const _RatingSheet({required this.l10n});

  final AppLocalizations l10n;

  @override
  State<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<_RatingSheet> {
  int _rating = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.t('How was our support?', 'إيه رأيك في خدمة الدعم؟'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  onPressed: () => setState(() => _rating = i),
                  icon: Icon(
                    i <= _rating ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 34,
                    color: i <= _rating ? kAccentOrange : kTextSecondary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _rating == 0 ? null : () => Navigator.pop(context, _rating),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            child: Text(l10n.t('Submit', 'إرسال')),
          ),
        ],
      ),
    );
  }
}
