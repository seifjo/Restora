import 'package:flutter/material.dart';

/// Dense, light back-office palette. Deliberately close to the Support Center
/// so an agent moving between the two consoles keeps their bearings.
class BocTheme {
  static const primary = Color(0xFF1F6FEB);
  static const primarySoft = Color(0xFFE8F0FE);
  static const chrome = Color(0xFF16202C);
  static const chromeAlt = Color(0xFF1F2B3A);
  static const canvas = Color(0xFFF4F6F8);
  static const surface = Colors.white;
  static const border = Color(0xFFDDE3EA);
  static const text = Color(0xFF1B2530);
  static const muted = Color(0xFF6A7784);
  static const success = Color(0xFF17864B);
  static const warning = Color(0xFFB26A00);
  static const danger = Color(0xFFC4342B);

  static Color statusColor(String? status) {
    switch ((status ?? '').toLowerCase()) {
      case 'approved':
      case 'active':
      case 'delivered':
      case 'completed':
        return success;
      case 'pending':
      case 'pending_verification':
      case 'preparing':
      case 'ready':
      case 'on_the_way':
        return warning;
      case 'rejected':
      case 'blocked':
      case 'suspended':
      case 'cancelled':
      case 'disabled':
        return danger;
      default:
        return muted;
    }
  }

  static ThemeData build() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: canvas,
      colorScheme: base.colorScheme.copyWith(
        primary: primary,
        surface: surface,
        error: danger,
      ),
      dividerColor: border,
      textTheme: base.textTheme.apply(
        bodyColor: text,
        displayColor: text,
      ),
      cardTheme: const CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: border),
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        hintStyle: const TextStyle(color: muted, fontSize: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: primary, width: 1.4),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: const BorderSide(color: border),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: chrome,
        contentTextStyle: TextStyle(color: Colors.white),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
