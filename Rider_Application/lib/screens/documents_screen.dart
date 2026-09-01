import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'package:restora_rider/services/rider_document_service.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/utils/app_errors.dart';

final _dateFormat = DateFormat('d MMM yyyy');

/// Checklist of the documents a rider must hand in, with the back office's
/// decision on each one.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final _service = RiderDocumentService();

  Map<String, RiderDocument> _documents = {};
  bool _loading = true;
  String? _error;
  String? _uploadingKind;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final riderId = RiderSession.instance.riderId;
    if (riderId == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in first.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final docs = await _service.current(riderId);
      if (!mounted) return;
      setState(() {
        _documents = docs;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyAppError(e);
      });
    }
  }

  Future<void> _start(RiderDocumentKind kind) async {
    final riderId = RiderSession.instance.riderId;
    if (riderId == null) return;

    final source = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                kind.label,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(ctx, true),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, false),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null) return;

    XFile? file;
    try {
      file = await _service.pick(fromCamera: source);
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyAppError(e), error: true);
      return;
    }
    if (file == null) return;

    // A licence is worthless to the reviewer without its number and expiry.
    String? number;
    DateTime? expires;
    if (kind == RiderDocumentKind.drivingLicence) {
      final details = await _askLicenceDetails();
      if (details == null) return;
      number = details.number;
      expires = details.expires;
    }

    setState(() => _uploadingKind = kind.value);
    try {
      await _service.upload(
        riderId: riderId,
        kind: kind,
        file: file,
        documentNumber: number,
        expiresOn: expires,
      );
      if (!mounted) return;
      _toast('${kind.label} sent for review');
      await _load();
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyAppError(e), error: true);
    } finally {
      if (mounted) setState(() => _uploadingKind = null);
    }
  }

  Future<_LicenceDetails?> _askLicenceDetails() async {
    final numberCtrl = TextEditingController();
    DateTime? expires;

    final result = await showDialog<_LicenceDetails>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) => AlertDialog(
          title: const Text('Licence details'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: numberCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Licence number',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: expires ??
                        DateTime.now().add(const Duration(days: 365)),
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365 * 20)),
                  );
                  if (picked != null) setInner(() => expires = picked);
                },
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  expires == null
                      ? 'Expiry date'
                      : _dateFormat.format(expires!),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                ctx,
                _LicenceDetails(
                  number: numberCtrl.text.trim().isEmpty
                      ? null
                      : numberCtrl.text.trim(),
                  expires: expires,
                ),
              ),
              child: const Text('Upload'),
            ),
          ],
        ),
      ),
    );
    numberCtrl.dispose();
    return result;
  }

  void _toast(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red.shade700 : null,
        duration: Duration(seconds: error ? 6 : 3),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My documents'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _summaryCard(),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (final kind in RiderDocumentKind.values) ...[
                    _documentCard(kind),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }

  Widget _summaryCard() {
    final total = RiderDocumentKind.values.length;
    final approved =
        _documents.values.where((d) => d.isApproved).length;
    final pending = _documents.values.where((d) => d.isPending).length;
    final rejected = _documents.values.where((d) => d.isRejected).length;

    final String headline;
    if (rejected > 0) {
      headline = 'Some documents need to be sent again.';
    } else if (pending > 0) {
      headline = 'We are checking your documents.';
    } else if (approved >= total - 1) {
      headline = 'Your documents are approved.';
    } else {
      headline = 'Upload your documents to get verified.';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Verification',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(headline, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(label: Text('$approved approved')),
                if (pending > 0) Chip(label: Text('$pending in review')),
                if (rejected > 0)
                  Chip(
                    label: Text('$rejected rejected'),
                    backgroundColor: Colors.red.shade900,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _documentCard(RiderDocumentKind kind) {
    final doc = _documents[kind.value];
    final uploading = _uploadingKind == kind.value;

    final (Color color, String label, IconData icon) = switch (doc?.status) {
      'approved' => (Colors.greenAccent, 'Approved', Icons.verified_outlined),
      'pending' => (Colors.amberAccent, 'In review', Icons.hourglass_top),
      'rejected' => (Colors.redAccent, 'Rejected', Icons.error_outline),
      _ => (Colors.white38, 'Not uploaded', Icons.upload_file_outlined),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    kind.label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              kind.hint,
              style: const TextStyle(color: Colors.white54, fontSize: 12.5),
            ),
            if (doc != null) ...[
              const SizedBox(height: 10),
              if (doc.documentNumber != null)
                _detailLine('Number', doc.documentNumber!),
              if (doc.expiresOn != null)
                _detailLine('Expires', _dateFormat.format(doc.expiresOn!)),
              if (doc.createdAt != null)
                _detailLine('Sent', _dateFormat.format(doc.createdAt!)),
              if (doc.isRejected && doc.reviewNotes != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    doc.reviewNotes!,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: doc != null && doc.isApproved
                  ? OutlinedButton.icon(
                      onPressed: uploading ? null : () => _start(kind),
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Replace'),
                    )
                  : FilledButton.icon(
                      onPressed: uploading ? null : () => _start(kind),
                      icon: uploading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.upload, size: 18),
                      label: Text(
                        uploading
                            ? 'Uploading…'
                            : doc == null
                                ? 'Upload'
                                : 'Send again',
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 12.5))),
        ],
      ),
    );
  }
}

class _LicenceDetails {
  _LicenceDetails({this.number, this.expires});
  final String? number;
  final DateTime? expires;
}
