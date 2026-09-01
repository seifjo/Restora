import 'package:flutter/material.dart';

import '../theme.dart';

/// One open tab in the workspace.
///
/// The child is built once, when the tab is opened, and then kept alive by the
/// [WorkspaceTabView]. That is the point of the whole mechanism: an agent can
/// leave a half-filled search, take a case, and come back to the search exactly
/// as they left it.
class WorkspaceTab {
  WorkspaceTab({
    required this.id,
    required this.title,
    required this.child,
    this.closable = true,
    this.subtitle,
  });

  final String id;
  final String title;
  final String? subtitle;
  final Widget child;
  final bool closable;
}

class WorkspaceTabsController extends ChangeNotifier {
  final List<WorkspaceTab> _tabs = [];
  String? _activeId;

  List<WorkspaceTab> get tabs => List.unmodifiable(_tabs);
  String? get activeId => _activeId;

  int get activeIndex {
    final i = _tabs.indexWhere((t) => t.id == _activeId);
    return i < 0 ? 0 : i;
  }

  WorkspaceTab? get active {
    if (_tabs.isEmpty) return null;
    return _tabs[activeIndex];
  }

  bool has(String id) => _tabs.any((t) => t.id == id);

  /// Opens a tab, or brings it forward if it is already open. Reopening never
  /// rebuilds the child, so returning to a case keeps its scroll position.
  void open(WorkspaceTab tab) {
    if (has(tab.id)) {
      _activeId = tab.id;
    } else {
      _tabs.add(tab);
      _activeId = tab.id;
    }
    notifyListeners();
  }

  void activate(String id) {
    if (!has(id)) return;
    _activeId = id;
    notifyListeners();
  }

  void close(String id) {
    final index = _tabs.indexWhere((t) => t.id == id);
    if (index < 0 || !_tabs[index].closable) return;

    _tabs.removeAt(index);

    // Focus the neighbour on the left, which is where the eye already is.
    if (_activeId == id) {
      if (_tabs.isEmpty) {
        _activeId = null;
      } else {
        _activeId = _tabs[(index - 1).clamp(0, _tabs.length - 1)].id;
      }
    }
    notifyListeners();
  }

  void closeAllClosable() {
    _tabs.removeWhere((t) => t.closable);
    if (!_tabs.any((t) => t.id == _activeId)) {
      _activeId = _tabs.isEmpty ? null : _tabs.first.id;
    }
    notifyListeners();
  }
}

/// The strip of open tabs, with an overflow menu and a close-others control.
class WorkspaceTabBar extends StatelessWidget {
  const WorkspaceTabBar({required this.controller, super.key});

  final WorkspaceTabsController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final tabs = controller.tabs;
        return Container(
          height: 34,
          decoration: const BoxDecoration(
            color: AppTheme.surfaceAlt,
            border: Border(bottom: BorderSide(color: AppTheme.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: tabs.length,
                  itemBuilder: (context, i) {
                    final tab = tabs[i];
                    return _TabChip(
                      tab: tab,
                      selected: tab.id == controller.activeId,
                      onTap: () => controller.activate(tab.id),
                      onClose:
                          tab.closable ? () => controller.close(tab.id) : null,
                    );
                  },
                ),
              ),
              if (tabs.length > 1) ...[
                _StripButton(
                  icon: Icons.keyboard_double_arrow_down_rounded,
                  tooltip: 'Open tabs',
                  onTap: () => _showTabMenu(context),
                ),
                _StripButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close all case tabs',
                  onTap: controller.closeAllClosable,
                ),
              ],
              const SizedBox(width: 6),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showTabMenu(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final origin = box.localToGlobal(Offset.zero);

    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        origin.dx + box.size.width - 260,
        origin.dy + box.size.height,
        16,
        0,
      ),
      items: [
        for (final tab in controller.tabs)
          PopupMenuItem(
            value: tab.id,
            height: 34,
            child: Row(
              children: [
                Icon(
                  tab.id == controller.activeId
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 14,
                  color: tab.id == controller.activeId
                      ? AppTheme.primary
                      : AppTheme.textTertiary,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(tab.title, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
      ],
    );

    if (picked != null) controller.activate(picked);
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.tab,
    required this.selected,
    required this.onTap,
    this.onClose,
  });

  final WorkspaceTab tab;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 210),
        padding: const EdgeInsets.only(left: 14, right: 8),
        decoration: BoxDecoration(
          color: selected ? AppTheme.surface : Colors.transparent,
          border: const Border(
            right: BorderSide(color: AppTheme.border),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                tab.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color:
                      selected ? AppTheme.textPrimary : AppTheme.textSecondary,
                ),
              ),
            ),
            SizedBox(width: onClose == null ? 8 : 4),
            if (onClose != null)
              InkWell(
                onTap: onClose,
                borderRadius: BorderRadius.circular(3),
                child: const Padding(
                  padding: EdgeInsets.all(3),
                  child: Icon(
                    Icons.close_rounded,
                    size: 13,
                    color: AppTheme.textTertiary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StripButton extends StatelessWidget {
  const _StripButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
          child: Icon(icon, size: 15, color: AppTheme.textTertiary),
        ),
      ),
    );
  }
}

/// Keeps every open tab alive and shows the active one.
class WorkspaceTabView extends StatelessWidget {
  const WorkspaceTabView({required this.controller, super.key});

  final WorkspaceTabsController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final tabs = controller.tabs;
        if (tabs.isEmpty) {
          return const ColoredBox(color: AppTheme.bg);
        }
        return IndexedStack(
          index: controller.activeIndex,
          sizing: StackFit.expand,
          children: [
            for (final tab in tabs)
              // Each tab keeps its own Navigator-free subtree; a KeyedSubtree
              // stops Flutter from reusing state across tabs when the list
              // order changes after a close.
              KeyedSubtree(key: ValueKey(tab.id), child: tab.child),
          ],
        );
      },
    );
  }
}
