import 'package:flutter/material.dart';

import '../case_models.dart';
import '../theme.dart';

/// A labelled cell in a filter grid.
///
/// The label sits inside the control's border rather than above it, which is
/// what keeps a dozen filters readable in two rows instead of four.
class FilterField extends StatelessWidget {
  const FilterField({
    required this.label,
    required this.child,
    super.key,
    this.width = 230,
  });

  final String label;
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 30,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.borderStrong),
          borderRadius: BorderRadius.circular(4),
          color: AppTheme.surface,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Container(width: 1, color: AppTheme.border),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

class FilterTextInput extends StatelessWidget {
  const FilterTextInput({
    required this.controller,
    super.key,
    this.hint,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? hint;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onSubmitted: onSubmitted,
      style: const TextStyle(fontSize: 12.5),
      decoration: InputDecoration(
        hintText: hint,
        filled: false,
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      ),
    );
  }
}

class FilterDropdown<T> extends StatelessWidget {
  const FilterDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
    super.key,
    this.hint = 'All',
  });

  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T?> onChanged;
  final String hint;

  @override
  Widget build(BuildContext context) {
    // A value no longer in the list would make DropdownButton throw, which can
    // happen when a saved search names an agent who has since left.
    final safeValue = items.any((e) => e.$1 == value) ? value : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: safeValue,
          isDense: true,
          isExpanded: true,
          hint: Text(
            hint,
            style: const TextStyle(fontSize: 12.5, color: AppTheme.textTertiary),
          ),
          style: const TextStyle(fontSize: 12.5, color: AppTheme.textPrimary),
          icon: safeValue == null
              ? const Icon(Icons.expand_more_rounded, size: 16)
              : InkWell(
                  onTap: () => onChanged(null),
                  child: const Icon(Icons.close_rounded, size: 14),
                ),
          items: [
            for (final item in items)
              DropdownMenuItem(
                value: item.$1,
                child: Text(item.$2, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// A filter that opens a picker rather than holding a value inline.
class FilterButtonInput extends StatelessWidget {
  const FilterButtonInput({
    required this.label,
    required this.onTap,
    super.key,
    this.icon,
    this.onClear,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: AppTheme.textTertiary),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
            if (onClear != null)
              InkWell(
                onTap: onClear,
                child: const Icon(Icons.close_rounded, size: 14),
              ),
          ],
        ),
      ),
    );
  }
}

/// Drills down the FAQ taxonomy one level at a time.
///
/// Levels appear as the agent commits to the one before, so the control shows
/// only the choices that can still apply.
class FaqPicker extends StatelessWidget {
  const FaqPicker({
    required this.tree,
    required this.selectedId,
    required this.onChanged,
    super.key,
  });

  final FaqTree? tree;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = tree;
    if (t == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Loading taxonomy',
            style: TextStyle(fontSize: 12.5, color: AppTheme.textTertiary),
          ),
        ),
      );
    }

    // Ancestors of the selection, so each level can show its own dropdown.
    final chain = <String?>[];
    var node = t.byId(selectedId);
    while (node != null) {
      chain.insert(0, node.id);
      node = t.byId(node.parentId);
    }

    final levels = <Widget>[];
    String? parent;
    for (var depth = 0; depth <= chain.length; depth++) {
      // Captured per iteration: the callbacks below outlive the loop, and a
      // shared variable would leave every level pointing at the last parent.
      final levelParent = parent;
      final options = t.childrenOf(levelParent).toList();
      if (options.isEmpty) break;

      final current = depth < chain.length ? chain[depth] : null;
      levels.add(
        Expanded(
          child: FilterDropdown<String>(
            value: current,
            hint: depth == 0 ? 'Business' : 'Select',
            items: [for (final o in options) (o.id, o.name)],
            // Clearing a level falls back to its parent rather than to nothing,
            // so narrowing too far does not throw away the whole path.
            onChanged: (v) => onChanged(v ?? levelParent),
          ),
        ),
      );
      parent = current;
      if (current == null) break;
    }

    return Row(children: levels);
  }
}

class SavedSearchChip extends StatelessWidget {
  const SavedSearchChip({
    required this.label,
    required this.onTap,
    required this.onRemove,
    super.key,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        height: 24,
        padding: const EdgeInsets.only(left: 9, right: 4),
        decoration: BoxDecoration(
          color: AppTheme.primarySoft,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: AppTheme.primary.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryDim,
              ),
            ),
            const SizedBox(width: 3),
            InkWell(
              onTap: onRemove,
              child: const Icon(
                Icons.close_rounded,
                size: 12,
                color: AppTheme.primaryDim,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Horizontal tab strip with a count badge per tab, as used by My Case and
/// My Message.
class CountedTabs extends StatelessWidget {
  const CountedTabs({
    required this.tabs,
    required this.selectedIndex,
    required this.onSelect,
    super.key,
  });

  /// Label, count, and whether the count should read as a warning.
  final List<(String label, int count, bool alert)> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            _Tab(
              label: tabs[i].$1,
              count: tabs[i].$2,
              alert: tabs[i].$3,
              selected: i == selectedIndex,
              onTap: () => onSelect(i),
            ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.count,
    required this.alert,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool alert;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final countColor = alert && count > 0
        ? AppTheme.danger
        : selected
            ? Colors.white
            : AppTheme.textTertiary;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primary : AppTheme.surface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: selected ? AppTheme.primary : AppTheme.border,
            ),
          ),
          child: Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppTheme.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 1,
                height: 12,
                color: selected
                    ? Colors.white.withValues(alpha: 0.4)
                    : AppTheme.border,
              ),
              const SizedBox(width: 8),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: countColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
