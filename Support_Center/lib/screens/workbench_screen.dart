import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../models.dart';
import '../support_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'workspace_panels.dart';

/// The agent's live queue: chats in progress on the left, the conversation and
/// its context on the right.
///
/// Split from the case tables deliberately. This screen answers "who is waiting
/// for me right now", so it stays a chat view; anything historical or filtered
/// belongs in Case Search or My Case.
class WorkbenchScreen extends StatefulWidget {
  const WorkbenchScreen({
    required this.boot,
    super.key,
    this.initialConversationId,
  });

  final SupportBootstrap boot;

  /// Opened immediately, so another screen can deep-link into a conversation.
  final String? initialConversationId;

  @override
  State<WorkbenchScreen> createState() => _WorkbenchScreenState();
}

class _WorkbenchScreenState extends State<WorkbenchScreen> {
  List<InboxItem> _items = const [];
  bool _loadingList = true;
  String? _listError;

  /// Hides closed chats that were already resolved, which is the default an
  /// agent wants: the closed list is for picking up something that came back.
  bool _unresolvedOnly = true;
  bool _closedExpanded = true;

  String? _selectedId;
  Workspace? _workspace;
  bool _loadingWorkspace = false;
  String? _workspaceError;

  RealtimeChannel? _inboxChannel;
  RealtimeChannel? _convChannel;
  Timer? _listPoll;

  static const _activeStatuses = {'new', 'waiting', 'active', 'pending'};

  @override
  void initState() {
    super.initState();
    _loadList();

    final initial = widget.initialConversationId;
    if (initial != null && initial.isNotEmpty) {
      _select(initial);
    }

    _inboxChannel = SupportService.instance.subscribeToInbox(
      onChange: () => _loadList(silent: true),
    );
    // Safety net in case the socket drops without notifying us.
    _listPoll = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _loadList(silent: true),
    );
  }

  @override
  void dispose() {
    _listPoll?.cancel();
    final inbox = _inboxChannel;
    if (inbox != null) SupportService.instance.removeChannel(inbox);
    final conv = _convChannel;
    if (conv != null) SupportService.instance.removeChannel(conv);
    super.dispose();
  }

  List<InboxItem> get _active =>
      _items.where((i) => _activeStatuses.contains(i.status)).toList();

  List<InboxItem> get _closed {
    final closed = _items
        .where((i) => !_activeStatuses.contains(i.status))
        .toList();
    if (!_unresolvedOnly) return closed;
    return closed.where((i) => i.unread > 0).toList();
  }

  Future<void> _loadList({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loadingList = true;
        _listError = null;
      });
    }
    try {
      final items = await SupportService.instance.inbox(assignedToMe: true);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loadingList = false;
        _listError = null;
      });
      _dropSelectionIfGone();
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _loadingList = false;
        _listError = friendlyError(e);
      });
    }
  }

  /// Closes the open conversation when it is no longer on either list.
  ///
  /// This is what makes the queue honest after a refresh or after Unresolved
  /// Only is switched on: if the chat an agent is looking at has dropped out of
  /// view, leaving it on screen would suggest they still have work in hand.
  void _dropSelectionIfGone() {
    final selected = _selectedId;
    if (selected == null) return;

    final stillVisible = _active.any((i) => i.id == selected) ||
        _closed.any((i) => i.id == selected);
    if (stillVisible) return;

    final channel = _convChannel;
    if (channel != null) SupportService.instance.removeChannel(channel);
    _convChannel = null;

    setState(() {
      _selectedId = null;
      _workspace = null;
      _workspaceError = null;
      _loadingWorkspace = false;
    });
  }

  Future<void> _select(String conversationId) async {
    if (_selectedId == conversationId) return;

    final previous = _convChannel;
    if (previous != null) SupportService.instance.removeChannel(previous);

    setState(() {
      _selectedId = conversationId;
      _workspace = null;
      _workspaceError = null;
      _loadingWorkspace = true;
    });

    await _loadWorkspace();

    if (!mounted) return;
    _convChannel = SupportService.instance.subscribeToConversation(
      conversationId: conversationId,
      onChange: () => _loadWorkspace(silent: true),
    );

    try {
      await SupportService.instance.markRead(conversationId);
      await _loadList(silent: true);
    } catch (_) {
      // Clearing the badge is cosmetic; never interrupt the agent for it.
    }
  }

  Future<void> _loadWorkspace({bool silent = false}) async {
    final id = _selectedId;
    if (id == null) return;
    if (!silent) setState(() => _loadingWorkspace = true);
    try {
      final ws = await SupportService.instance.workspace(id);
      if (!mounted || _selectedId != id) return;
      setState(() {
        _workspace = ws;
        _loadingWorkspace = false;
        _workspaceError = null;
      });
    } catch (e) {
      if (!mounted || _selectedId != id) return;
      if (silent) return;
      setState(() {
        _loadingWorkspace = false;
        _workspaceError = friendlyError(e);
      });
    }
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    try {
      await action();
      await _loadWorkspace(silent: true);
      await _loadList(silent: true);
      if (mounted && successMessage != null) {
        showToast(context, successMessage);
      }
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 280, child: _sidebar()),
        const PanelDivider(),
        Expanded(child: _main()),
        if (_workspace != null) ...[
          const PanelDivider(),
          SizedBox(width: 340, child: ContextPanel(workspace: _workspace!)),
        ],
      ],
    );
  }

  Widget _sidebar() {
    return ColoredBox(
      color: AppTheme.surface,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          _SectionHeader(
            label: 'Active Chats',
            count: _active.length,
            trailing: IconButton(
              tooltip: 'Refresh',
              iconSize: 15,
              visualDensity: VisualDensity.compact,
              onPressed: _loadList,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
          if (_loadingList && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
            )
          else if (_listError != null)
            _Empty(label: _listError!)
          else if (_active.isEmpty)
            const _Empty(label: 'No chats here')
          else
            for (final item in _active)
              _ChatRow(
                item: item,
                selected: item.id == _selectedId,
                onTap: () => _select(item.id),
              ),
          _SectionHeader(
            label: 'Closed Chats',
            count: _closed.length,
            collapsed: !_closedExpanded,
            onToggle: () =>
                setState(() => _closedExpanded = !_closedExpanded),
          ),
          if (_closedExpanded) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Unresolved Only',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  Transform.scale(
                    scale: 0.75,
                    child: Switch(
                      value: _unresolvedOnly,
                      onChanged: (v) {
                        setState(() => _unresolvedOnly = v);
                        _dropSelectionIfGone();
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (_closed.isEmpty)
              const _Empty(label: 'No chats here')
            else
              for (final item in _closed)
                _ChatRow(
                  item: item,
                  selected: item.id == _selectedId,
                  onTap: () => _select(item.id),
                ),
          ],
        ],
      ),
    );
  }

  Widget _main() {
    if (_selectedId == null) {
      return const ColoredBox(
        color: AppTheme.bg,
        child: StateView(
          icon: Icons.desktop_windows_outlined,
          title: 'No chats in your queue',
          message: 'Pick a chat on the left, or take a case from Case Search.',
        ),
      );
    }

    if (_loadingWorkspace && _workspace == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }

    if (_workspaceError != null && _workspace == null) {
      return StateView(
        icon: Icons.cloud_off_rounded,
        title: 'Could not open this conversation',
        message: _workspaceError,
        actionLabel: 'Try again',
        onAction: _loadWorkspace,
        isError: true,
      );
    }

    return ChatPanel(
      workspace: _workspace!,
      boot: widget.boot,
      onRunAction: _runAction,
      onRefresh: () => _loadWorkspace(silent: true),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.label,
    required this.count,
    this.trailing,
    this.collapsed,
    this.onToggle,
  });

  final String label;
  final int count;
  final Widget? trailing;
  final bool? collapsed;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.only(left: 14, right: 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppTheme.textTertiary,
            ),
          ),
          const Spacer(),
          if (trailing != null) trailing!,
          if (onToggle != null)
            IconButton(
              iconSize: 16,
              visualDensity: VisualDensity.compact,
              onPressed: onToggle,
              icon: Icon(
                collapsed == true
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_up_rounded,
              ),
            ),
        ],
      ),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final InboxItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primarySoft : Colors.transparent,
          border: const Border(
            bottom: BorderSide(color: AppTheme.border),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.requesterName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (item.unread > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.danger,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${item.unread}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Text(
                  item.requesterLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textTertiary,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  item.reference,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textTertiary,
                  ),
                ),
                if (item.slaAtRisk) ...[
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.timer_outlined,
                    size: 12,
                    color: AppTheme.danger,
                  ),
                ],
              ],
            ),
            if (item.lastMessage != null) ...[
              const SizedBox(height: 3),
              Text(
                item.lastMessage!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26),
      child: Column(
        children: [
          const Icon(
            Icons.inbox_outlined,
            size: 22,
            color: AppTheme.textTertiary,
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: AppTheme.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
