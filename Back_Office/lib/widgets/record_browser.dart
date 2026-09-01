import 'package:flutter/material.dart';

import '../config.dart';
import '../models.dart';
import '../theme.dart';
import 'ui.dart';

class RecordColumn {
  const RecordColumn({
    required this.label,
    required this.build,
    this.width = 140,
    this.flex = 0,
  });

  final String label;
  final Widget Function(Map<String, dynamic> row) build;

  /// Fixed width, or a flex weight when [flex] is greater than zero.
  final double width;
  final int flex;
}

typedef RecordLoader = Future<RecordPage> Function(int offset, int limit);

/// The shape every back-office section takes: a filter strip, a dense table,
/// and a pager. Sections supply the filters, the columns and the loader.
class RecordBrowser extends StatefulWidget {
  const RecordBrowser({
    super.key,
    required this.title,
    required this.columns,
    required this.loader,
    this.filters = const [],
    this.onOpen,
    this.emptyMessage = 'Nothing matches these filters yet.',
    this.pageSize = 50,
  });

  final String title;
  final List<RecordColumn> columns;
  final RecordLoader loader;
  final List<Widget> filters;
  final void Function(Map<String, dynamic> row)? onOpen;
  final String emptyMessage;
  final int pageSize;

  @override
  State<RecordBrowser> createState() => RecordBrowserState();
}

class RecordBrowserState extends State<RecordBrowser> {
  RecordPage _page = RecordPage.empty;
  int _offset = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Sections call this after a filter changes; a new filter always means
  /// starting again from the first page.
  void reload({bool resetPage = true}) {
    if (resetPage) _offset = 0;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.loader(_offset, widget.pageSize);
      if (!mounted) return;
      setState(() {
        _page = page;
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

  void _step(int delta) {
    final next = _offset + delta * widget.pageSize;
    if (next < 0 || next >= _page.total) return;
    setState(() => _offset = next);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(),
        if (widget.filters.isNotEmpty) _filterStrip(),
        const Divider(height: 1),
        Expanded(child: _body()),
        const Divider(height: 1),
        _pager(),
      ],
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      child: Row(
        children: [
          Text(
            widget.title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 12),
          if (!_loading && _error == null)
            Text(
              '${_page.total} record${_page.total == 1 ? '' : 's'}',
              style: const TextStyle(color: BocTheme.muted, fontSize: 12.5),
            ),
          const Spacer(),
          OutlinedButton.icon(
            onPressed: _loading ? null : () => reload(resetPage: false),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Refresh'),
          ),
        ],
      ),
    );
  }

  Widget _filterStrip() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: widget.filters,
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }
    if (_error != null) {
      return MessageBox(
        icon: Icons.cloud_off,
        title: 'Could not load records',
        detail: _error,
        onRetry: () => reload(resetPage: false),
      );
    }
    if (_page.rows.isEmpty) {
      return MessageBox(
        icon: Icons.inbox_outlined,
        title: 'No results',
        detail: widget.emptyMessage,
      );
    }

    return Column(
      children: [
        _row(
          cells: widget.columns
              .map((c) => Text(
                    c.label,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: BocTheme.muted,
                    ),
                  ))
              .toList(),
          background: const Color(0xFFF8FAFB),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: _page.rows.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final row = _page.rows[index];
              final cells =
                  widget.columns.map((c) => c.build(row)).toList(growable: false);
              final content = _row(cells: cells);
              if (widget.onOpen == null) return content;
              return InkWell(
                onTap: () => widget.onOpen!(row),
                child: content,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _row({required List<Widget> cells, Color? background}) {
    return Container(
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < cells.length; i++)
            if (widget.columns[i].flex > 0)
              Expanded(
                flex: widget.columns[i].flex,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: cells[i],
                ),
              )
            else
              SizedBox(
                width: widget.columns[i].width,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: cells[i],
                ),
              ),
        ],
      ),
    );
  }

  Widget _pager() {
    final from = _page.total == 0 ? 0 : _offset + 1;
    final to = (_offset + _page.rows.length);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Row(
        children: [
          Text(
            _page.total == 0 ? '—' : 'Showing $from–$to of ${_page.total}',
            style: const TextStyle(color: BocTheme.muted, fontSize: 12.5),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Previous page',
            onPressed: _offset == 0 || _loading ? null : () => _step(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: to >= _page.total || _loading ? null : () => _step(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Cell helpers
// ---------------------------------------------------------------------------

class TextCell extends StatelessWidget {
  const TextCell(this.value, {super.key, this.bold = false, this.mono = false});

  final Object? value;
  final bool bold;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final text = value == null || '$value'.isEmpty ? '—' : '$value';
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        fontFamily: mono ? 'monospace' : null,
      ),
    );
  }
}

/// Two lines in one column: the thing, then a quieter detail under it.
class StackedCell extends StatelessWidget {
  const StackedCell(this.top, this.bottom, {super.key});

  final String? top;
  final String? bottom;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          (top == null || top!.isEmpty) ? '—' : top!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        if (bottom != null && bottom!.isNotEmpty)
          Text(
            bottom!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: BocTheme.muted),
          ),
      ],
    );
  }
}

class DateCell extends StatelessWidget {
  const DateCell(this.value, {super.key, this.withAge = true});

  final Object? value;

  /// Off for future-facing dates such as an expiry, where "3d ago" is nonsense.
  final bool withAge;

  @override
  Widget build(BuildContext context) {
    final parsed = value == null ? null : DateTime.tryParse('$value');
    if (!withAge) return TextCell(formatDate(parsed));
    return StackedCell(formatDate(parsed), timeAgo(parsed));
  }
}
