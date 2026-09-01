/// ISIS MARKET — Environment Configuration
///
/// Loads configuration from .env file.
/// NEVER hardcode credentials — use environment variables.
library;

import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Provides typed access to environment configuration values.
class AppConfig {
  const AppConfig._();

  // ---------------------------------------------------------------------------
  // Supabase
  // ---------------------------------------------------------------------------

  static String get supabaseUrl =>
      dotenv.env['SUPABASE_URL'] ?? 'https://your-project.supabase.co';

  static String get supabaseAnonKey =>
      dotenv.env['SUPABASE_ANON_KEY'] ?? '';

  // ---------------------------------------------------------------------------
  // Application
  // ---------------------------------------------------------------------------

  static String get appName =>
      dotenv.env['APP_NAME'] ?? 'Restora';

  static String get appVersion =>
      dotenv.env['APP_VERSION'] ?? '1.0.0';

  static String get defaultCurrency =>
      dotenv.env['DEFAULT_CURRENCY'] ?? 'USD';

  static String get defaultLocale =>
      dotenv.env['DEFAULT_LOCALE'] ?? 'en';

  // ---------------------------------------------------------------------------
  // Backup
  // ---------------------------------------------------------------------------

  static int get backupRetentionDays =>
      int.tryParse(dotenv.env['BACKUP_RETENTION_DAYS'] ?? '30') ?? 30;

  static int get maxLocalBackups =>
      int.tryParse(dotenv.env['MAX_LOCAL_BACKUPS'] ?? '50') ?? 50;

  // ---------------------------------------------------------------------------
  // Sync
  // ---------------------------------------------------------------------------

  static int get syncRetryMaxAttempts =>
      int.tryParse(dotenv.env['SYNC_RETRY_MAX_ATTEMPTS'] ?? '10') ?? 10;

  static int get syncInitialRetryDelayMs =>
      int.tryParse(dotenv.env['SYNC_INITIAL_RETRY_DELAY_MS'] ?? '1000') ?? 1000;

  static int get syncMaxRetryDelayMs =>
      int.tryParse(dotenv.env['SYNC_MAX_RETRY_DELAY_MS'] ?? '300000') ?? 300000;

  // ---------------------------------------------------------------------------
  // Shift
  // ---------------------------------------------------------------------------

  static double get shiftVarianceThreshold =>
      double.tryParse(dotenv.env['SHIFT_VARIANCE_THRESHOLD'] ?? '5.0') ?? 5.0;

  static double get maxCashierDiscountPercent =>
      double.tryParse(dotenv.env['MAX_CASHIER_DISCOUNT_PERCENT'] ?? '10.0') ?? 10.0;

  // ---------------------------------------------------------------------------
  // Validation
  // ---------------------------------------------------------------------------

  /// Returns true if the Supabase URL and key are configured (not placeholder).
  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty &&
      !supabaseUrl.contains('your-project') &&
      supabaseAnonKey.isNotEmpty;
}
