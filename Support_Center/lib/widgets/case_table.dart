import 'package:flutter/material.dart';

import '../theme.dart';

/// One column of a [CaseTable].
class CaseColumn<T> {
  const CaseColumn({
    required this.label,
    required this.width,
    required this.cell,
    this.sortKey,
    this.alignRight = false,
  });

  final String label;
  final double width;
  final Widget Function(T row) cell;

  /// Set to make the header clickable. The screen owns the sort and re-queries,
  /// because a page of forty rows cannot be sorted correctly on the client.
  final String? sortKey;
  final bool alignRight;
}

/// Dense result table with a header that stays put while rows scroll under it.
///
/// Built by hand rather than with `DataTable` for one reason: these tables are
/// wider than the window, and the header has to stay visible when scrolling
/// down while still scrolling sideways with the columns. Nesting the vertical
/// list inside a single horizontal scroll view is what buys that.
class CaseTable<T> extends StatelessWidget {
  const CaseTable({
    required this.columns,
    required this.rows,
    required this.rowId,
    super.key,
    this.onRowTap,
    this.selectedIds,
    this.onSelectionChanged,
    this.sortKey,
    this.ascending = false,
    this.onSort,
    this.loading = false,
    this.emptyMessage = 'No Related Data',
    this.total,
    this.page = 1,
    this.pageSize = 40,
    this.onPageChanged,
    this.onPageSizeChanged,
    this.rowHeight = 66,
  });

  final List<CaseColumn<T>> columns;
  final List<T> rows;
  final String Function(T row) rowId;
  final void Function(T row)? onRowTap;

  /// Non-null turns on the checkbox column.
  final Set<String>? selectedIds;
  final ValueChanged<Set<String>>? onSelectionChanged;

  final String? sortKey;
  final bool ascending;
  final void Function(String key, bool ascending)? onSort;

  final bool loading;
  final String emptyMessage;

  final int? total;
  final int page;
  final int pageSize;
  final ValueChanged<int>? onPageChanged;
  final ValueChanged<int>? onPageSizeChanged;
  final double rowHeight;

  static const _checkboxWidth = 44.0;

  bool get _selectable => selectedIds != null && onSelectionChanged != null;

  double get _contentWidth =>
      columns.fold<double>(0, (sum, c) => sum + c.width) +
      (_selectable ? _checkboxWidth : 0);

  void _toggleRow(String id, bool on) {
    final next = {...selectedIds!};
    if (on) {
      next.add(id);
    } else {
      next.remove(id);
    }
    onSelectionChanged!(next);
  }

  void _toggleAll(bool on) {
    onSelectionChanged!(on ? rows.map(rowId).toSet() : <String>{});
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = _contentWidth < constraints.maxWidth
                  ? constraints.maxWidth
                  : _contentWidth;

              return Scrollbar(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        _header(),
                        Expanded(child: _body()),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (total != null) _pager(),
      ],
    );
  }

  Widget _header() {
    final allSelected =
        _selectable && rows.isNotEmpty && selectedIds!.length >= rows.length;

    return Container(
      height: 40,
      decoration: const BoxDecoration(
        color: AppTheme.surfaceAlt,
        border: Border(
          top: BorderSide(color: AppTheme.border),
          bottom: BorderSide(color: AppTheme.border),
        ),
      ),
      child: Row(
        children: [
          if (_selectable)
            SizedBox(
              width: _checkboxWidth,
              child: Checkbox(
                value: allSelected,
                onChanged: rows.isEmpty
                    ? null
                    : (v) => _toggleAll(v ?? false),
              ),
            ),
          for (final column in columns) _headerCell(column),
        ],
      ),
    );
  }

  Widget _headerCell(CaseColumn<T> column) {
    final isSorted = column.sortKey != null && column.sortKey == sortKey;

    final label = Row(
      mainAxisAlignment:
          column.alignRight ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            column.label,
            textAlign: column.alignRight ? TextAlign.right : TextAlign.left,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.textSecondary,
              height: 1.25,
            ),
          ),
        ),
        if (column.sortKey != null) ...[
          const SizedBox(width: 3),
          Icon(
            isSorted
                ? (ascending
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded)
                : Icons.unfold_more_rounded,
            size: 12,
            color: isSorted ? AppTheme.primary : AppTheme.textTertiary,
          ),
        ],
      ],
    );

    return SizedBox(
      width: column.width,
      child: column.sortKey == null || onSort == null
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Align(alignment: Alignment.center, child: label),
            )
          : InkWell(
              onTap: () => onSort!(
                column.sortKey!,
                isSorted ? !ascending : false,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Align(alignment: Alignment.center, child: label),
              ),
            ),
    );
  }

  Widget _body() {
    if (loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }

    if (rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Text(
            emptyMessage,
            style: const TextStyle(
              color: AppTheme.textTertiary,
              fontSize: 12.5,
            ),
          ),
        ),
      );
    }

    return ListView.builder(
      primary: false,
      itemCount: rows.length,
      itemExtent: rowHeight,
      itemBuilder: (context, i) {
        final row = rows[i];
        final id = rowId(row);
        final selected = _selectable && selectedIds!.contains(id);

        return _Row(
          selected: selected,
          onTap: onRowTap == null ? null : () => onRowTap!(row),
          children: [
            if (_selectable)
              SizedBox(
                width: _checkboxWidth,
                child: Checkbox(
                  value: selected,
                  onChanged: (v) => _toggleRow(id, v ?? false),
                ),
              ),
            for (final column in columns)
              SizedBox(
                width: column.width,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Align(
                    alignment: column.alignRight
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: column.cell(row),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _pager() {
    final count = total ?? 0;
    final pages = count == 0 ? 1 : ((count - 1) ~/ pageSize) + 1;

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          Text(
            '$count total',
            style: const TextStyle(
              fontSize: 12,
              color: AppTheme.textTertiary,
            ),
          ),
          const Spacer(),
          _PagerButton(
            icon: Icons.chevron_left_rounded,
            onTap: page > 1 && onPageChanged != null
                ? () => onPageChanged!(page - 1)
                : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              '$page / $pages',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          _PagerButton(
            icon: Icons.chevron_right_rounded,
            onTap: page < pages && onPageChanged != null
                ? () => onPageChanged!(page + 1)
                : null,
          ),
          const SizedBox(width: 12),
          if (onPageSizeChanged != null)
            SizedBox(
              height: 30,
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: pageSize,
                  isDense: true,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textPrimary,
                  ),
                  items: const [20, 40, 80, 120]
                      .map(
                        (n) => DropdownMenuItem(
                          value: n,
                          child: Text('$n per page'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) onPageSizeChanged!(v);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatefulWidget {
  const _Row({
    required this.children,
    required this.selected,
    this.onTap,
  });

  final List<Widget> children;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.selected
        ? AppTheme.primarySoft
        : _hover
            ? AppTheme.surfaceAlt
            : AppTheme.surface;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: widget.onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            border: const Border(bottom: BorderSide(color: AppTheme.border)),
          ),
          child: Row(children: widget.children),
        ),
      ),
    );
  }
}

class _PagerButton extends StatelessWidget {
  const _PagerButton({required this.icon, this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.border),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Icon(
          icon,
          size: 16,
          color: enabled ? AppTheme.textSecondary : AppTheme.textTertiary,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small cell helpers shared by the case screens
// ---------------------------------------------------------------------------

/// Case reference, rendered as the link-looking primary identifier.
class CaseRefCell extends StatelessWidget {
  const CaseRefCell(this.reference, {super.key});

  final String reference;

  @override
  Widget build(BuildContext context) {
    return Text(
      reference,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: AppTheme.primaryDim,
      ),
    );
  }
}

/// Two-line plain cell: a value with an optional muted line underneath.
class StackedCell extends StatelessWidget {
  const StackedCell(this.primary, {super.key, this.secondary});

  final String primary;
  final String? secondary;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          primary.isEmpty ? '--' : primary,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12.5, height: 1.3),
        ),
        if (secondary != null && secondary!.isNotEmpty)
          Text(
            secondary!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppTheme.textTertiary,
            ),
          ),
      ],
    );
  }
}

/// The FAQ breadcrumb cell: one muted line per level of the taxonomy.
class FaqPathCell extends StatelessWidget {
  const FaqPathCell({required this.path, super.key, this.header});

  final List<String> path;

  /// Business line shown above the path, as in "Restora - Customer".
  final String? header;

  @override
  Widget build(BuildContext context) {
    if (path.isEmpty && header == null) {
      return const Text(
        'Not classified',
        style: TextStyle(fontSize: 12, color: AppTheme.textTertiary),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (header != null)
          Text(
            header!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppTheme.textTertiary,
            ),
          ),
        if (path.isNotEmpty)
          Text.rich(
            TextSpan(
              children: [
                for (var i = 0; i < path.length; i++) ...[
                  if (i > 0)
                    const TextSpan(
                      text: '  >  ',
                      style: TextStyle(color: AppTheme.textTertiary),
                    ),
                  TextSpan(
                    text: path[i],
                    style: TextStyle(
                      fontWeight:
                          i == path.length - 1 ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ],
              ],
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, height: 1.35),
          ),
      ],
    );
  }
}

/// Remaining minutes, coloured by how close the deadline is.
class CountdownCell extends StatelessWidget {
  const CountdownCell(this.minutes, {super.key});

  final int? minutes;

  @override
  Widget build(BuildContext context) {
    if (minutes == null) {
      return const Text(
        '--',
        style: TextStyle(fontSize: 12.5, color: AppTheme.textTertiary),
      );
    }

    final overdue = minutes! < 0;
    return Text(
      overdue ? 'Overdue ${minutes!.abs()}m' : '${minutes}m',
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: overdue ? FontWeight.w700 : FontWeight.w500,
        color: AppTheme.countdown(minutes),
      ),
    );
  }
}

/// A small pill, used for status and tags.
class Pill extends StatelessWidget {
  const Pill(this.label, {required this.color, super.key});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
