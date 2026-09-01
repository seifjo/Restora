import 'package:flutter/material.dart';

import '../boc_service.dart';
import '../models.dart';
import '../widgets/record_browser.dart';
import '../widgets/record_fields.dart';
import '../widgets/ui.dart';
import 'document_viewer.dart';

/// The review queue: every rider upload waiting for a decision, newest first.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final _browser = GlobalKey<RecordBrowserState>();
  final _search = TextEditingController();
  String? _status = 'pending';
  String? _kind;
  bool _currentOnly = true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _apply() => _browser.currentState?.reload();

  Future<void> _open(Map<String, dynamic> row) async {
    final reviewed = await showDocumentViewer(
      context,
      documentId: row['id'] as String,
      storagePath: row['storage_path'] as String,
      title: DocumentKind.labelFor(row['kind'] as String?),
      riderName: row['rider_name'] as String? ?? '',
      status: row['status'] as String? ?? 'pending',
      notes: row['review_notes'] as String?,
      reviewable: row['is_current'] == true,
    );
    if (reviewed) _browser.currentState?.reload(resetPage: false);
  }

  @override
  Widget build(BuildContext context) {
    return RecordBrowser(
      key: _browser,
      title: 'Rider documents',
      emptyMessage: 'Nothing is waiting for review.',
      loader: (offset, limit) => BocService.instance.riderDocuments(
        search: _search.text.trim().isEmpty ? null : _search.text.trim(),
        status: _status,
        kind: _kind,
        currentOnly: _currentOnly,
        offset: offset,
        limit: limit,
      ),
      filters: [
        LabeledField(
          label: 'Search',
          width: 280,
          child: TextField(
            controller: _search,
            onSubmitted: (_) => _apply(),
            decoration: InputDecoration(
              hintText: 'Rider name, phone or document number',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_forward, size: 18),
                onPressed: _apply,
              ),
            ),
          ),
        ),
        LabeledField(
          label: 'Decision',
          width: 180,
          child: OptionDropdown(
            value: _status,
            options: const {
              'pending': 'Waiting for review',
              'approved': 'Approved',
              'rejected': 'Rejected',
            },
            onChanged: (v) {
              setState(() => _status = v);
              _apply();
            },
          ),
        ),
        LabeledField(
          label: 'Document',
          width: 200,
          child: OptionDropdown(
            value: _kind,
            options: {
              for (final kind in DocumentKind.values) kind.value: kind.label,
            },
            onChanged: (v) {
              setState(() => _kind = v);
              _apply();
            },
          ),
        ),
        LabeledField(
          label: 'History',
          width: 200,
          child: SizedBox(
            height: 42,
            child: SwitchListTile.adaptive(
              value: !_currentOnly,
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Include superseded',
                style: TextStyle(fontSize: 12.5),
              ),
              onChanged: (v) {
                setState(() => _currentOnly = !v);
                _apply();
              },
            ),
          ),
        ),
      ],
      onOpen: _open,
      columns: [
        RecordColumn(
          label: 'RIDER ID',
          width: 200,
          build: (row) => IdCell(row['rider_id'] as String?, full: true),
        ),
        RecordColumn(
          label: 'RIDER',
          flex: 3,
          build: (row) => StackedCell(
            row['rider_name'] as String?,
            row['rider_phone'] as String?,
          ),
        ),
        RecordColumn(
          label: 'DOCUMENT',
          flex: 2,
          build: (row) => StackedCell(
            DocumentKind.labelFor(row['kind'] as String?),
            shortId(row['id'] as String?),
          ),
        ),
        RecordColumn(
          label: 'DOC NO.',
          width: 120,
          build: (row) => TextCell(row['document_number']),
        ),
        RecordColumn(
          label: 'DECISION',
          width: 120,
          build: (row) => Align(
            alignment: Alignment.centerLeft,
            child: StatusPill(row['status'] as String?),
          ),
        ),
        RecordColumn(
          label: 'EXPIRES',
          width: 120,
          build: (row) => DateCell(row['expires_on'], withAge: false),
        ),
        RecordColumn(
          label: 'UPLOADED',
          width: 130,
          build: (row) => DateCell(row['created_at']),
        ),
        RecordColumn(
          label: 'REVIEWED BY',
          flex: 2,
          build: (row) => StackedCell(
            row['reviewer_email'] as String?,
            row['review_notes'] as String?,
          ),
        ),
        RecordColumn(
          label: '',
          width: 100,
          build: (row) => Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => _open(row),
              child: const Text('Open'),
            ),
          ),
        ),
      ],
    );
  }
}
