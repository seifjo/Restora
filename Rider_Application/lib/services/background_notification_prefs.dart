/// SharedPreferences keys used by the background notification isolate.
library;

class BackgroundNotificationPrefs {
  static const shouldRun = 'bg_should_run';
  static const supabaseUrl = 'bg_supabase_url';
  static const supabaseAnonKey = 'bg_supabase_anon_key';
  static const recipientId = 'bg_recipient_id';
  static const recipientType = 'bg_recipient_type';
  static const seenIds = 'bg_seen_notification_ids';
  static const seenOrderIds = 'bg_seen_ready_order_ids';
  static const appMode = 'bg_app_mode';
}
