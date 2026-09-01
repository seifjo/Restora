import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../config.dart';
import '../models.dart';
import '../support_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'workspace_dialogs.dart';

final _uuid = const Uuid();
final _time = DateFormat('HH:mm');
final _dayTime = DateFormat('d MMM, HH:mm');

/// Middle column: header, message timeline, internal notes and the composer.
class ChatPanel extends StatefulWidget {
  const ChatPanel({
    super.key,
    required this.workspace,
    required this.boot,
    required this.onRunAction,
    required this.onRefresh,
  });

  final Workspace workspace;
  final SupportBootstrap boot;
  final Future<void> Function(
    Future<void> Function() action, {
    String? successMessage,
  }) onRunAction;
  final VoidCallback onRefresh;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _composer = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  bool _showNotes = true;
  int _lastMessageCount = 0;

  @override
  void dispose() {
    _composer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ChatPanel old) {
    super.didUpdateWidget(old);
    final count = widget.workspace.messages.length;
    if (count != _lastMessageCount) {
      _lastMessageCount = count;
      _scrollToBottom();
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

  ConversationHeader get _conv => widget.workspace.conversation;

  bool get _isMine =>
      _conv.assignedAgentId != null &&
      _conv.assignedAgentId == widget.boot.me.id;

  Future<void> _send() async {
    final text = _composer.text.trim();
    if (text.isEmpty || _sending) return;

    // One nonce per attempt, so a retry after failure cannot double-post.
    final nonce = _uuid.v4();
    setState(() => _sending = true);
    _composer.clear();

    try {
      await SupportService.instance.sendMessage(
        conversationId: _conv.id,
        body: text,
        clientNonce: nonce,
      );
      widget.onRefresh();
    } catch (e) {
      if (!mounted) return;
      // Never lose what the agent typed.
      _composer.text = text;
      showToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _claim() => widget.onRunAction(
        () => SupportService.instance.claim(_conv.id),
        successMessage: 'Conversation claimed. It is yours now.',
      );

  Future<void> _setStatus(String status) => widget.onRunAction(
        () => SupportService.instance.setStatus(_conv.id, status),
        successMessage: 'Status changed to $status.',
      );

  Future<void> _addNote() async {
    final body = await promptForText(
      context,
      title: 'Add internal note',
      hint: 'Only support staff can ever see this.',
      confirmLabel: 'Save note',
      multiline: true,
    );
    if (body == null || body.trim().isEmpty) return;
    await widget.onRunAction(
      () => SupportService.instance.addInternalNote(_conv.id, body.trim()),
      successMessage: 'Internal note added.',
    );
  }

  Future<void> _createTicket() async {
    final result = await showTicketDialog(
      context,
      categories: widget.boot.categories,
      defaultSubject: _conv.subject ?? '',
    );
    if (result == null) return;
    await widget.onRunAction(
      () async {
        final ref = await SupportService.instance.createTicket(
          conversationId: _conv.id,
          categoryKey: result.categoryKey,
          subject: result.subject,
          description: result.description,
          priority: result.priority,
        );
        if (mounted) showToast(context, 'Ticket $ref created.');
      },
    );
  }

  Future<void> _transfer() async {
    final result = await showTransferDialog(
      context,
      agents: widget.boot.agents.where((a) => a.id != widget.boot.me.id).toList(),
      queues: widget.boot.queues,
    );
    if (result == null) return;
    await widget.onRunAction(
      () => SupportService.instance.transfer(
        conversationId: _conv.id,
        toAgentId: result.agentId,
        toQueueId: result.queueId,
        reason: result.reason,
      ),
      successMessage: 'Conversation transferred.',
    );
  }

  Future<void> _escalate() async {
    final result = await showEscalateDialog(context);
    if (result == null) return;
    await widget.onRunAction(
      () => SupportService.instance.escalate(
        conversationId: _conv.id,
        reason: result.reason,
        priority: result.priority,
      ),
      successMessage: 'Escalated to supervisors.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final ws = widget.workspace;
    // Merge the public timeline with internal notes so the agent reads one
    // chronological story rather than two disconnected lists.
    final entries = <_Entry>[
      ...ws.messages.map(_Entry.message),
      if (_showNotes) ...ws.internalNotes.map(_Entry.note),
    ]..sort((a, b) => a.at.compareTo(b.at));

    return Column(
      children: [
        _ChatHeader(
          workspace: ws,
          isMine: _isMine,
          onClaim: _claim,
          onSetStatus: _setStatus,
          onAddNote: _addNote,
          onCreateTicket: _createTicket,
          onTransfer: _transfer,
          onEscalate: _escalate,
          showNotes: _showNotes,
          onToggleNotes: () => setState(() => _showNotes = !_showNotes),
        ),
        const Divider(height: 1),
        Expanded(
          child: entries.isEmpty
              ? const StateView(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'No messages yet',
                  message: 'Send the first reply to start helping.',
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 16,
                  ),
                  itemCount: entries.length,
                  itemBuilder: (_, i) {
                    final entry = entries[i];
                    return entry.note != null
                        ? _InternalNoteBubble(note: entry.note!)
                        : _MessageBubble(message: entry.message!);
                  },
                ),
        ),
        _Composer(
          controller: _composer,
          sending: _sending,
          enabled: !_conv.isClosed,
          quickReplies: widget.boot.quickReplies,
          disabledHint: _conv.isClosed
              ? 'This conversation is closed. Reopen it to reply.'
              : null,
          onSend: _send,
          onInsertQuickReply: (body) {
            final existing = _composer.text.trim();
            _composer.text = existing.isEmpty ? body : '$existing\n$body';
            _composer.selection = TextSelection.collapsed(
              offset: _composer.text.length,
            );
          },
        ),
      ],
    );
  }
}

/// A merged timeline row — either a public message or an internal note.
class _Entry {
  _Entry.message(SupportMessage m)
      : message = m,
        note = null,
        at = m.createdAt;
  _Entry.note(InternalNote n)
      : message = null,
        note = n,
        at = n.createdAt;

  final SupportMessage? message;
  final InternalNote? note;
  final DateTime at;
}

class _ChatHeader extends StatelessWidget {
  const _ChatHeader({
    required this.workspace,
    required this.isMine,
    required this.onClaim,
    required this.onSetStatus,
    required this.onAddNote,
    required this.onCreateTicket,
    required this.onTransfer,
    required this.onEscalate,
    required this.showNotes,
    required this.onToggleNotes,
  });

  final Workspace workspace;
  final bool isMine;
  final VoidCallback onClaim;
  final ValueChanged<String> onSetStatus;
  final VoidCallback onAddNote;
  final VoidCallback onCreateTicket;
  final VoidCallback onTransfer;
  final VoidCallback onEscalate;
  final bool showNotes;
  final VoidCallback onToggleNotes;

  @override
  Widget build(BuildContext context) {
    final conv = workspace.conversation;
    final unclaimed = conv.assignedAgentId == null;

    return Container(
      color: AppTheme.surface,
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          workspace.requester.name,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 9),
                        StatusChip(
                          label: conv.status,
                          color: AppTheme.status(conv.status),
                          dense: true,
                        ),
                        const SizedBox(width: 5),
                        StatusChip(
                          label: conv.priority,
                          color: AppTheme.priority(conv.priority),
                          dense: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        CopyChip(value: conv.reference, label: 'Reference'),
                        if (conv.subject != null) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              conv.subject!,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.textTertiary,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (unclaimed)
                FilledButton.icon(
                  onPressed: onClaim,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  icon: const Icon(Icons.pan_tool_alt_outlined, size: 16),
                  label: const Text('Claim'),
                )
              else if (!conv.isResolved)
                FilledButton.icon(
                  onPressed: () => onSetStatus('resolved'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Resolve'),
                )
              else
                OutlinedButton.icon(
                  onPressed: () => onSetStatus('active'),
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('Reopen'),
                ),
              const SizedBox(width: 6),
              PopupMenuButton<String>(
                tooltip: 'More actions',
                color: AppTheme.surfaceAlt,
                icon: const Icon(Icons.more_horiz_rounded, size: 20),
                onSelected: (value) => switch (value) {
                  'note' => onAddNote(),
                  'ticket' => onCreateTicket(),
                  'transfer' => onTransfer(),
                  'escalate' => onEscalate(),
                  'pending' => onSetStatus('pending'),
                  'close' => onSetStatus('closed'),
                  'notes_toggle' => onToggleNotes(),
                  _ => null,
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'note',
                    child: _MenuRow(
                      icon: Icons.sticky_note_2_outlined,
                      label: 'Add internal note',
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'ticket',
                    child: _MenuRow(
                      icon: Icons.confirmation_number_outlined,
                      label: 'Create ticket',
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'transfer',
                    child: _MenuRow(
                      icon: Icons.swap_horiz_rounded,
                      label: 'Transfer',
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'escalate',
                    child: _MenuRow(
                      icon: Icons.trending_up_rounded,
                      label: 'Escalate',
                    ),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: 'pending',
                    child: _MenuRow(
                      icon: Icons.pause_circle_outline_rounded,
                      label: 'Mark pending',
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'close',
                    child: _MenuRow(
                      icon: Icons.lock_outline_rounded,
                      label: 'Close conversation',
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'notes_toggle',
                    child: _MenuRow(
                      icon: showNotes
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      label: showNotes ? 'Hide internal notes' : 'Show internal notes',
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (conv.firstResponseAt == null && !conv.isResolved)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _SlaBanner(conv: conv),
            ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppTheme.textSecondary),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(fontSize: 13)),
      ],
    );
  }
}

class _SlaBanner extends StatelessWidget {
  const _SlaBanner({required this.conv});

  final ConversationHeader conv;

  @override
  Widget build(BuildContext context) {
    final due = conv.slaFirstResponseDueAt?.toLocal();
    if (due == null) return const SizedBox.shrink();

    final remaining = due.difference(DateTime.now());
    final breached = conv.slaBreached || remaining.isNegative;
    final color = breached ? AppTheme.danger : AppTheme.warning;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        children: [
          Icon(
            breached ? Icons.warning_amber_rounded : Icons.timer_outlined,
            size: 15,
            color: color,
          ),
          const SizedBox(width: 8),
          Text(
            breached
                ? 'First response SLA breached — reply as soon as possible.'
                : 'First response due in '
                    '${formatDurationSeconds(remaining.inSeconds)}.',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final SupportMessage message;

  @override
  Widget build(BuildContext context) {
    if (message.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Text(
            message.body ?? '',
            style: const TextStyle(
              color: AppTheme.textTertiary,
              fontSize: 11.5,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      );
    }

    final mine = message.isAgent;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (mine && message.senderName != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 3, right: 4),
                child: Text(
                  message.senderName!,
                  style: const TextStyle(
                    color: AppTheme.textTertiary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: mine ? AppTheme.primaryDim : AppTheme.surfaceAlt,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(14),
                  topRight: const Radius.circular(14),
                  bottomLeft: Radius.circular(mine ? 14 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 14),
                ),
                border: Border.all(
                  color: mine ? AppTheme.primary.withValues(alpha: 0.4)
                      : AppTheme.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message.attachmentUrl != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          message.attachmentUrl!,
                          height: 170,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Row(
                            children: [
                              const Icon(Icons.attach_file_rounded, size: 14),
                              const SizedBox(width: 6),
                              Text(
                                'Attachment',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (message.body != null)
                    Text(
                      message.body!,
                      style: const TextStyle(fontSize: 13.5, height: 1.42),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 3),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _time.format(message.createdAt.toLocal()),
                  style: const TextStyle(
                    color: AppTheme.textTertiary,
                    fontSize: 10,
                  ),
                ),
                if (mine) ...[
                  const SizedBox(width: 4),
                  Icon(
                    message.readAt != null
                        ? Icons.done_all_rounded
                        : Icons.done_rounded,
                    size: 12,
                    color: message.readAt != null
                        ? AppTheme.primary
                        : AppTheme.textTertiary,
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

class _InternalNoteBubble extends StatelessWidget {
  const _InternalNoteBubble({required this.note});

  final InternalNote note;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.lock_outline_rounded,
                size: 12,
                color: AppTheme.warning,
              ),
              const SizedBox(width: 6),
              const Text(
                'INTERNAL NOTE — never shown to the customer',
                style: TextStyle(
                  color: AppTheme.warning,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
              const Spacer(),
              Text(
                _dayTime.format(note.createdAt.toLocal()),
                style: const TextStyle(
                  color: AppTheme.textTertiary,
                  fontSize: 10,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            note.body,
            style: const TextStyle(fontSize: 13, height: 1.42),
          ),
          if (note.agentName != null) ...[
            const SizedBox(height: 5),
            Text(
              '— ${note.agentName}',
              style: const TextStyle(
                color: AppTheme.textTertiary,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.enabled,
    required this.quickReplies,
    required this.onSend,
    required this.onInsertQuickReply,
    this.disabledHint,
  });

  final TextEditingController controller;
  final bool sending;
  final bool enabled;
  final List<QuickReply> quickReplies;
  final VoidCallback onSend;
  final ValueChanged<String> onInsertQuickReply;
  final String? disabledHint;

  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      return Container(
        width: double.infinity,
        color: AppTheme.surface,
        padding: const EdgeInsets.all(18),
        child: Text(
          disabledHint ?? 'Replying is disabled.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppTheme.textTertiary,
            fontSize: 12.5,
          ),
        ),
      );
    }

    return Container(
      color: AppTheme.surface,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      child: Column(
        children: [
          Row(
            children: [
              PopupMenuButton<String>(
                tooltip: 'Insert quick reply',
                color: AppTheme.surfaceAlt,
                onSelected: onInsertQuickReply,
                itemBuilder: (_) => [
                  for (final r in quickReplies)
                    PopupMenuItem(
                      value: r.body,
                      child: SizedBox(
                        width: 320,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  r.title,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (r.shortcut != null) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    r.shortcut!,
                                    style: const TextStyle(
                                      color: AppTheme.textTertiary,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              r.body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.textTertiary,
                                fontSize: 11,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                child: Container(
                  height: 40,
                  width: 40,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceAlt,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: const Icon(Icons.bolt_rounded,
                      size: 18, color: AppTheme.warning),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => sending ? null : onSend(),
                  style: const TextStyle(fontSize: 13.5),
                  decoration: const InputDecoration(
                    hintText: 'Write a reply…',
                  ),
                ),
              ),
              const SizedBox(width: 9),
              SizedBox(
                height: 40,
                child: FilledButton(
                  onPressed: sending ? null : onSend,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(52, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  child: sending
                      ? const SizedBox(
                          height: 17,
                          width: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded, size: 17),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// RIGHT PANEL — requester, order, delivery and history context
// ---------------------------------------------------------------------------
class ContextPanel extends StatelessWidget {
  const ContextPanel({super.key, required this.workspace});

  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final r = workspace.requester;
    final order = workspace.order;

    return ColoredBox(
      color: AppTheme.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
        children: [
          _RequesterHeader(requester: r),
          const SizedBox(height: 20),
          PanelSection(
            title: '${_typeLabel(r.type)} details',
            children: [
              // Shown short to keep the panel readable, but copies in full so
              // the agent can paste it straight into search.
              InfoRow(
                label: '${_typeLabel(r.type)} ID',
                value: _shortId(r.id),
                copyText: r.id,
              ),
              if (r.phone != null) InfoRow(label: 'Phone', value: r.phone!),
              if (r.email != null) InfoRow(label: 'Email', value: r.email!),
              if (r.address != null)
                InfoRow(label: 'Address', value: r.address!),
              if (r.status != null)
                InfoRow(
                  label: 'Account',
                  value: r.status!,
                  valueColor: r.status == 'active'
                      ? AppTheme.success
                      : AppTheme.warning,
                ),
              if (r.createdAt != null)
                InfoRow(
                  label: 'Since',
                  value: DateFormat('d MMM yyyy').format(r.createdAt!.toLocal()),
                ),
            ],
          ),
          PanelSection(
            title: 'Statistics',
            children: [for (final row in _statRows(r)) row],
          ),
          // Vouchers explain most "my discount did not work" contacts, so keep
          // them one glance away while the agent is on the conversation.
          if (r.type == 'customer') CustomerVouchersSection(customerId: r.id),
          if (order != null) ...[
            PanelSection(
              title: 'Order #${order.orderNumber}',
              trailing: StatusChip(
                label: order.status,
                color: AppTheme.info,
                dense: true,
              ),
              children: [
                InfoRow(
                  label: 'Order ID',
                  value: _shortId(order.id),
                  copyText: order.id,
                ),
                if (order.restaurantName != null)
                  InfoRow(label: 'Restaurant', value: order.restaurantName!),
                if (order.restaurantId != null)
                  InfoRow(
                    label: 'Restaurant ID',
                    value: _shortId(order.restaurantId!),
                    copyText: order.restaurantId,
                  ),
                if (order.customerName != null)
                  InfoRow(label: 'Customer', value: order.customerName!),
                if (order.customerId != null)
                  InfoRow(
                    label: 'Customer ID',
                    value: _shortId(order.customerId!),
                    copyText: order.customerId,
                  ),
                InfoRow(
                  label: 'Rider',
                  value: order.riderName ?? 'Not assigned',
                  valueColor: order.riderName == null
                      ? AppTheme.textTertiary
                      : null,
                ),
                if (order.riderId != null)
                  InfoRow(
                    label: 'Rider ID',
                    value: _shortId(order.riderId!),
                    copyText: order.riderId,
                  ),
                if (order.riderPhone != null)
                  InfoRow(label: 'Rider phone', value: order.riderPhone!),
                if (order.deliveryAddress != null)
                  InfoRow(label: 'Deliver to', value: order.deliveryAddress!),
                if (order.createdAt != null)
                  InfoRow(
                    label: 'Placed',
                    value: _dayTime.format(order.createdAt!.toLocal()),
                  ),
                if (order.paymentMethod != null)
                  InfoRow(
                    label: 'Payment',
                    value:
                        '${order.paymentMethod}'
                        '${order.paymentStatus == null ? '' : ' · ${order.paymentStatus}'}',
                  ),
              ],
            ),
            PanelSection(
              title: 'Items',
              children: [
                for (final item in order.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Text(
                          '${item.quantity}×',
                          style: const TextStyle(
                            color: AppTheme.textTertiary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.name,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        Text(
                          item.totalPrice.toStringAsFixed(2),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 18),
                InfoRow(
                  label: 'Subtotal',
                  value: order.subtotal.toStringAsFixed(2),
                ),
                if (order.discountAmount > 0)
                  InfoRow(
                    label: 'Discount',
                    value: '-${order.discountAmount.toStringAsFixed(2)}',
                  ),
                if (order.deliveryFee > 0)
                  InfoRow(
                    label: 'Delivery',
                    value: order.deliveryFee.toStringAsFixed(2),
                  ),
                if (order.taxAmount > 0)
                  InfoRow(
                    label: 'Tax',
                    value: order.taxAmount.toStringAsFixed(2),
                  ),
                InfoRow(
                  label: 'Total',
                  value: order.total.toStringAsFixed(2),
                  emphasize: true,
                ),
              ],
            ),
            if (order.timeline.isNotEmpty)
              PanelSection(
                title: 'Order timeline',
                children: [
                  for (final step in order.timeline)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: AppTheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              step.status,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          Text(
                            step.at == null
                                ? ''
                                : _dayTime.format(step.at!.toLocal()),
                            style: const TextStyle(
                              color: AppTheme.textTertiary,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            OrderReportsSection(orderId: order.id),
          ],
          if (workspace.tickets.isNotEmpty)
            PanelSection(
              title: 'Tickets on this conversation',
              children: [
                for (final t in workspace.tickets) _TicketRow(ticket: t),
              ],
            ),
          PanelSection(
            title: 'Support history',
            children: [
              if (workspace.supportHistory.isEmpty)
                const Text(
                  'No previous support tickets.',
                  style: TextStyle(
                    color: AppTheme.textTertiary,
                    fontSize: 12,
                  ),
                )
              else
                for (final t in workspace.supportHistory)
                  _TicketRow(ticket: t),
            ],
          ),
        ],
      ),
    );
  }

  static String _typeLabel(String type) => switch (type) {
        'rider' => 'Rider',
        'merchant' => 'Merchant',
        _ => 'Customer',
      };

  static String _shortId(String id) =>
      id.length <= 8 ? id : '${id.substring(0, 8)}…';

  static List<Widget> _statRows(RequesterProfile r) {
    return switch (r.type) {
      'rider' => [
          InfoRow(
            label: 'Completed',
            value: '${r.statOf('completed_deliveries')}',
          ),
          InfoRow(
            label: 'Cancelled',
            value: '${r.statOf('cancelled_deliveries')}',
          ),
          InfoRow(
            label: 'Wallet',
            value: r.statOf('wallet_balance').toStringAsFixed(2),
          ),
          InfoRow(
            label: 'Online',
            value: r.isOnline == true ? 'Yes' : 'No',
            valueColor:
                r.isOnline == true ? AppTheme.success : AppTheme.textTertiary,
          ),
        ],
      'merchant' => [
          InfoRow(label: 'Total orders', value: '${r.statOf('total_orders')}'),
          InfoRow(label: 'Active now', value: '${r.statOf('active_orders')}'),
          InfoRow(
            label: 'Revenue',
            value: r.statOf('revenue').toStringAsFixed(2),
          ),
        ],
      _ => [
          InfoRow(label: 'Total orders', value: '${r.statOf('total_orders')}'),
          InfoRow(
            label: 'Completed',
            value: '${r.statOf('completed_orders')}',
          ),
          InfoRow(
            label: 'Cancelled',
            value: '${r.statOf('cancelled_orders')}',
          ),
          InfoRow(
            label: 'Lifetime spend',
            value: r.statOf('total_spent').toStringAsFixed(2),
          ),
        ],
    };
  }
}

class _RequesterHeader extends StatelessWidget {
  const _RequesterHeader({required this.requester});

  final RequesterProfile requester;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: AppTheme.primary.withValues(alpha: 0.14),
            shape: BoxShape.circle,
            border: Border.all(color: AppTheme.primary.withValues(alpha: 0.3)),
          ),
          alignment: Alignment.center,
          child: Text(
            requester.name.isEmpty ? '?' : requester.name[0].toUpperCase(),
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppTheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                requester.name,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              StatusChip(
                label: ContextPanel._typeLabel(requester.type),
                color: AppTheme.info,
                dense: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TicketRow extends StatelessWidget {
  const _TicketRow({required this.ticket});

  final TicketSummary ticket;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                ticket.reference,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primary,
                ),
              ),
              const Spacer(),
              StatusChip(
                label: ticket.status,
                color: AppTheme.status(ticket.status),
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            ticket.subject,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, height: 1.35),
          ),
          const SizedBox(height: 4),
          Text(
            '${ticket.category ?? 'Uncategorised'} · '
            '${DateFormat('d MMM').format(ticket.createdAt.toLocal())}',
            style: const TextStyle(
              color: AppTheme.textTertiary,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reports the rider filed against this order.
///
/// These arrive without a conversation, so surfacing them next to the order
/// is often the first time an agent learns what actually went wrong.
/// Vouchers on the requester's account, with the limits that decide whether
/// each one applies: expiry, minimum order value paid, and the discount cap.
class CustomerVouchersSection extends StatefulWidget {
  const CustomerVouchersSection({super.key, required this.customerId});

  final String customerId;

  @override
  State<CustomerVouchersSection> createState() =>
      _CustomerVouchersSectionState();
}

class _CustomerVouchersSectionState extends State<CustomerVouchersSection> {
  List<CustomerVoucher> _vouchers = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CustomerVouchersSection old) {
    super.didUpdateWidget(old);
    if (old.customerId != widget.customerId) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Expired ones are included: agents need to explain why a code failed.
      final vouchers = await SupportService.instance.customerVouchers(
        widget.customerId,
        includeExpired: true,
      );
      if (!mounted) return;
      setState(() {
        _vouchers = vouchers;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const PanelSection(
        title: 'Vouchers',
        children: [
          Text(
            'Loading vouchers…',
            style: TextStyle(color: AppTheme.textTertiary, fontSize: 12),
          ),
        ],
      );
    }

    if (_error != null) {
      return PanelSection(
        title: 'Vouchers',
        trailing: IconButton(
          tooltip: 'Retry',
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded, size: 14),
          visualDensity: VisualDensity.compact,
          color: AppTheme.textTertiary,
        ),
        children: [
          Text(
            _error!,
            style: const TextStyle(color: AppTheme.danger, fontSize: 12),
          ),
        ],
      );
    }

    if (_vouchers.isEmpty) {
      return const PanelSection(
        title: 'Vouchers',
        children: [
          Text(
            'No vouchers on this account.',
            style: TextStyle(color: AppTheme.textTertiary, fontSize: 12),
          ),
        ],
      );
    }

    final usable = _vouchers.where((v) => v.isUsable).length;

    return PanelSection(
      title: 'Vouchers',
      trailing: StatusChip(
        label: '$usable usable',
        color: usable > 0 ? AppTheme.success : AppTheme.textTertiary,
        dense: true,
      ),
      children: [
        for (final voucher in _vouchers) _VoucherCard(voucher: voucher),
      ],
    );
  }
}

class _VoucherCard extends StatelessWidget {
  const _VoucherCard({required this.voucher});

  final CustomerVoucher voucher;

  @override
  Widget build(BuildContext context) {
    final v = voucher;
    final color = v.isUsable
        ? AppTheme.success
        : (v.isExpired ? AppTheme.danger : AppTheme.textTertiary);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    v.code,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                StatusChip(label: v.stateLabel, color: color, dense: true),
                const SizedBox(width: 6),
                CopyChip(value: v.code, label: 'Code'),
              ],
            ),
            if ((v.description ?? '').isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                v.description!,
                style: const TextStyle(
                  color: AppTheme.textTertiary,
                  fontSize: 11.5,
                ),
              ),
            ],
            const SizedBox(height: 7),
            InfoRow(label: 'Discount', value: v.discountLabel),
            InfoRow(
              label: 'Min order paid',
              value: v.minOrderAmount.toStringAsFixed(2),
            ),
            InfoRow(
              label: 'Max discount',
              value: v.maxDiscountAmount == null
                  ? 'No cap'
                  : v.maxDiscountAmount!.toStringAsFixed(2),
            ),
            InfoRow(
              label: 'Expiry date',
              value: v.expiresAt == null
                  ? 'No expiry'
                  : DateFormat('d MMM yyyy').format(v.expiresAt!.toLocal()),
            ),
            InfoRow(
              label: 'Used by customer',
              value: v.usagePerUser == null
                  ? '${v.usedByCustomer} (unlimited)'
                  : '${v.usedByCustomer} of ${v.usagePerUser}',
            ),
            InfoRow(
              label: 'Scope',
              value: v.restaurantName ?? 'All restaurants',
            ),
          ],
        ),
      ),
    );
  }
}

class OrderReportsSection extends StatefulWidget {
  const OrderReportsSection({super.key, required this.orderId});

  final String orderId;

  @override
  State<OrderReportsSection> createState() => _OrderReportsSectionState();
}

class _OrderReportsSectionState extends State<OrderReportsSection> {
  List<OrderReport> _reports = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(OrderReportsSection old) {
    super.didUpdateWidget(old);
    if (old.orderId != widget.orderId) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final reports = await SupportService.instance.orderReports(widget.orderId);
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  Future<void> _setStatus(OrderReport report, String status) async {
    final resolving = status == 'resolved' || status == 'dismissed';
    final note = resolving
        ? await promptForText(
            context,
            title: status == 'resolved' ? 'Resolve report' : 'Dismiss report',
            hint: 'What did you do? (optional)',
            confirmLabel: status == 'resolved' ? 'Resolve' : 'Dismiss',
            multiline: true,
          )
        : null;
    // The dialog returns null when cancelled, so only bail for those actions
    // where a note was actually requested.
    if (resolving && note == null) return;
    if (!mounted) return;

    try {
      await SupportService.instance.resolveOrderReport(
        report.id,
        status,
        note: note,
      );
      if (!mounted) return;
      showToast(context, 'Report marked as $status');
      await _load();
    } catch (e) {
      if (!mounted) return;
      showToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const PanelSection(
        title: 'Rider reports',
        children: [
          Text(
            'Loading reports…',
            style: TextStyle(color: AppTheme.textTertiary, fontSize: 12),
          ),
        ],
      );
    }

    if (_error != null) {
      return PanelSection(
        title: 'Rider reports',
        trailing: IconButton(
          tooltip: 'Retry',
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded, size: 14),
          visualDensity: VisualDensity.compact,
          color: AppTheme.textTertiary,
        ),
        children: [
          Text(
            _error!,
            style: const TextStyle(color: AppTheme.danger, fontSize: 12),
          ),
        ],
      );
    }

    if (_reports.isEmpty) {
      return const PanelSection(
        title: 'Rider reports',
        children: [
          Text(
            'No problems reported on this order.',
            style: TextStyle(color: AppTheme.textTertiary, fontSize: 12),
          ),
        ],
      );
    }

    final open = _reports.where((r) => r.isOpen).length;

    return PanelSection(
      title: 'Rider reports',
      trailing: open > 0
          ? StatusChip(
              label: '$open open',
              color: AppTheme.warning,
              dense: true,
            )
          : null,
      children: [
        for (final report in _reports)
          _ReportCard(report: report, onSetStatus: _setStatus),
      ],
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report, required this.onSetStatus});

  final OrderReport report;
  final Future<void> Function(OrderReport, String) onSetStatus;

  @override
  Widget build(BuildContext context) {
    final color = switch (report.severity) {
      'critical' => AppTheme.danger,
      'high' => AppTheme.warning,
      'low' => AppTheme.textTertiary,
      _ => AppTheme.info,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  report.categoryLabel,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              StatusChip(
                label: report.severity.toUpperCase(),
                color: color,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 7),
          SelectableText(
            report.description,
            style: const TextStyle(fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 8),
          Text(
            [
              report.reporterName ?? report.reporterType,
              if (report.orderStatusAtReport != null)
                'at ${report.orderStatusAtReport}',
              if (report.createdAt != null)
                _dayTime.format(report.createdAt!.toLocal()),
            ].join(' · '),
            style: const TextStyle(
              color: AppTheme.textTertiary,
              fontSize: 10.5,
            ),
          ),
          if (report.coordinates != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.place_outlined,
                    size: 12, color: AppTheme.textTertiary),
                const SizedBox(width: 6),
                Expanded(
                  child: CopyChip(
                    value: report.coordinates!,
                    label: 'Coordinates',
                  ),
                ),
              ],
            ),
          ],
          if (report.resolutionNote != null) ...[
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.success.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                report.resolutionNote!,
                style: const TextStyle(fontSize: 11.5, height: 1.35),
              ),
            ),
          ],
          if (report.isOpen) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (report.status == 'open')
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => onSetStatus(report, 'acknowledged'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        textStyle: const TextStyle(fontSize: 11),
                      ),
                      child: const Text('Acknowledge'),
                    ),
                  ),
                if (report.status == 'open') const SizedBox(width: 7),
                Expanded(
                  child: FilledButton(
                    onPressed: () => onSetStatus(report, 'resolved'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      textStyle: const TextStyle(fontSize: 11),
                    ),
                    child: const Text('Resolve'),
                  ),
                ),
                const SizedBox(width: 7),
                IconButton(
                  tooltip: 'Dismiss',
                  onPressed: () => onSetStatus(report, 'dismissed'),
                  icon: const Icon(Icons.close_rounded, size: 14),
                  visualDensity: VisualDensity.compact,
                  color: AppTheme.textTertiary,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
