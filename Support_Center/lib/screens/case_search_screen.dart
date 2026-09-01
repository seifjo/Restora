import 'package:flutter/material.dart';

import '../case_models.dart';
import '../config.dart';
import '../models.dart';
import '../support_service.dart';
import '../theme.dart';
import '../widgets/case_table.dart';
import '../widgets/common.dart';
import '../widgets/filter_bar.dart';
import 'workspace_dialogs.dart';

/// Search across every case the agent is allowed to see.
///
/// The filters are deliberately wide: agents arrive here from a phone call with
/// one fragment of information, an order reference or a number, and need to find
/// the case from it.
class CaseSearchScreen extends StatefulWidget {
  const CaseSearchScreen({
    required this.boot,
    required this.onOpenCase,
    super.key,
  });

  final SupportBootstrap boot;
  final void Function(CaseRow row) onOpenCase;

  @override
  State<CaseSearchScreen> createState() => _CaseSearchScreenState();
}

class _CaseSearchScreenState extends State<CaseSearchScreen> {
  final _search = TextEditingController();
  final _phone = TextEditingController();
  final _caseRef = TextEditingController();
  final _orderRef = TextEditingController();
  final _email = TextEditingController();
  final _tag = TextEditingController();

  String? _status;
  String? _requesterType;
  String? _ownerAgentId;
  String? _queueId;
  String? _priority;
  String? _faqNodeId;
  String? _restaurantId;
  String? _assignment;
  int? _tier;
  String _sort = 'created_desc';
  DateTimeRange? _created;
  DateTimeRange? _updated;

  bool _breachedOnly = false;
  bool _callbackOnly = false;
  bool _unreadOnly = false;
  bool _unclassifiedOnly = false;

  FaqTree? _faq;
  List<SavedSearch> _saved = const [];
  List<(String, String)> _restaurants = const [];

  CasePage _page = CasePage.empty;
  bool _loading = true;
  String? _error;
  int _pageIndex = 1;
  int _pageSize = 40;
  Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _loadReference();
    _query();
  }

  @override
  void dispose() {
    _search.dispose();
    _phone.dispose();
    _caseRef.dispose();
    _orderRef.dispose();
    _email.dispose();
    _tag.dispose();
    super.dispose();
  }

  Future<void> _loadReference() async {
    try {
      final faq = await SupportService.instance.faqTree();
      final saved = await SupportService.instance.savedSearches();
      final restaurants = await SupportService.instance.caseRestaurants();
      if (!mounted) return;
      setState(() {
        _faq = faq;
        _saved = saved;
        _restaurants = restaurants;
      });
    } catch (_) {
      // The screen still works without the taxonomy or saved searches.
    }
  }

  Future<void> _query({bool keepPage = false}) async {
    if (!keepPage) _pageIndex = 1;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await SupportService.instance.searchCases(
        search: _text(_search),
        faqNodeId: _faqNodeId,
        status: _status,
        requesterType: _requesterType,
        ownerAgentId: _ownerAgentId,
        queueId: _queueId,
        priority: _priority,
        tier: _tier,
        phone: _text(_phone),
        caseReference: _text(_caseRef),
        orderReference: _text(_orderRef),
        from: _created?.start,
        to: _created?.end,
        restaurantId: _restaurantId,
        assignment: _assignment,
        email: _text(_email),
        tag: _text(_tag),
        breachedOnly: _breachedOnly,
        callbackOnly: _callbackOnly,
        unreadOnly: _unreadOnly,
        unclassifiedOnly: _unclassifiedOnly,
        updatedFrom: _updated?.start,
        updatedTo: _updated?.end,
        sort: _sort,
        limit: _pageSize,
        offset: (_pageIndex - 1) * _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _page = page;
        _loading = false;
        _selected = {};
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  String? _text(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  void _reset() {
    setState(() {
      _search.clear();
      _phone.clear();
      _caseRef.clear();
      _orderRef.clear();
      _email.clear();
      _tag.clear();
      _status = null;
      _requesterType = null;
      _ownerAgentId = null;
      _queueId = null;
      _priority = null;
      _faqNodeId = null;
      _restaurantId = null;
      _assignment = null;
      _tier = null;
      _sort = 'created_desc';
      _created = null;
      _updated = null;
      _breachedOnly = false;
      _callbackOnly = false;
      _unreadOnly = false;
      _unclassifiedOnly = false;
    });
    _query();
  }

  Map<String, dynamic> get _filters => {
        'search': _text(_search),
        'faq_node_id': _faqNodeId,
        'status': _status,
        'requester_type': _requesterType,
        'owner_agent_id': _ownerAgentId,
        'queue_id': _queueId,
        'priority': _priority,
        'tier': _tier,
        'phone': _text(_phone),
        'case_reference': _text(_caseRef),
        'order_reference': _text(_orderRef),
        'email': _text(_email),
        'tag': _text(_tag),
        'restaurant_id': _restaurantId,
        'assignment': _assignment,
        'breached_only': _breachedOnly,
        'callback_only': _callbackOnly,
        'unread_only': _unreadOnly,
        'unclassified_only': _unclassifiedOnly,
        'sort': _sort,
      };

  void _applyFilters(Map<String, dynamic> f) {
    setState(() {
      _search.text = f['search']?.toString() ?? '';
      _phone.text = f['phone']?.toString() ?? '';
      _caseRef.text = f['case_reference']?.toString() ?? '';
      _orderRef.text = f['order_reference']?.toString() ?? '';
      _email.text = f['email']?.toString() ?? '';
      _tag.text = f['tag']?.toString() ?? '';
      _faqNodeId = f['faq_node_id']?.toString();
      _status = f['status']?.toString();
      _requesterType = f['requester_type']?.toString();
      _ownerAgentId = f['owner_agent_id']?.toString();
      _queueId = f['queue_id']?.toString();
      _priority = f['priority']?.toString();
      _tier = f['tier'] is int ? f['tier'] as int : null;
      _restaurantId = f['restaurant_id']?.toString();
      _assignment = f['assignment']?.toString();
      _breachedOnly = f['breached_only'] == true;
      _callbackOnly = f['callback_only'] == true;
      _unreadOnly = f['unread_only'] == true;
      _unclassifiedOnly = f['unclassified_only'] == true;
      _sort = f['sort']?.toString() ?? 'created_desc';
      // A saved search stores the shape of the query, not a fixed window of
      // time, so date ranges are deliberately left out.
      _created = null;
      _updated = null;
    });
    _query();
  }

  Future<void> _saveCurrentSearch() async {
    final name = await promptForText(
      context,
      title: 'Save as a common search term',
      hint: 'Name this search, for example Late delivery today',
      confirmLabel: 'Save',
    );
    if (name == null || name.trim().isEmpty) return;

    try {
      await SupportService.instance.saveSearch(name.trim(), _filters);
      final saved = await SupportService.instance.savedSearches();
      if (!mounted) return;
      setState(() => _saved = saved);
      showToast(context, 'Search saved');
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _deleteSearch(SavedSearch s) async {
    try {
      await SupportService.instance.deleteSearch(s.id);
      if (!mounted) return;
      setState(() => _saved = _saved.where((e) => e.id != s.id).toList());
    } catch (e) {
      if (mounted) showToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _pickRange({required bool created}) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDateRange: created ? _created : _updated,
    );
    if (picked == null) return;

    // Include the whole of the last day, which is what an agent means when
    // they pick today as the end of a range.
    final range = DateTimeRange(
      start: picked.start,
      end: DateTime(
        picked.end.year,
        picked.end.month,
        picked.end.day,
        23,
        59,
        59,
      ),
    );

    setState(() {
      if (created) {
        _created = range;
      } else {
        _updated = range;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _filterCard(),
        _resultHeader(),
        Expanded(
          child: ColoredBox(
            color: AppTheme.surface,
            child: _error != null
                ? StateView(
                    icon: Icons.cloud_off_rounded,
                    title: 'Search failed',
                    message: _error,
                    actionLabel: 'Try again',
                    onAction: _query,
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
                      _query(keepPage: true);
                    },
                    onPageSizeChanged: (n) {
                      setState(() {
                        _pageSize = n;
                        _pageIndex = 1;
                      });
                      _query();
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _filterCard() {
    final agents = widget.boot.agents;

    return Container(
      color: AppTheme.surface,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              FilterField(
                label: 'Question',
                child: FilterTextInput(
                  controller: _search,
                  hint: 'Name, phone, reference',
                  onSubmitted: (_) => _query(),
                ),
              ),
              FilterField(
                label: 'FAQ',
                width: 420,
                child: FaqPicker(
                  tree: _faq,
                  selectedId: _faqNodeId,
                  onChanged: (id) => setState(() => _faqNodeId = id),
                ),
              ),
              FilterField(
                label: 'Type',
                child: FilterDropdown<String>(
                  value: _requesterType,
                  hint: 'All',
                  items: const [
                    ('customer', 'Customer'),
                    ('rider', 'Courier'),
                    ('merchant', 'Merchant'),
                  ],
                  onChanged: (v) => setState(() => _requesterType = v),
                ),
              ),
              FilterField(
                label: 'Status',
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
                  onChanged: (v) => setState(() => _status = v),
                ),
              ),
              FilterField(
                label: 'Owner',
                child: FilterDropdown<String>(
                  value: _ownerAgentId,
                  hint: 'All',
                  items: [
                    for (final a in agents) (a.id, a.name),
                  ],
                  onChanged: (v) => setState(() => _ownerAgentId = v),
                ),
              ),
              FilterField(
                label: 'Queue',
                child: FilterDropdown<String>(
                  value: _queueId,
                  hint: 'All',
                  items: [
                    for (final q in widget.boot.queues) (q.id, q.name),
                  ],
                  onChanged: (v) => setState(() => _queueId = v),
                ),
              ),
              FilterField(
                label: 'Priority',
                child: FilterDropdown<String>(
                  value: _priority,
                  hint: 'All',
                  items: const [
                    ('urgent', 'Urgent'),
                    ('high', 'High'),
                    ('medium', 'Medium'),
                    ('low', 'Low'),
                  ],
                  onChanged: (v) => setState(() => _priority = v),
                ),
              ),
              FilterField(
                label: 'Phone Number',
                child: FilterTextInput(
                  controller: _phone,
                  hint: 'Any part of it',
                  onSubmitted: (_) => _query(),
                ),
              ),
              FilterField(
                label: 'Case ID',
                child: FilterTextInput(
                  controller: _caseRef,
                  hint: 'CNV-1024',
                  onSubmitted: (_) => _query(),
                ),
              ),
              FilterField(
                label: 'Order ID',
                child: FilterTextInput(
                  controller: _orderRef,
                  hint: '12-digit reference',
                  onSubmitted: (_) => _query(),
                ),
              ),
              FilterField(
                label: 'Email',
                child: FilterTextInput(
                  controller: _email,
                  hint: 'Customer or merchant email',
                  onSubmitted: (_) => _query(),
                ),
              ),
              FilterField(
                label: 'Merchant',
                child: FilterDropdown<String>(
                  value: _restaurantId,
                  hint: 'All',
                  items: _restaurants,
                  onChanged: (v) => setState(() => _restaurantId = v),
                ),
              ),
              FilterField(
                label: 'Assignment',
                child: FilterDropdown<String>(
                  value: _assignment,
                  hint: 'Anyone',
                  items: const [
                    ('mine', 'Assigned to me'),
                    ('assigned', 'Assigned to someone'),
                    ('unassigned', 'Unassigned'),
                  ],
                  onChanged: (v) => setState(() => _assignment = v),
                ),
              ),
              FilterField(
                label: 'Tier',
                child: FilterDropdown<int>(
                  value: _tier,
                  hint: 'All',
                  items: const [
                    (1, 'Tier 1'),
                    (2, 'Tier 2'),
                    (3, 'Tier 3'),
                  ],
                  onChanged: (v) => setState(() => _tier = v),
                ),
              ),
              FilterField(
                label: 'My tag',
                child: FilterTextInput(
                  controller: _tag,
                  hint: 'Exact tag',
                  onSubmitted: (_) => _query(),
                ),
              ),
              FilterField(
                label: 'Sort by',
                child: FilterDropdown<String>(
                  value: _sort,
                  hint: 'Newest first',
                  items: const [
                    ('created_desc', 'Newest first'),
                    ('created_asc', 'Oldest first'),
                    ('updated_desc', 'Recently updated'),
                    ('urgency_desc', 'Most urgent'),
                    ('callback_asc', 'Callback due soonest'),
                  ],
                  onChanged: (v) =>
                      setState(() => _sort = v ?? 'created_desc'),
                ),
              ),
              FilterField(
                label: 'Created Time',
                width: 260,
                child: FilterButtonInput(
                  label: _created == null
                      ? 'Any time'
                      : '${formatDate(_created!.start)} to '
                          '${formatDate(_created!.end)}',
                  icon: Icons.calendar_today_rounded,
                  onTap: () => _pickRange(created: true),
                  onClear: _created == null
                      ? null
                      : () => setState(() => _created = null),
                ),
              ),
              FilterField(
                label: 'Last Updated',
                width: 260,
                child: FilterButtonInput(
                  label: _updated == null
                      ? 'Any time'
                      : '${formatDate(_updated!.start)} to '
                          '${formatDate(_updated!.end)}',
                  icon: Icons.update_rounded,
                  onTap: () => _pickRange(created: false),
                  onClear: _updated == null
                      ? null
                      : () => setState(() => _updated = null),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Switches rather than dropdowns: each is a single question an agent
          // either wants applied or does not.
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _Toggle(
                label: 'Overdue only',
                value: _breachedOnly,
                onChanged: (v) => setState(() => _breachedOnly = v),
              ),
              _Toggle(
                label: 'Has callback',
                value: _callbackOnly,
                onChanged: (v) => setState(() => _callbackOnly = v),
              ),
              _Toggle(
                label: 'Unread replies',
                value: _unreadOnly,
                onChanged: (v) => setState(() => _unreadOnly = v),
              ),
              _Toggle(
                label: 'Not classified',
                value: _unclassifiedOnly,
                onChanged: (v) => setState(() => _unclassifiedOnly = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton(
                onPressed: () => _query(),
                child: const Text('Query'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: _reset, child: const Text('Reset')),
              const SizedBox(width: 14),
              TextButton.icon(
                onPressed: _saveCurrentSearch,
                icon: const Icon(Icons.bookmark_add_outlined, size: 15),
                label: const Text('Save as a common search term'),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final s in _saved)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: SavedSearchChip(
                            label: s.name,
                            onTap: () => _applyFilters(s.filters),
                            onRemove: () => _deleteSearch(s),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _resultHeader() {
    return Container(
      color: AppTheme.bg,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          Text(
            'There are ${_page.total} results in total'
            '${_selected.isEmpty ? '' : ', ${_selected.length} selected'}',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 12),
          const Icon(
            Icons.info_outline_rounded,
            size: 14,
            color: AppTheme.warning,
          ),
          const SizedBox(width: 5),
          const Expanded(
            child: Text(
              'Every search is recorded. Look up cases for work reasons only.',
              style: TextStyle(fontSize: 12, color: AppTheme.warning),
            ),
          ),
        ],
      ),
    );
  }

  List<CaseColumn<CaseRow>> _columns() => [
        CaseColumn(
          label: 'Case ID',
          width: 120,
          cell: (r) => CaseRefCell(r.reference),
        ),
        CaseColumn(
          label: 'Type',
          width: 150,
          cell: (r) => StackedCell(
            r.caseType ?? 'General case',
            secondary: r.queueName,
          ),
        ),
        CaseColumn(
          label: 'Status',
          width: 130,
          cell: (r) => Pill(r.statusLabel, color: AppTheme.status(r.status)),
        ),
        CaseColumn(
          label: 'Owner',
          width: 130,
          cell: (r) => StackedCell(r.ownerName ?? 'Unassigned'),
        ),
        CaseColumn(
          label: 'Inquiry from',
          width: 150,
          cell: (r) => StackedCell(
            r.requesterName ?? r.requesterLabel,
            secondary: r.requesterPhone,
          ),
        ),
        CaseColumn(
          label: 'Merchant',
          width: 140,
          cell: (r) => StackedCell(r.restaurantName ?? '--'),
        ),
        CaseColumn(
          label: 'Order',
          width: 130,
          cell: (r) => StackedCell(
            r.orderReference ?? '--',
            secondary: r.orderStatus,
          ),
        ),
        CaseColumn(
          label: 'FAQ',
          width: 330,
          cell: (r) => FaqPathCell(
            path: r.faqPath,
            header: r.restaurantName == null
                ? r.requesterLabel
                : '${r.restaurantName} - ${r.requesterLabel}',
          ),
        ),
        CaseColumn(
          label: 'Callback remaining time',
          width: 150,
          sortKey: 'callback',
          cell: (r) => CountdownCell(r.callbackMinutesLeft),
        ),
        CaseColumn(
          label: 'Estimated closing time',
          width: 160,
          cell: (r) => StackedCell(
            r.slaResolutionDueAt == null
                ? '--'
                : formatDateTime(r.slaResolutionDueAt!),
          ),
        ),
        CaseColumn(
          label: 'Created',
          width: 140,
          cell: (r) => StackedCell(
            r.createdAt == null ? '--' : formatDateTime(r.createdAt!),
          ),
        ),
      ];
}

/// A yes/no filter, styled as a selectable chip rather than a switch so a row
/// of them stays compact.
class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(4),
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: value ? AppTheme.primarySoft : AppTheme.surface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: value ? AppTheme.primary : AppTheme.borderStrong,
          ),
        ),
        child: Row(
          children: [
            Icon(
              value
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 15,
              color: value ? AppTheme.primary : AppTheme.textTertiary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: value ? FontWeight.w700 : FontWeight.w500,
                color: value ? AppTheme.primaryDim : AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
