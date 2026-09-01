/// ISIS MARKET — Application Theme
///
/// Professional dark POS theme with design tokens.
/// Optimized for restaurant operations: large touch targets,
/// high contrast, clear hierarchy.
///
/// Reference: PDF Section 31 — UI/UX Design Principles
library;

import 'package:flutter/material.dart';

/// Design tokens and theme configuration for ISIS MARKET.
abstract final class AppTheme {
  // ---------------------------------------------------------------------------
  // Color Palette
  // ---------------------------------------------------------------------------

  /// Primary brand color — rich amber/gold
  static const Color primaryColor = Color(0xFFE8A838);
  static const Color primaryDark = Color(0xFFCC8C20);
  static const Color primaryLight = Color(0xFFF5C565);

  /// Accent — teal/cyan for secondary actions
  static const Color accentColor = Color(0xFF26C6DA);
  static const Color accentDark = Color(0xFF0097A7);

  /// Background colors — dark theme
  static const Color scaffoldBg = Color(0xFF0F1117);
  static const Color surfaceBg = Color(0xFF1A1D27);
  static const Color cardBg = Color(0xFF222636);
  static const Color elevatedBg = Color(0xFF2A2E3F);
  static const Color inputBg = Color(0xFF2F3349);

  /// Text colors
  static const Color textPrimary = Color(0xFFF1F3F8);
  static const Color textSecondary = Color(0xFFB0B5C8);
  static const Color textTertiary = Color(0xFF6B7194);
  static const Color textOnPrimary = Color(0xFF1A1D27);

  /// Status colors
  static const Color success = Color(0xFF4ADE80);
  static const Color successDark = Color(0xFF16A34A);
  static const Color warning = Color(0xFFFBBF24);
  static const Color warningDark = Color(0xFFD97706);
  static const Color error = Color(0xFFEF4444);
  static const Color errorDark = Color(0xFFDC2626);
  static const Color info = Color(0xFF60A5FA);

  /// Order status colors
  static const Color statusNew = Color(0xFF60A5FA);
  static const Color statusPreparing = Color(0xFFFBBF24);
  static const Color statusReady = Color(0xFF4ADE80);
  static const Color statusCompleted = Color(0xFF6B7194);
  static const Color statusCancelled = Color(0xFFEF4444);

  /// Sync status colors
  static const Color syncPending = Color(0xFFFBBF24);
  static const Color syncSynced = Color(0xFF4ADE80);
  static const Color syncFailed = Color(0xFFEF4444);

  /// Sidebar / navigation
  static const Color sidebarBg = Color(0xFF141724);
  static const Color sidebarActive = Color(0xFF2A2E3F);
  static const Color sidebarHover = Color(0xFF1E2235);

  /// Borders
  static const Color borderColor = Color(0xFF2E3347);
  static const Color borderLight = Color(0xFF3A3F55);

  // ---------------------------------------------------------------------------
  // Spacing
  // ---------------------------------------------------------------------------
  static const double spacingXs = 4.0;
  static const double spacingSm = 8.0;
  static const double spacingMd = 16.0;
  static const double spacingLg = 24.0;
  static const double spacingXl = 32.0;
  static const double spacingXxl = 48.0;

  // ---------------------------------------------------------------------------
  // Radii
  // ---------------------------------------------------------------------------
  static const double radiusSm = 6.0;
  static const double radiusMd = 10.0;
  static const double radiusLg = 14.0;
  static const double radiusXl = 20.0;
  static const double radiusFull = 999.0;

  // ---------------------------------------------------------------------------
  // Sizes
  // ---------------------------------------------------------------------------

  /// POS product card minimum size
  static const double posCardMinWidth = 120.0;
  static const double posCardMinHeight = 100.0;

  /// Minimum touch target for POS (PDF: "large buttons")
  static const double minTouchTarget = 48.0;

  /// Sidebar width
  static const double sidebarWidth = 260.0;
  static const double sidebarCollapsedWidth = 72.0;

  // ---------------------------------------------------------------------------
  // Shadows
  // ---------------------------------------------------------------------------
  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.2),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ];

  static List<BoxShadow> get elevatedShadow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.3),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
      ];

  // ---------------------------------------------------------------------------
  // ThemeData
  // ---------------------------------------------------------------------------

  static ThemeData get darkTheme => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        fontFamily: 'Inter',

        // Color scheme
        colorScheme: const ColorScheme.dark(
          primary: primaryColor,
          onPrimary: textOnPrimary,
          secondary: accentColor,
          onSecondary: textOnPrimary,
          surface: surfaceBg,
          onSurface: textPrimary,
          error: error,
          onError: textPrimary,
        ),

        scaffoldBackgroundColor: scaffoldBg,

        // App Bar
        appBarTheme: const AppBarTheme(
          backgroundColor: surfaceBg,
          foregroundColor: textPrimary,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontFamily: 'Inter',
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
        ),

        // Cards
        cardTheme: CardThemeData(
          color: cardBg,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
            side: const BorderSide(color: borderColor, width: 1),
          ),
          margin: EdgeInsets.zero,
        ),

        // Elevated Button
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: primaryColor,
            foregroundColor: textOnPrimary,
            minimumSize: const Size(minTouchTarget, minTouchTarget),
            padding: const EdgeInsets.symmetric(
              horizontal: spacingLg,
              vertical: spacingMd,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusMd),
            ),
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),

        // Outlined Button
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: textPrimary,
            minimumSize: const Size(minTouchTarget, minTouchTarget),
            padding: const EdgeInsets.symmetric(
              horizontal: spacingLg,
              vertical: spacingMd,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusMd),
            ),
            side: const BorderSide(color: borderLight),
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),

        // Text Button
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: primaryColor,
            minimumSize: const Size(minTouchTarget, minTouchTarget),
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),

        // Input
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: inputBg,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: spacingMd,
            vertical: spacingMd,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusMd),
            borderSide: const BorderSide(color: borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusMd),
            borderSide: const BorderSide(color: borderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusMd),
            borderSide: const BorderSide(color: primaryColor, width: 2),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusMd),
            borderSide: const BorderSide(color: error),
          ),
          hintStyle: const TextStyle(color: textTertiary),
          labelStyle: const TextStyle(color: textSecondary),
        ),

        // Dialog
        dialogTheme: DialogThemeData(
          backgroundColor: cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusLg),
          ),
          titleTextStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
        ),

        // Chip
        chipTheme: ChipThemeData(
          backgroundColor: elevatedBg,
          selectedColor: primaryColor.withValues(alpha: 0.2),
          labelStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: textPrimary,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSm),
            side: const BorderSide(color: borderColor),
          ),
        ),

        // Divider
        dividerTheme: const DividerThemeData(
          color: borderColor,
          thickness: 1,
          space: 1,
        ),

        // Data Table
        dataTableTheme: DataTableThemeData(
          headingTextStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: textSecondary,
          ),
          dataTextStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w400,
            color: textPrimary,
          ),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(radiusMd),
          ),
        ),

        // Snackbar
        snackBarTheme: SnackBarThemeData(
          backgroundColor: elevatedBg,
          contentTextStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            color: textPrimary,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          behavior: SnackBarBehavior.floating,
        ),

        // Text
        textTheme: const TextTheme(
          displayLarge: TextStyle(
            fontFamily: 'Inter',
            fontSize: 32,
            fontWeight: FontWeight.w700,
            color: textPrimary,
          ),
          displayMedium: TextStyle(
            fontFamily: 'Inter',
            fontSize: 28,
            fontWeight: FontWeight.w700,
            color: textPrimary,
          ),
          displaySmall: TextStyle(
            fontFamily: 'Inter',
            fontSize: 24,
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
          headlineLarge: TextStyle(
            fontFamily: 'Inter',
            fontSize: 22,
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
          headlineMedium: TextStyle(
            fontFamily: 'Inter',
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
          headlineSmall: TextStyle(
            fontFamily: 'Inter',
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
          titleLarge: TextStyle(
            fontFamily: 'Inter',
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
          titleMedium: TextStyle(
            fontFamily: 'Inter',
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: textPrimary,
          ),
          titleSmall: TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: textPrimary,
          ),
          bodyLarge: TextStyle(
            fontFamily: 'Inter',
            fontSize: 16,
            fontWeight: FontWeight.w400,
            color: textPrimary,
          ),
          bodyMedium: TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w400,
            color: textPrimary,
          ),
          bodySmall: TextStyle(
            fontFamily: 'Inter',
            fontSize: 12,
            fontWeight: FontWeight.w400,
            color: textSecondary,
          ),
          labelLarge: TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
          labelMedium: TextStyle(
            fontFamily: 'Inter',
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: textSecondary,
          ),
          labelSmall: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: textTertiary,
            letterSpacing: 0.5,
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Reusable style extensions
// ---------------------------------------------------------------------------

/// Extension methods on [BuildContext] for quick access to theme tokens.
extension ThemeExtensions on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get colorScheme => theme.colorScheme;
  TextTheme get textTheme => theme.textTheme;
}
