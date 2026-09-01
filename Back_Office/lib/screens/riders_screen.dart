import 'package:flutter/material.dart';

import '../boc_service.dart';
import '../theme.dart';
import '../widgets/record_browser.dart';
import '../widgets/record_fields.dart';
import '../widgets/ui.dart';
import 'record_details.dart';

class RidersScreen extends StatefulWidget {
  const RidersScreen({super.key});

  @override
  State<RidersScreen> createState() => _RidersScreenState();
}

class _RidersScreenState extends State<RidersScreen> {
  final _browser = GlobalKey<RecordBrowserState>();
  final _search = TextEditingController();
  String? _status;
  String? _documents;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _apply() => _browser.currentState?.reload();

  @override
  Widget build(BuildContext context) {
    return RecordBrowser(
      key: _browser,
      title: 'Riders',
      emptyMessage: 'No rider matches these filters.',
      loader: (offset, limit) => BocService.instance.riders(
        search: _search.text.trim().isEmpty ? null : _search.text.trim(),
        status: _status,
        documentStatus: _documents,
        offset: offset,
        limit: limit,
      ),
      filters: [
        LabeledField(
          label: 'Search',
          width: 300,
          child: TextField(
            controller: _search,
            onSubmitted: (_) => _apply(),
            decoration: InputDecoration(
              hintText: 'Name, phone or Rider ID',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_forward, size: 18),
                onPressed: _apply,
              ),
            ),
          ),
        ),
        LabeledField(
          label: 'Account',
          width: 180,
          child: OptionDropdown(
            value: _status,
            options: const {
              'ACTIVE': 'Active',
              'UNASSIGNED': 'Unassigned',
              'DISABLED': 'Disabled',
            },
            onChanged: (v) {
              setState(() => _status = v);
              _apply();
            },
          ),
        ),
        LabeledField(
          label: 'Documents',
          width: 200,
          child: OptionDropdown(
            value: _documents,
            anyLabel: 'Any',
            options: const {
              'none': 'Nothing uploaded',
              'pending': 'Waiting for review',
              'approved': 'Fully approved',
              'rejected': 'Has a rejection',
            },
            onChanged: (v) {
              setState(() => _documents = v);
              _apply();
            },
          ),
        ),
      ],
      onOpen: (row) => openRider(
        context,
        row['id'] as String,
        row['name'] as String? ?? 'Rider',
      ),
      columns: [
        RecordColumn(
          label: 'RIDER ID',
          width: 200,
          build: (row) => IdCell(row['id'] as String?, full: true),
        ),
        RecordColumn(
          label: 'RIDER',
          flex: 3,
          build: (row) => StackedCell(
            row['name'] as String?,
            row['phone'] as String?,
          ),
        ),
        RecordColumn(
          label: 'MERCHANT',
          flex: 2,
          build: (row) => StackedCell(
            row['restaurant_name'] as String?,
            shortId(row['restaurant_id'] as String?),
          ),
        ),
        RecordColumn(
          label: 'ACCOUNT',
          width: 120,
          build: (row) => Align(
            alignment: Alignment.centerLeft,
            child: StatusPill(row['status'] as String?),
          ),
        ),
        RecordColumn(
          label: 'PRESENCE',
          width: 100,
          build: (row) => Align(
            alignment: Alignment.centerLeft,
            child: row['is_online'] == true
                ? const StatusPill('online', color: BocTheme.success)
                : const StatusPill('offline', color: BocTheme.muted),
          ),
        ),
        RecordColumn(
          label: 'DOCUMENTS',
          width: 170,
          build: (row) => _DocumentSummary(row: row),
        ),
        RecordColumn(
          label: 'DELIVERED',
          width: 100,
          build: (row) => TextCell(row['delivered_orders'], bold: true),
        ),
        RecordColumn(
          label: 'JOINED',
          width: 130,
          build: (row) => DateCell(row['created_at']),
        ),
      ],
    );
  }
}

/// Compresses the document counts into one glanceable verdict.
class _DocumentSummary extends StatelessWidget {
  const _DocumentSummary({required this.row});

  final Map<String, dynamic> row;

  int _n(String key) => (row[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final total = _n('documents_total');
    if (total == 0) {
      return const Align(
        alignment: Alignment.centerLeft,
        child: StatusPill('none', color: BocTheme.muted),
      );
    }
    final pending = _n('documents_pending');
    final rejected = _n('documents_rejected');
    final approved = _n('documents_approved');

    final String label;
    final Color color;
    if (pending > 0) {
      label = '$pending to review';
      color = BocTheme.warning;
    } else if (rejected > 0) {
      label = '$rejected rejected';
      color = BocTheme.danger;
    } else {
      label = '$approved approved';
      color = BocTheme.success;
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: StatusPill(label, color: color),
    );
  }
}
