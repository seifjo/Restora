import 'dart:async';

import 'package:flutter/material.dart';

import '../case_models.dart';
import '../config.dart';
import '../support_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/filter_bar.dart';

/// Everything the system needs to tell this agent, grouped by channel.
///
/// Reading a message is a side effect of opening it, and the case it refers to
/// is one click away, because a notification with no route to the work it
/// describes is just noise.
class MyMessageScreen extends StatefulWidget {
  const MyMessageScreen({
    required this.onOpenConversation,
    super.key,
    this.onUnreadChanged,
  });

  final void Function(String conversationId, String? caseReference)
      onOpenConversation;

  /// Lets the shell keep the rail badge in step with this screen.
  final ValueChanged<int>? onUnreadChanged;

  @override
  State<MyMessageScreen> createState() => _MyMessageScreenState();
}

class _MyMessageScreenState extends State<MyMessageScreen> {
  final _search = TextEditingController();

  MessageChannel _channel = MessageChannel.callbackAppointment;
  MessageCentre _centre = MessageCentre.empty;
  bool _loading = true;
  String? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(
      const Duration(seconds: 45),
      (_) => _load(silent: true),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final centre = await SupportService.instance.messages(
        channel: _channel,
        caseReference:
            _search.text.trim().isEmpty ? null : _search.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _centre = centre;
        _loading = false;
      });
      widget.onUnreadChanged?.call(centre.unreadTotal);
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  Future<void> _markRead(List<String>? ids) async {
    try {
      await SupportService.instance.markMessagesRead(ids);
      await _load(silent: true);
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _open(AgentMessage message) async {
    if (!message.isRead) await _markRead([message.id]);
    final conversationId = message.conversationId;
    if (conversationId == null) return;
    widget.onOpenConversation(conversationId, message.caseReference);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _header(),
        Expanded(
          child: ColoredBox(
            color: AppTheme.surface,
            child: _body(),
          ),
        ),
      ],
    );
  }

  Widget _header() {
    return Container(
      color: AppTheme.surface,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'My Message',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              SizedBox(
                width: 260,
                height: 30,
                child: TextField(
                  controller: _search,
                  style: const TextStyle(fontSize: 12.5),
                  onSubmitted: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: 'Please enter the Case ID',
                    prefixIcon: const Icon(Icons.search_rounded, size: 15),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            iconSize: 14,
                            onPressed: () {
                              _search.clear();
                              _load();
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => _markRead(null),
                child: const Text('All read'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          CountedTabs(
            selectedIndex: MessageChannel.values.indexOf(_channel),
            onSelect: (i) {
              setState(() => _channel = MessageChannel.values[i]);
              _load();
            },
            tabs: [
              for (final c in MessageChannel.values)
                (c.label, _centre.unreadOf(c), true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_error != null) {
      return StateView(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load your messages',
        message: _error,
        actionLabel: 'Try again',
        onAction: _load,
        isError: true,
      );
    }

    if (_loading && _centre.rows.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.2));
    }

    if (_centre.rows.isEmpty) {
      return const StateView(
        icon: Icons.notifications_none_rounded,
        title: 'No message available',
        message: 'Callbacks, reminders and system notices will appear here.',
      );
    }

    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: _centre.rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final message = _centre.rows[i];
        return _MessageRow(message: message, onTap: () => _open(message));
      },
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({required this.message, required this.onTap});

  final AgentMessage message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        color: message.isRead ? AppTheme.surface : AppTheme.primarySoft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: message.isRead
                      ? AppTheme.border
                      : AppTheme.primary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: message.isRead
                          ? FontWeight.w600
                          : FontWeight.w800,
                    ),
                  ),
                  if (message.body != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      message.body!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  message.createdAt == null
                      ? ''
                      : formatDateTime(message.createdAt!),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textTertiary,
                  ),
                ),
                if (message.caseReference != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    message.caseReference!,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryDim,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
