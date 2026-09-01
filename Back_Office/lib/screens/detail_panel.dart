import 'package:flutter/material.dart';

import '../config.dart';
import '../theme.dart';
import '../widgets/ui.dart';

/// Records open in a right-hand panel so the list behind stays put.
Future<void> showDetailPanel({
  required BuildContext context,
  required String title,
  String? subtitle,
  required Future<Map<String, dynamic>?> Function() loader,
  required Widget Function(Map<String, dynamic> data, VoidCallback reload)
      builder,
}) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (_, _, _) => const SizedBox.shrink(),
    transitionBuilder: (context, animation, _, _) {
      final slide = Tween<Offset>(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(
        CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
      );
      return Align(
        alignment: Alignment.centerRight,
        child: SlideTransition(
          position: slide,
          child: _DetailPanel(
            title: title,
            subtitle: subtitle,
            loader: loader,
            builder: builder,
          ),
        ),
      );
    },
  );
}

class _DetailPanel extends StatefulWidget {
  const _DetailPanel({
    required this.title,
    required this.subtitle,
    required this.loader,
    required this.builder,
  });

  final String title;
  final String? subtitle;
  final Future<Map<String, dynamic>?> Function() loader;
  final Widget Function(Map<String, dynamic> data, VoidCallback reload) builder;

  @override
  State<_DetailPanel> createState() => _DetailPanelState();
}

class _DetailPanelState extends State<_DetailPanel> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.loader();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
        if (data == null) _error = 'This record no longer exists.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return Material(
      color: BocTheme.canvas,
      child: SizedBox(
        width: width < 900 ? width : (width * 0.55).clamp(560.0, 860.0),
        height: double.infinity,
        child: Column(
          children: [
            Container(
              color: BocTheme.surface,
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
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
                        if (widget.subtitle != null)
                          Text(
                            widget.subtitle!,
                            style: const TextStyle(
                              color: BocTheme.muted,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Reload',
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }
    if (_error != null || _data == null) {
      return MessageBox(
        icon: Icons.error_outline,
        title: 'Could not open this record',
        detail: _error,
        onRetry: _load,
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: widget.builder(_data!, _load),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared detail building blocks
// ---------------------------------------------------------------------------

Map<String, dynamic> asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Map<String, dynamic>> asList(Object? value) => value is List
    ? value.map((e) => Map<String, dynamic>.from(e as Map)).toList()
    : <Map<String, dynamic>>[];

DateTime? asDate(Object? value) =>
    value == null ? null : DateTime.tryParse('$value');

/// Compact table used for the nested lists inside a detail panel.
class MiniTable extends StatelessWidget {
  const MiniTable({
    super.key,
    required this.rows,
    required this.cells,
    this.emptyLabel = 'None',
    this.onTap,
  });

  final List<Map<String, dynamic>> rows;
  final List<Widget> Function(Map<String, dynamic> row) cells;
  final String emptyLabel;
  final void Function(Map<String, dynamic> row)? onTap;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Text(
        emptyLabel,
        style: const TextStyle(color: BocTheme.muted, fontSize: 12.5),
      );
    }
    return Column(
      children: [
        for (final row in rows)
          InkWell(
            onTap: onTap == null ? null : () => onTap!(row),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  for (final cell in cells(row))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: cell,
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class MiniText extends StatelessWidget {
  const MiniText(this.value, {super.key, this.bold = false, this.mono = false});

  final Object? value;
  final bool bold;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Text(
      value == null || '$value'.isEmpty ? '—' : '$value',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        fontFamily: mono ? 'monospace' : null,
      ),
    );
  }
}
