import 'package:flutter/material.dart';

import '../config.dart';
import '../models.dart';
import '../support_service.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Per-agent settings: availability, how many chats they will take, and the
/// quick replies available in the composer.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    required this.boot,
    required this.onPresenceChanged,
    required this.onMaxChatsChanged,
    super.key,
  });

  final SupportBootstrap boot;
  final ValueChanged<String> onPresenceChanged;
  final ValueChanged<int> onMaxChatsChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late String _presence = widget.boot.me.presence;
  late int _maxChats = widget.boot.me.maxConcurrentChats;
  bool _saving = false;

  List<QuickReply> _replies = const [];
  bool _loadingReplies = true;

  @override
  void initState() {
    super.initState();
    _replies = widget.boot.quickReplies;
    _loadReplies();
  }

  /// Re-read them with their ids: the bootstrap payload omits the id, and
  /// editing a row in place needs it.
  Future<void> _loadReplies() async {
    try {
      final replies = await SupportService.instance.quickReplies();
      if (!mounted) return;
      setState(() {
        _replies = replies;
        _loadingReplies = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingReplies = false);
    }
  }

  Future<void> _editReply(QuickReply? existing) async {
    final result = await showQuickReplyEditor(context, existing);
    if (result == null) return;

    try {
      await SupportService.instance.saveQuickReply(
        id: existing?.id,
        title: result.title,
        body: result.body,
        shortcut: result.shortcut,
        isActive: result.isActive,
        sortOrder: result.sortOrder,
      );
      await _loadReplies();
      if (mounted) {
        showToast(
          context,
          existing == null ? 'Quick reply added' : 'Quick reply updated',
        );
      }
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _deleteReply(QuickReply reply) async {
    final id = reply.id;
    if (id == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete quick reply', style: TextStyle(fontSize: 15)),
        content: Text('Remove "${reply.title}" from the composer?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await SupportService.instance.deleteQuickReply(id);
      await _loadReplies();
      if (mounted) showToast(context, 'Quick reply deleted');
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _saveMaxChats(int value) async {
    setState(() {
      _maxChats = value;
      _saving = true;
    });
    try {
      await SupportService.instance.setMaxConcurrentChats(value);
      widget.onMaxChatsChanged(value);
      if (mounted) showToast(context, 'Chat limit updated');
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.boot.me;

    return ColoredBox(
      color: AppTheme.bg,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Card(
                  title: 'Account',
                  child: Column(
                    children: [
                      InfoRow(label: 'Name', value: me.name),
                      InfoRow(label: 'Email', value: me.email, copyable: true),
                      InfoRow(label: 'Role', value: me.roleLabel),
                      InfoRow(
                        label: 'Queues',
                        value: widget.boot.queues.isEmpty
                            ? 'None assigned'
                            : widget.boot.queues
                                .map((q) => q.name)
                                .join(', '),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _Card(
                  title: 'Availability',
                  subtitle: 'Routing skips you unless you are online.',
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final p in const [
                        'online',
                        'busy',
                        'away',
                        'offline',
                      ])
                        ChoiceChip(
                          label: Text(
                            p[0].toUpperCase() + p.substring(1),
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          avatar: PresenceDot(presence: p),
                          selected: _presence == p,
                          selectedColor: AppTheme.primarySoft,
                          onSelected: (_) {
                            setState(() => _presence = p);
                            widget.onPresenceChanged(p);
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _Card(
                  title: 'Max active chats',
                  subtitle:
                      'The most conversations that will be routed to you at '
                      'once. Cases already assigned are not affected.',
                  child: Row(
                    children: [
                      Expanded(
                        child: Slider(
                          value: _maxChats.toDouble().clamp(1, 12),
                          min: 1,
                          max: 12,
                          divisions: 11,
                          label: '$_maxChats',
                          onChanged: _saving
                              ? null
                              : (v) => setState(() => _maxChats = v.round()),
                          onChangeEnd: (v) => _saveMaxChats(v.round()),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        child: Text(
                          '$_maxChats',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _quickReplyCard(me),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickReplyCard(SupportAgent me) {
    // Only supervisors and managers may write, so agents get the list without
    // controls that would fail against the table's policy.
    final canEdit = me.isSupervisor;

    return _Card(
      title: 'Quick replies',
      subtitle: canEdit
          ? 'Available to every agent in the composer.'
          : '${_replies.length} available in the composer. A supervisor '
              'maintains this list.',
      trailing: canEdit
          ? OutlinedButton.icon(
              onPressed: () => _editReply(null),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('Add'),
            )
          : null,
      child: _loadingReplies
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          : _replies.isEmpty
              ? const Text(
                  'No quick replies configured.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textTertiary,
                  ),
                )
              : Column(
                  children: [
                    for (final reply in _replies)
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceAlt,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        reply.title,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (reply.shortcut != null) ...[
                                        const SizedBox(width: 6),
                                        Text(
                                          '/${reply.shortcut}',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.primaryDim,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                      if (!reply.isActive) ...[
                                        const SizedBox(width: 6),
                                        const Text(
                                          'hidden',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.textTertiary,
                                            fontStyle: FontStyle.italic,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    reply.body,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppTheme.textSecondary,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (canEdit) ...[
                              IconButton(
                                tooltip: 'Edit',
                                iconSize: 15,
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _editReply(reply),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                iconSize: 15,
                                visualDensity: VisualDensity.compact,
                                color: AppTheme.danger,
                                onPressed: () => _deleteReply(reply),
                                icon: const Icon(Icons.delete_outline_rounded),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border.all(color: AppTheme.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textTertiary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quick reply editor
// ---------------------------------------------------------------------------
/// Collects a quick reply from the agent. Returns null when cancelled.
Future<QuickReply?> showQuickReplyEditor(
  BuildContext context,
  QuickReply? existing,
) async {
  final title = TextEditingController(text: existing?.title ?? "");
  final body = TextEditingController(text: existing?.body ?? "");
  final shortcut = TextEditingController(text: existing?.shortcut ?? "");
  final order = TextEditingController(text: "${existing?.sortOrder ?? 0}");
  var active = existing?.isActive ?? true;
  String? error;

  final result = await showDialog<QuickReply>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(
          existing == null ? "New quick reply" : "Edit quick reply",
          style: const TextStyle(fontSize: 15),
        ),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: title,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: "Title",
                  hintText: "What the agent sees in the list",
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: body,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: "Message",
                  hintText: "The text inserted into the composer",
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: shortcut,
                      decoration: const InputDecoration(
                        labelText: "Shortcut",
                        hintText: "refund (optional)",
                        prefixText: "/",
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: order,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: "Order"),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Switch(
                    value: active,
                    onChanged: (v) => setLocal(() => active = v),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    "Show in the composer",
                    style: TextStyle(fontSize: 12.5),
                  ),
                ],
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.danger,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () {
              // The table rejects an empty title or body, so catch it here
              // rather than letting the write fail.
              if (title.text.trim().isEmpty || body.text.trim().isEmpty) {
                setLocal(() => error = "A title and a message are required.");
                return;
              }
              Navigator.of(ctx).pop(
                QuickReply(
                  title: title.text.trim(),
                  body: body.text.trim(),
                  shortcut: shortcut.text.trim().isEmpty
                      ? null
                      : shortcut.text.trim(),
                  isActive: active,
                  sortOrder: int.tryParse(order.text.trim()) ?? 0,
                ),
              );
            },
            child: const Text("Save"),
          ),
        ],
      ),
    ),
  );

  title.dispose();
  body.dispose();
  shortcut.dispose();
  order.dispose();
  return result;
}
