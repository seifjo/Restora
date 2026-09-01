import 'dart:async';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/intl.dart';

final _dateFormat = DateFormat('d MMM yyyy');
final _dateTimeFormat = DateFormat('d MMM yyyy, HH:mm');
final _moneyFormat = NumberFormat('#,##0.00');

String get supabaseUrl => dotenv.env['SUPABASE_URL'] ?? '';
String get supabaseAnonKey => dotenv.env['SUPABASE_ANON_KEY'] ?? '';
String get appName => dotenv.env['APP_NAME'] ?? 'Restora Back Office';

bool get isSupabaseConfigured =>
    supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

String formatDate(DateTime? value) =>
    value == null ? '—' : _dateFormat.format(value.toLocal());

String formatDateTime(DateTime? value) =>
    value == null ? '—' : _dateTimeFormat.format(value.toLocal());

String formatMoney(num? value) =>
    value == null ? '—' : _moneyFormat.format(value);

String timeAgo(DateTime? value) {
  if (value == null) return '—';
  final diff = DateTime.now().difference(value.toLocal());
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 30) return '${diff.inDays}d ago';
  return formatDate(value);
}

Future<T> withTimeout<T>(Future<T> future, {int seconds = 25}) {
  return future.timeout(
    Duration(seconds: seconds),
    onTimeout: () => throw TimeoutException('Request timed out'),
  );
}

const kOfflineMessage =
    'No internet connection. Check your network and try again.';

bool isOfflineError(Object error) {
  if (error is TimeoutException) return true;
  final text = error.toString().toLowerCase();
  return text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('clientexception') ||
      text.contains('connection refused') ||
      text.contains('connection closed') ||
      text.contains('network is unreachable') ||
      text.contains('xmlhttprequest');
}

String friendlyError(Object error) {
  if (isOfflineError(error)) return kOfflineMessage;

  var text = error.toString();
  final match = RegExp(r'message:\s*([^,]+)').firstMatch(text);
  if (match != null) text = match.group(1)!.trim();
  text = text.replaceFirst(
    RegExp(r'^(PostgrestException|AuthException|StorageException)\D*'),
    '',
  );

  final lower = text.toLowerCase();
  if (lower.contains('invalid login credentials')) {
    return 'Wrong email or password.';
  }
  if (lower.contains('back office access required')) {
    return 'This account has no back-office access. Ask an admin to add you as '
        'a platform admin or support agent.';
  }
  if (lower.contains('supervisors and admins')) {
    return 'Only supervisors and admins may review documents.';
  }
  if (lower.contains('function') && lower.contains('does not exist')) {
    return 'Back-office backend is not installed. Apply migration 048.';
  }
  if (lower.contains('jwt') || lower.contains('token is expired')) {
    return 'Your session expired. Please sign in again.';
  }

  final cleaned = text.trim();
  if (cleaned.isEmpty) return 'Something went wrong. Please try again.';
  return cleaned.endsWith('.') ? cleaned : '$cleaned.';
}
