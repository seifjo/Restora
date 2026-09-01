import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// Small coloured pill used for status, priority and requester type.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.dense = false,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 6 : 9,
        vertical: dense ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 10 : 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: dense ? 10 : 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled section used throughout the context panel.
class PanelSection extends StatelessWidget {
  const PanelSection({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
  });

  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title.toUpperCase(),
                style: const TextStyle(
                  color: AppTheme.textTertiary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
        const SizedBox(height: 10),
        ...children,
        const SizedBox(height: 22),
      ],
    );
  }
}

/// Puts [value] on the clipboard and confirms it.
void copyValue(BuildContext context, String value, {String? label}) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return;
  Clipboard.setData(ClipboardData(text: trimmed));
  showToast(context, '${label ?? 'Value'} copied');
}

/// Key/value row for the context panel.
///
/// Anything an agent might paste elsewhere — an ID, phone, email, order
/// number — is copyable: hover reveals a copy button and clicking the row
/// copies the value.
class InfoRow extends StatefulWidget {
  const InfoRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.emphasize = false,
    this.copyable = true,
    this.copyText,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool emphasize;
  final bool copyable;

  /// What to put on the clipboard when it differs from what is shown, so a
  /// value displayed in shortened form still copies in full.
  final String? copyText;

  @override
  State<InfoRow> createState() => _InfoRowState();
}

class _InfoRowState extends State<InfoRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final hasValue = widget.value.trim().isNotEmpty;
    final canCopy = widget.copyable && hasValue;
    final clipboardText = widget.copyText ?? widget.value;

    final row = Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              widget.label,
              style: const TextStyle(
                color: AppTheme.textTertiary,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              hasValue ? widget.value : '—',
              style: TextStyle(
                color: widget.valueColor ?? AppTheme.textPrimary,
                fontSize: 12.5,
                fontWeight:
                    widget.emphasize ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (canCopy)
            Opacity(
              opacity: _hovered ? 1 : 0,
              child: IconButton(
                tooltip: 'Copy ${widget.label.toLowerCase()}',
                onPressed: () =>
                    copyValue(context, clipboardText, label: widget.label),
                icon: const Icon(Icons.copy_rounded, size: 13),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: 24,
                  minHeight: 20,
                ),
                color: AppTheme.textTertiary,
              ),
            ),
        ],
      ),
    );

    if (!canCopy) return row;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: row,
    );
  }
}

/// A compact copyable chip, for IDs and references shown outside InfoRows.
class CopyChip extends StatelessWidget {
  const CopyChip({
    super.key,
    required this.value,
    this.label,
    this.icon = Icons.copy_rounded,
    this.mono = true,
  });

  final String value;
  final String? label;
  final IconData icon;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    if (value.trim().isEmpty) return const SizedBox.shrink();

    return Tooltip(
      message: 'Copy ${label ?? value}',
      child: InkWell(
        onTap: () => copyValue(context, value, label: label ?? 'Value'),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: AppTheme.surfaceAlt,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: mono ? 'monospace' : null,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(icon, size: 11, color: AppTheme.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Presence dot for an agent.
class PresenceDot extends StatelessWidget {
  const PresenceDot({super.key, required this.presence, this.size = 9});

  final String presence;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.presence(presence),
        shape: BoxShape.circle,
      ),
    );
  }
}

/// Loading / empty / error placeholder.
class StateView extends StatelessWidget {
  const StateView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.isError = false,
  });

  const StateView.loading({super.key, String message = 'Loading…'})
      : icon = Icons.hourglass_empty_rounded,
        title = message,
        message = null,
        actionLabel = null,
        onAction = null,
        isError = false;

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final accent = isError ? AppTheme.danger : AppTheme.textTertiary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: accent),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.textTertiary,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Thin vertical divider between workspace panels.
class PanelDivider extends StatelessWidget {
  const PanelDivider({super.key});

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: AppTheme.border, child: SizedBox(width: 1));
}

void showToast(BuildContext context, String message, {bool isError = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: isError ? AppTheme.danger : AppTheme.chrome,
      duration: Duration(seconds: isError ? 5 : 3),
    ),
  );
}
