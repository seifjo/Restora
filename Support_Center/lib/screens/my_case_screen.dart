import 'dart:async';

import 'package:flutter/material.dart';

import '../case_models.dart';
import '../config.dart';
import '../support_service.dart';
import '../theme.dart';
import '../widgets/case_table.dart';
import '../widgets/common.dart';
import '../widgets/filter_bar.dart';
import 'workspace_dialogs.dart';

/// The agent's own workload, split into the buckets they are measured on.
///
/// Everything here is already assigned to the signed-in agent; the buckets are
/// different questions about the same list, which is why the counts come from a
/// single call rather than seven.
class MyCaseScreen extends StatefulWidget {
  const MyCaseScreen({required this.onOpenCase, super.key});

  final void Function(CaseRow row) onOpenCase;

  @override
  State<MyCaseScreen> createState() => _MyCaseScreenState();
}

class _MyCaseScreenState extends State<MyCaseScreen> {
  CaseBucket _bucket = CaseBucket.unsolved;
  String? _status;
  String? _tag;

  CasePage _page = CasePage.empty;
  CaseCounts _counts = CaseCounts.empty;
  bool _loading = true;
  String? _error;
  int _pageIndex = 1;
  int _pageSize = 40;
  Set<String> _selected = {};
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    // Countdown columns go stale on their own, so the list refreshes itself.
    _poll = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _load(silent: true),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Every tag the agent has used on the cases currently loaded, for the filter.
  List<String> get _knownTags {
    final all = <String>{};
    for (final row in _page.rows) {
      all.addAll(row.myTags);
    }
    final tag = _tag;
    if (tag != null) all.add(tag);
    return all.toList()..sort();
  }

  Future<void> _load({bool silent = false, bool keepPage = false}) async {
    if (!keepPage && !silent) _pageIndex = 1;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final page = await SupportService.instance.myCases(
        bucket: _bucket,
        status: _status,
        tag: _tag,
        limit: _pageSize,
        offset: (_pageIndex - 1) * _pageSize,
      );
      final counts = await SupportService.instance.myCaseCounts();
      if (!mounted) return;
      setState(() {
        _page = page;
        _counts = counts;
        _loading = false;
        if (!silent) _selected = {};
      });
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  Future<void> _tagSelection() async {
    if (_selected.isEmpty) return;

    final tag = await promptForText(
      context,
      title: 'Tag ${_selected.length} case(s)',
      hint: 'For example: waiting on merchant',
      confirmLabel: 'Add tag',
    );
    if (tag == null || tag.trim().isEmpty) return;

    final ids = _selected.toList();
    try {
      for (final id in ids) {
        await SupportService.instance.addCaseTag(id, tag.trim());
      }
      if (!mounted) return;
      showToast(context, 'Tagged ${ids.length} case(s)');
      await _load(silent: true);
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _editNote(CaseRow row) async {
    final note = await promptForText(
      context,
      title: 'Note on ${row.reference}',
      hint: 'Only you can see this',
      confirmLabel: 'Save',
      multiline: true,
    );
    if (note == null) return;

    try {
      await SupportService.instance.saveCaseNote(row.id, note.trim());
      if (!mounted) return;
      await _load(silent: true);
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _header(),
        _filters(),
        Expanded(
          child: ColoredBox(
            color: AppTheme.surface,
            child: _error != null
                ? StateView(
                    icon: Icons.cloud_off_rounded,
                    title: 'Could not load your cases',
                    message: _error,
                    actionLabel: 'Try again',
                    onAction: _load,
                    isError: true,
                  )
                : CaseTable<CaseRow>(
                    columns: _columns(),
                    rows: _page.rows,
                    rowId: (r) => r.id,
                    onRowTap: widget.onOpenCase,
                    selectedIds: _selected,
                    onSelectionChanged: (s) => setState(() => _selected = s),
                    loading: _loading,
                    total: _page.total,
                    page: _pageIndex,
                    pageSize: _pageSize,
                    onPageChanged: (p) {
                      setState(() => _pageIndex = p);
                      _load(keepPage: true);
                    },
                    onPageSizeChanged: (n) {
                      setState(() {
                        _pageSize = n;
                        _pageIndex = 1;
                      });
                      _load();
                    },
                  ),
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
                'My Case',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 10),
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('Refresh'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          CountedTabs(
            selectedIndex: CaseBucket.values.indexOf(_bucket),
            onSelect: (i) {
              setState(() {
                _bucket = CaseBucket.values[i];
                _pageIndex = 1;
              });
              _load();
            },
            tabs: [
              for (final b in CaseBucket.values)
                (
                  b.label,
                  _counts.of(b),
                  b == CaseBucket.timeout || b == CaseBucket.upgraded,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filters() {
    return Container(
      color: AppTheme.surfaceAlt,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          FilterField(
            label: 'Status',
            width: 210,
            child: FilterDropdown<String>(
              value: _status,
              hint: 'All',
              items: const [
                ('new', 'New'),
                ('waiting', 'Waiting'),
                ('active', 'Active'),
                ('pending', 'Pending'),
                ('resolved', 'Resolved'),
                ('closed', 'Closed'),
              ],
              onChanged: (v) {
                setState(() => _status = v);
                _load();
              },
            ),
          ),
          const SizedBox(width: 12),
          FilterField(
            label: 'My tags',
            width: 230,
            child: FilterDropdown<String>(
              value: _tag,
              hint: 'All',
              items: [for (final t in _knownTags) (t, t)],
              onChanged: (v) {
                setState(() => _tag = v);
                _load();
              },
            ),
          ),
          const SizedBox(width: 14),
          Text(
            'Selected ${_selected.length}',
            style: const TextStyle(
              fontSize: 12,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _selected.isEmpty ? null : _tagSelection,
            icon: const Icon(Icons.sell_outlined, size: 14),
            label: const Text('Add tag'),
          ),
        ],
      ),
    );
  }

  List<CaseColumn<CaseRow>> _columns() => [
        CaseColumn(
          label: 'Case ID',
          width: 118,
          cell: (r) => CaseRefCell(r.reference),
        ),
        CaseColumn(
          label: 'My tags',
          width: 150,
          cell: (r) => r.myTags.isEmpty
              ? const Text(
                  '--',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textTertiary,
                  ),
                )
              : Wrap(
                  spacing: 4,
                  runSpacing: 3,
                  children: [
                    for (final t in r.myTags.take(3))
                      Pill(t, color: AppTheme.info),
                  ],
                ),
        ),
        CaseColumn(
          label: 'My notes',
          width: 180,
          cell: (r) => InkWell(
            onTap: () => _editNote(r),
            child: Text(
              r.myNote?.isNotEmpty == true ? r.myNote! : 'Add a note',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.3,
                fontStyle: r.myNote?.isNotEmpty == true
                    ? FontStyle.normal
                    : FontStyle.italic,
                color: r.myNote?.isNotEmpty == true
                    ? AppTheme.textPrimary
                    : AppTheme.textTertiary,
              ),
            ),
          ),
        ),
        CaseColumn(
          label: 'Remaining visit time (minutes)',
          width: 150,
          sortKey: 'visit',
          cell: (r) => CountdownCell(r.visitMinutesLeft),
        ),
        CaseColumn(
          label: 'Remaining processing time (minutes)',
          width: 165,
          sortKey: 'processing',
          cell: (r) => CountdownCell(r.processingMinutesLeft),
        ),
        CaseColumn(
          label: 'Type',
          width: 140,
          cell: (r) => StackedCell(
            r.caseType ?? 'General case',
            secondary: r.queueName,
          ),
        ),
        CaseColumn(
          label: 'FAQ',
          width: 300,
          cell: (r) => FaqPathCell(path: r.faqPath),
        ),
        CaseColumn(
          label: 'Status',
          width: 130,
          cell: (r) => Pill(r.statusLabel, color: AppTheme.status(r.status)),
        ),
        CaseColumn(
          label: 'Urgency (minutes)',
          width: 130,
          alignRight: true,
          cell: (r) => Text(
            '${r.urgencyMinutes}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: r.isOverdue ? FontWeight.w800 : FontWeight.w500,
              color: r.isOverdue ? AppTheme.danger : AppTheme.textPrimary,
            ),
          ),
        ),
        CaseColumn(
          label: 'Owner',
          width: 130,
          cell: (r) => StackedCell(r.ownerName ?? 'Unassigned'),
        ),
      ];
}
