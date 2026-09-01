import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:restora_rider/services/order_report_service.dart';
import 'package:restora_rider/utils/app_errors.dart';

/// Lets the rider file a report against this delivery and see the reports
/// they already filed, together with how support responded.
class OrderReportCard extends StatefulWidget {
  const OrderReportCard({
    super.key,
    required this.orderId,
    required this.orderNumber,
    required this.riderId,
  });

  final String orderId;
  final String orderNumber;
  final String riderId;

  @override
  State<OrderReportCard> createState() => _OrderReportCardState();
}

class _OrderReportCardState extends State<OrderReportCard> {
  final _service = OrderReportService();

  List<OrderReport> _reports = const [];
  bool _loading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final reports = await _service.list(
        riderId: widget.riderId,
        orderId: widget.orderId,
      );
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _fileReport() async {
    if (_submitting) return;

    final draft = await showModalBottomSheet<_ReportDraft>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ReportSheet(orderNumber: widget.orderNumber),
    );
    if (draft == null || !mounted) return;

    setState(() => _submitting = true);

    // Attaching coordinates helps support verify address problems, but a
    // location failure must not block the report.
    double? lat;
    double? lng;
    if (draft.attachLocation) {
      try {
        final position = await Geolocator.getCurrentPosition();
        lat = position.latitude;
        lng = position.longitude;
      } catch (_) {
        lat = null;
        lng = null;
      }
    }

    try {
      await _service.submit(
        orderId: widget.orderId,
        riderId: widget.riderId,
        category: draft.category.key,
        description: draft.description,
        severity: draft.severity,
        latitude: lat,
        longitude: lng,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Report sent to support and the restaurant.'),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyAppError(e))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.report_problem_outlined,
                    color: Colors.redAccent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Report a problem',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
                if (_reports.isNotEmpty)
                  Text(
                    '${_reports.length}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).hintColor,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Filed reports stay attached to this delivery so support can see '
              'exactly what happened.',
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).hintColor,
                height: 1.4,
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (_reports.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final report in _reports) _ReportTile(report: report),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _submitting ? null : _fileReport,
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_rounded, size: 18),
              label: Text(
                _reports.isEmpty ? 'Report a problem' : 'Add another report',
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                foregroundColor: Colors.redAccent,
                side: const BorderSide(color: Colors.redAccent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportTile extends StatelessWidget {
  const _ReportTile({required this.report});

  final OrderReport report;

  @override
  Widget build(BuildContext context) {
    final color = switch (report.status) {
      'resolved' => Colors.green,
      'dismissed' => Theme.of(context).hintColor,
      'acknowledged' => Colors.lightBlueAccent,
      _ => Colors.orange,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF151C24),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  report.categoryLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  report.statusLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            report.description,
            style: const TextStyle(fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 6),
          Text(
            '${report.severity.toUpperCase()} · '
            '${DateFormat('d MMM, HH:mm').format(report.createdAt.toLocal())}',
            style: TextStyle(
              fontSize: 10.5,
              color: Theme.of(context).hintColor,
            ),
          ),
          if (report.resolutionNote != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.support_agent_rounded, size: 14, color: color),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      report.resolutionNote!,
                      style: const TextStyle(fontSize: 12, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReportDraft {
  const _ReportDraft({
    required this.category,
    required this.severity,
    required this.description,
    required this.attachLocation,
  });

  final ReportCategory category;
  final String severity;
  final String description;
  final bool attachLocation;
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.orderNumber});

  final String orderNumber;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _description = TextEditingController();
  ReportCategory? _category;
  String _severity = 'normal';
  bool _attachLocation = true;
  String? _error;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  void _pick(ReportCategory category) {
    setState(() {
      _category = category;
      // Start from the category's suggested severity; the rider can override.
      _severity = category.defaultSeverity;
      _error = null;
    });
  }

  void _submit() {
    final category = _category;
    if (category == null) {
      setState(() => _error = 'Choose what went wrong.');
      return;
    }
    final description = _description.text.trim();
    if (description.length < 5) {
      setState(() => _error = 'Describe the problem in a few words.');
      return;
    }
    Navigator.pop(
      context,
      _ReportDraft(
        category: category,
        severity: _severity,
        description: description,
        attachLocation: _attachLocation,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 22,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Report a problem · #${widget.orderNumber}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final category in ReportCategory.all)
                  ChoiceChip(
                    label: Text(category.label),
                    selected: _category?.key == category.key,
                    onSelected: (_) => _pick(category),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'How urgent is it?',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: [
                for (final level in kReportSeverities)
                  ButtonSegment(
                    value: level,
                    label: Text(
                      level[0].toUpperCase() + level.substring(1),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
              ],
              selected: {_severity},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _severity = s.first),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _description,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: 'What happened?',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 6),
            CheckboxListTile(
              value: _attachLocation,
              onChanged: (v) => setState(() => _attachLocation = v ?? false),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text(
                'Attach my current location',
                style: TextStyle(fontSize: 13),
              ),
              subtitle: const Text(
                'Helps support check address problems',
                style: TextStyle(fontSize: 11.5),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              child: const Text('Send report'),
            ),
          ],
        ),
      ),
    );
  }
}
