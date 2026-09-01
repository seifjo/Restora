/// Floating in-app notifications.
///
/// Replaces the stock full-width grey SnackBar: those sit flush against the
/// bottom edge, carry no meaning, and look identical whether an action worked
/// or failed. These float above the content, are rounded, and lead with an icon
/// coloured by outcome so the result is readable at a glance.
library;

import 'package:flutter/material.dart';
import 'package:restora_customer/config.dart';

enum AppToastKind { success, error, info }

class AppToast {
  const AppToast._();

  static void success(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction}) =>
      _show(context, message, AppToastKind.success, actionLabel, onAction);

  static void error(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction}) =>
      _show(context, message, AppToastKind.error, actionLabel, onAction);

  static void info(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction}) =>
      _show(context, message, AppToastKind.info, actionLabel, onAction);

  static void _show(
    BuildContext context,
    String message,
    AppToastKind kind,
    String? actionLabel,
    VoidCallback? onAction,
  ) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    // A queued backlog of toasts would keep stale messages on screen long
    // after the action they describe.
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1E1B2E),
        elevation: 8,
        duration: Duration(seconds: kind == AppToastKind.error ? 4 : 2),
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        content: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: _accent(kind).withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(_icon(kind), color: _accent(kind), size: 17),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
        action: actionLabel == null
            ? null
            : SnackBarAction(
                label: actionLabel,
                textColor: _accent(kind),
                onPressed: onAction ?? () {},
              ),
      ),
    );
  }

  static Color _accent(AppToastKind kind) {
    switch (kind) {
      case AppToastKind.success:
        return const Color(0xFF34D399);
      case AppToastKind.error:
        return const Color(0xFFF87171);
      case AppToastKind.info:
        return kPrimaryColor;
    }
  }

  static IconData _icon(AppToastKind kind) {
    switch (kind) {
      case AppToastKind.success:
        return Icons.check_rounded;
      case AppToastKind.error:
        return Icons.error_outline_rounded;
      case AppToastKind.info:
        return Icons.info_outline_rounded;
    }
  }
}
