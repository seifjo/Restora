import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../models.dart';
import '../support_service.dart';
import '../widgets/common.dart';
import 'workspace_panels.dart';

/// One case, opened in its own tab from a result table.
///
/// Deliberately self-loading: a tab must survive the table that opened it being
/// re-queried, reset, or closed, so it owns its data rather than being handed a
/// row that will go stale.
class CaseDetailScreen extends StatefulWidget {
  const CaseDetailScreen({
    required this.conversationId,
    required this.boot,
    super.key,
  });

  final String conversationId;
  final SupportBootstrap boot;

  @override
  State<CaseDetailScreen> createState() => _CaseDetailScreenState();
}

class _CaseDetailScreenState extends State<CaseDetailScreen> {
  Workspace? _workspace;
  bool _loading = true;
  String? _error;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _load();
    _channel = SupportService.instance.subscribeToConversation(
      conversationId: widget.conversationId,
      onChange: () => _load(silent: true),
    );
    _markRead();
  }

  @override
  void dispose() {
    final channel = _channel;
    if (channel != null) SupportService.instance.removeChannel(channel);
    super.dispose();
  }

  Future<void> _markRead() async {
    try {
      await SupportService.instance.markRead(widget.conversationId);
    } catch (_) {
      // Cosmetic.
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final ws = await SupportService.instance.workspace(
        widget.conversationId,
      );
      if (!mounted) return;
      setState(() {
        _workspace = ws;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    try {
      await action();
      await _load(silent: true);
      if (mounted && successMessage != null) {
        showToast(context, successMessage);
      }
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _workspace == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    }

    if (_error != null && _workspace == null) {
      return StateView(
        icon: Icons.cloud_off_rounded,
        title: 'Could not open this case',
        message: _error,
        actionLabel: 'Try again',
        onAction: _load,
        isError: true,
      );
    }

    final workspace = _workspace!;
    return Row(
      children: [
        Expanded(
          child: ChatPanel(
            workspace: workspace,
            boot: widget.boot,
            onRunAction: _runAction,
            onRefresh: () => _load(silent: true),
          ),
        ),
        const PanelDivider(),
        SizedBox(width: 340, child: ContextPanel(workspace: workspace)),
      ],
    );
  }
}
