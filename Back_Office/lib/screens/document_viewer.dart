import 'package:flutter/material.dart';

import '../boc_service.dart';
import '../config.dart';
import '../theme.dart';
import '../widgets/ui.dart';

/// Opens a rider document with an approve/reject decision beside it.
/// Returns true when the document was reviewed, so callers can refresh.
Future<bool> showDocumentViewer(
  BuildContext context, {
  required String documentId,
  required String storagePath,
  required String title,
  required String riderName,
  required String status,
  String? notes,
  bool reviewable = true,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _DocumentViewer(
      documentId: documentId,
      storagePath: storagePath,
      title: title,
      riderName: riderName,
      status: status,
      notes: notes,
      reviewable: reviewable,
    ),
  );
  return result == true;
}

class _DocumentViewer extends StatefulWidget {
  const _DocumentViewer({
    required this.documentId,
    required this.storagePath,
    required this.title,
    required this.riderName,
    required this.status,
    required this.notes,
    required this.reviewable,
  });

  final String documentId;
  final String storagePath;
  final String title;
  final String riderName;
  final String status;
  final String? notes;
  final bool reviewable;

  @override
  State<_DocumentViewer> createState() => _DocumentViewerState();
}

class _DocumentViewerState extends State<_DocumentViewer> {
  final _notes = TextEditingController();
  String? _url;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  bool get _canReview =>
      widget.reviewable &&
      (BocService.instance.identity?.canReviewDocuments ?? false);

  @override
  void initState() {
    super.initState();
    _notes.text = widget.notes ?? '';
    _loadUrl();
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadUrl() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final url = await BocService.instance.documentUrl(widget.storagePath);
      if (!mounted) return;
      setState(() {
        _url = url;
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

  Future<void> _review(String decision) async {
    if (_busy) return;
    final notes = _notes.text.trim();
    if (decision == 'rejected' && notes.isEmpty) {
      showToast(context, 'Give the rider a reason before rejecting.',
          error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await BocService.instance.reviewDocument(
        widget.documentId,
        decision,
        notes: notes.isEmpty ? null : notes,
      );
      if (!mounted) return;
      showToast(
        context,
        decision == 'approved' ? 'Document approved.' : 'Document rejected.',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showToast(context, friendlyError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPdf = widget.storagePath.toLowerCase().endsWith('.pdf');
    return Dialog(
      insetPadding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (widget.riderName.isNotEmpty)
                          Text(
                            widget.riderName,
                            style: const TextStyle(
                              color: BocTheme.muted,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  StatusPill(widget.status),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Container(
                color: const Color(0xFF20272F),
                width: double.infinity,
                child: _preview(isPdf),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _notes,
                    enabled: _canReview && !_busy,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Review note (required to reject)',
                      hintText: 'Blurred photo, expired licence, name mismatch…',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (!_canReview)
                        Expanded(
                          child: Text(
                            widget.reviewable
                                ? 'Only supervisors and platform admins can '
                                    'approve or reject documents.'
                                : 'This upload has been superseded and is kept '
                                    'for the record only.',
                            style: const TextStyle(
                              color: BocTheme.muted,
                              fontSize: 12,
                            ),
                          ),
                        )
                      else
                        const Spacer(),
                      if (_canReview) ...[
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _review('rejected'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: BocTheme.danger,
                            side: BorderSide(
                              color: BocTheme.danger.withValues(alpha: 0.5),
                            ),
                          ),
                          icon: const Icon(Icons.close, size: 18),
                          label: const Text('Reject'),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          onPressed: _busy ? null : () => _review('approved'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: BocTheme.success,
                          ),
                          icon: const Icon(Icons.check, size: 18),
                          label: const Text('Approve'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _preview(bool isPdf) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
      );
    }
    if (_error != null || _url == null) {
      return MessageBox(
        icon: Icons.image_not_supported_outlined,
        title: 'Could not open the file',
        detail: _error,
        onRetry: _loadUrl,
      );
    }
    if (isPdf) {
      // Browsers cannot render a PDF inside a canvas, so hand it the link.
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.picture_as_pdf, size: 48, color: Colors.white70),
            const SizedBox(height: 12),
            const Text(
              'PDF document',
              style: TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 12),
            SelectableText(
              _url!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
      );
    }
    return InteractiveViewer(
      maxScale: 5,
      child: Center(
        child: Image.network(
          _url!,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const MessageBox(
            icon: Icons.broken_image_outlined,
            title: 'The file could not be displayed',
          ),
        ),
      ),
    );
  }
}
