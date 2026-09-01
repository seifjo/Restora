import 'package:flutter/material.dart';

/// Light, dense, desktop-first call-centre palette.
///
/// Agents read these screens for a full shift, so the working area is white
/// with hairline separators and small type: the aim is to fit a lot of rows on
/// screen without the heavy card shadows of a consumer app. The chrome (top bar
/// and rail) is dark so the eye treats it as a frame rather than content.
class AppTheme {
  const AppTheme._();

  /// Page background behind the white panels.
  static const bg = Color(0xFFEFF1F4);
  static const surface = Color(0xFFFFFFFF);

  /// Filter strips, table headers and other inset areas.
  static const surfaceAlt = Color(0xFFF5F6F8);
  static const border = Color(0xFFE2E5EA);
  static const borderStrong = Color(0xFFCBD1D9);

  static const primary = Color(0xFF00B14F);
  static const primaryDim = Color(0xFF00913F);
  static const primarySoft = Color(0xFFE6F7ED);

  /// Top bar and navigation rail.
  static const chrome = Color(0xFF1F2126);
  static const chromeAlt = Color(0xFF2A2D34);
  static const chromeText = Color(0xFFE8EAEE);
  static const chromeTextDim = Color(0xFF9CA3AF);

  static const textPrimary = Color(0xFF1F2937);
  static const textSecondary = Color(0xFF5B6472);
  static const textTertiary = Color(0xFF9098A5);

  static const danger = Color(0xFFDC2626);
  static const warning = Color(0xFFD97706);
  static const success = Color(0xFF15803D);
  static const info = Color(0xFF2563EB);

  /// Colour for a conversation / ticket priority.
  static Color priority(String value) => switch (value) {
        'urgent' => danger,
        'high' => warning,
        'medium' => info,
        _ => textTertiary,
      };

  /// Colour for a conversation status.
  static Color status(String value) => switch (value) {
        'new' => info,
        'waiting' => warning,
        'active' => primary,
        'pending' => const Color(0xFF7C3AED),
        'resolved' => success,
        'closed' => textTertiary,
        _ => textSecondary,
      };

  /// Colour for agent presence.
  static Color presence(String value) => switch (value) {
        'online' => primary,
        'busy' => danger,
        'away' => warning,
        _ => textTertiary,
      };

  /// Remaining-minutes colour: overdue, close to the deadline, or comfortable.
  static Color countdown(int? minutes) {
    if (minutes == null) return textTertiary;
    if (minutes < 0) return danger;
    if (minutes <= 15) return warning;
    return textPrimary;
  }

  static ThemeData build() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: base.colorScheme.copyWith(
        primary: primary,
        surface: surface,
        error: danger,
      ),
      canvasColor: bg,
      dividerColor: border,
      dividerTheme: const DividerThemeData(
        color: border,
        thickness: 1,
        space: 1,
      ),
      textTheme: base.textTheme
          .apply(
            bodyColor: textPrimary,
            displayColor: textPrimary,
            fontFamily: 'Segoe UI',
          )
          .copyWith(
            bodyMedium: const TextStyle(fontSize: 13, color: textPrimary),
            bodySmall: const TextStyle(fontSize: 12, color: textSecondary),
          ),
      cardTheme: const CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          side: BorderSide(color: border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        hintStyle: const TextStyle(color: textTertiary, fontSize: 12.5),
        labelStyle: const TextStyle(color: textSecondary, fontSize: 12.5),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: primary, width: 1.3),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: danger, width: 1.3),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, 32),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          minimumSize: const Size(64, 32),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          side: const BorderSide(color: borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryDim,
          minimumSize: const Size(48, 30),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : Colors.transparent,
        ),
        side: const BorderSide(color: borderStrong, width: 1.3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
        visualDensity: VisualDensity.compact,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : borderStrong,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: surface,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          side: BorderSide(color: border),
        ),
        textStyle: TextStyle(fontSize: 13, color: textPrimary),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: chrome,
        contentTextStyle: TextStyle(color: chromeText, fontSize: 13),
        behavior: SnackBarBehavior.floating,
      ),
      tooltipTheme: const TooltipThemeData(
        decoration: BoxDecoration(
          color: chrome,
          borderRadius: BorderRadius.all(Radius.circular(4)),
        ),
        textStyle: TextStyle(color: chromeText, fontSize: 12),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: surface,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(8),
        radius: const Radius.circular(4),
        thumbColor: WidgetStatePropertyAll(borderStrong.withValues(alpha: 0.9)),
      ),
    );
  }
}
