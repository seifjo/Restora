import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';

const _priorities = <(String, String)>[
  ('Low', 'low'),
  ('Medium', 'medium'),
  ('High', 'high'),
  ('Urgent', 'urgent'),
];

/// Single free-text prompt, used for internal notes.
Future<String?> promptForText(
  BuildContext context, {
  required String title,
  required String hint,
  required String confirmLabel,
  bool multiline = false,
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(title, style: const TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 440,
        child: TextField(
          controller: controller,
          autofocus: true,
          minLines: multiline ? 4 : 1,
          maxLines: multiline ? 8 : 1,
          style: const TextStyle(fontSize: 13.5),
          decoration: InputDecoration(hintText: hint),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, controller.text),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Create ticket
// ---------------------------------------------------------------------------
class TicketDraft {
  const TicketDraft({
    required this.categoryKey,
    required this.subject,
    required this.priority,
    this.description,
  });

  final String categoryKey;
  final String subject;
  final String priority;
  final String? description;
}

Future<TicketDraft?> showTicketDialog(
  BuildContext context, {
  required List<TicketCategory> categories,
  String defaultSubject = '',
}) {
  return showDialog<TicketDraft>(
    context: context,
    builder: (_) => _TicketDialog(
      categories: categories,
      defaultSubject: defaultSubject,
    ),
  );
}

class _TicketDialog extends StatefulWidget {
  const _TicketDialog({required this.categories, required this.defaultSubject});

  final List<TicketCategory> categories;
  final String defaultSubject;

  @override
  State<_TicketDialog> createState() => _TicketDialogState();
}

class _TicketDialogState extends State<_TicketDialog> {
  late final TextEditingController _subject =
      TextEditingController(text: widget.defaultSubject);
  final _description = TextEditingController();
  String? _category;
  String _priority = 'medium';
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.categories.isNotEmpty) {
      _category = widget.categories.first.key;
      _priority = widget.categories.first.defaultPriority;
    }
  }

  @override
  void dispose() {
    _subject.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    final subject = _subject.text.trim();
    if (_category == null) {
      setState(() => _error = 'Choose a category.');
      return;
    }
    if (subject.isEmpty) {
      setState(() => _error = 'Add a short subject.');
      return;
    }
    final description = _description.text.trim();
    Navigator.pop(
      context,
      TicketDraft(
        categoryKey: _category!,
        subject: subject,
        priority: _priority,
        description: description.isEmpty ? null : description,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('Create ticket', style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _category,
              dropdownColor: AppTheme.surfaceAlt,
              decoration: const InputDecoration(labelText: 'Category'),
              style: const TextStyle(fontSize: 13.5),
              items: [
                for (final c in widget.categories)
                  DropdownMenuItem(value: c.key, child: Text(c.name)),
              ],
              onChanged: (v) {
                if (v == null) return;
                final category =
                    widget.categories.firstWhere((c) => c.key == v);
                setState(() {
                  _category = v;
                  _priority = category.defaultPriority;
                });
              },
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _subject,
              autofocus: true,
              style: const TextStyle(fontSize: 13.5),
              decoration: const InputDecoration(labelText: 'Subject'),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _priority,
              dropdownColor: AppTheme.surfaceAlt,
              decoration: const InputDecoration(labelText: 'Priority'),
              style: const TextStyle(fontSize: 13.5),
              items: [
                for (final p in _priorities)
                  DropdownMenuItem(value: p.$2, child: Text(p.$1)),
              ],
              onChanged: (v) => setState(() => _priority = v ?? 'medium'),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _description,
              minLines: 3,
              maxLines: 6,
              style: const TextStyle(fontSize: 13.5),
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(color: AppTheme.danger, fontSize: 12.5),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
          child: const Text('Create ticket'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Transfer
// ---------------------------------------------------------------------------
class TransferRequest {
  const TransferRequest({this.agentId, this.queueId, this.reason});

  final String? agentId;
  final String? queueId;
  final String? reason;
}

Future<TransferRequest?> showTransferDialog(
  BuildContext context, {
  required List<SupportAgent> agents,
  required List<SupportQueue> queues,
}) {
  return showDialog<TransferRequest>(
    context: context,
    builder: (_) => _TransferDialog(agents: agents, queues: queues),
  );
}

class _TransferDialog extends StatefulWidget {
  const _TransferDialog({required this.agents, required this.queues});

  final List<SupportAgent> agents;
  final List<SupportQueue> queues;

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  final _reason = TextEditingController();
  String? _agentId;
  String? _queueId;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    if (_agentId == null && _queueId == null) {
      setState(() => _error = 'Choose an agent or a queue to transfer to.');
      return;
    }
    final reason = _reason.text.trim();
    Navigator.pop(
      context,
      TransferRequest(
        agentId: _agentId,
        queueId: _queueId,
        reason: reason.isEmpty ? null : reason,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('Transfer conversation',
          style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Transfer to a specific agent, or back to a queue so any '
              'available agent can pick it up.',
              style: TextStyle(
                color: AppTheme.textTertiary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String?>(
              initialValue: _agentId,
              dropdownColor: AppTheme.surfaceAlt,
              decoration: const InputDecoration(labelText: 'Agent'),
              style: const TextStyle(fontSize: 13.5),
              items: [
                const DropdownMenuItem(value: null, child: Text('No agent')),
                for (final a in widget.agents)
                  DropdownMenuItem(
                    value: a.id,
                    child: Text('${a.name} · ${a.roleLabel}'),
                  ),
              ],
              onChanged: (v) => setState(() {
                _agentId = v;
                if (v != null) _queueId = null;
              }),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String?>(
              initialValue: _queueId,
              dropdownColor: AppTheme.surfaceAlt,
              decoration: const InputDecoration(labelText: 'Queue'),
              style: const TextStyle(fontSize: 13.5),
              items: [
                const DropdownMenuItem(value: null, child: Text('Keep queue')),
                for (final q in widget.queues)
                  DropdownMenuItem(value: q.id, child: Text(q.name)),
              ],
              onChanged: (v) => setState(() {
                _queueId = v;
                if (v != null) _agentId = null;
              }),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _reason,
              minLines: 2,
              maxLines: 4,
              style: const TextStyle(fontSize: 13.5),
              decoration: const InputDecoration(
                labelText: 'Reason (recorded in the audit trail)',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(color: AppTheme.danger, fontSize: 12.5),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
          child: const Text('Transfer'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Escalate
// ---------------------------------------------------------------------------
class EscalationRequest {
  const EscalationRequest({required this.reason, required this.priority});

  final String reason;
  final String priority;
}

Future<EscalationRequest?> showEscalateDialog(BuildContext context) {
  return showDialog<EscalationRequest>(
    context: context,
    builder: (_) => const _EscalateDialog(),
  );
}

class _EscalateDialog extends StatefulWidget {
  const _EscalateDialog();

  @override
  State<_EscalateDialog> createState() => _EscalateDialogState();
}

class _EscalateDialogState extends State<_EscalateDialog> {
  final _reason = TextEditingController();
  String _priority = 'high';
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = _reason.text.trim();
    if (reason.length < 5) {
      setState(() => _error = 'Explain why this needs escalating.');
      return;
    }
    Navigator.pop(
      context,
      EscalationRequest(reason: reason, priority: _priority),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('Escalate conversation',
          style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Supervisors are notified immediately and the conversation moves '
              'to the escalation queue.',
              style: TextStyle(
                color: AppTheme.textTertiary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _reason,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              style: const TextStyle(fontSize: 13.5),
              decoration: const InputDecoration(labelText: 'Reason'),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _priority,
              dropdownColor: AppTheme.surfaceAlt,
              decoration: const InputDecoration(labelText: 'New priority'),
              style: const TextStyle(fontSize: 13.5),
              items: [
                for (final p in _priorities)
                  DropdownMenuItem(value: p.$2, child: Text(p.$1)),
              ],
              onChanged: (v) => setState(() => _priority = v ?? 'high'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(color: AppTheme.danger, fontSize: 12.5),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 40),
            backgroundColor: AppTheme.warning,
          ),
          child: const Text('Escalate'),
        ),
      ],
    );
  }
}
