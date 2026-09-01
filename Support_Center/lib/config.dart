import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/intl.dart';

final _dateFormat = DateFormat('d MMM yyyy');
final _dateTimeFormat = DateFormat('d MMM yyyy, HH:mm');

/// Dates are always shown in the agent's own timezone.
String formatDate(DateTime value) => _dateFormat.format(value.toLocal());
String formatDateTime(DateTime value) =>
    _dateTimeFormat.format(value.toLocal());

String get supabaseUrl => dotenv.env['SUPABASE_URL'] ?? '';
String get supabaseAnonKey => dotenv.env['SUPABASE_ANON_KEY'] ?? '';
String get appName => dotenv.env['APP_NAME'] ?? 'Support Center';

/// Where the Back-Office Console is hosted. Empty hides the launcher.
/// On web, the hostname is taken from the current page so localhost links
/// work when Support Center and BOC run on the same machine.
String get backOfficeUrl {
  final raw = dotenv.env['BOC_URL'] ?? '';
  if (raw.isEmpty) return '';
  if (!kIsWeb) return raw;
  try {
    final configured = Uri.parse(raw);
    final host = Uri.base.host;
    if (host.isNotEmpty) {
      return configured.replace(host: host).toString();
    }
  } catch (_) {}
  return raw;
}

bool get isSupabaseConfigured =>
    supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

/// Fail fast instead of leaving an agent staring at a spinner.
Future<T> withTimeout<T>(Future<T> future, {int seconds = 20}) {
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

/// Turns Postgres/PostgREST noise into something an agent can act on.
String friendlyError(Object error) {
  if (isOfflineError(error)) return kOfflineMessage;

  var text = error.toString();

  // PostgrestException surfaces our RAISE EXCEPTION text in `message`.
  final match = RegExp(r'message:\s*([^,]+)').firstMatch(text);
  if (match != null) {
    text = match.group(1)!.trim();
  }
  text = text.replaceFirst(RegExp(r'^(PostgrestException|AuthException)\D*'), '');

  final lower = text.toLowerCase();
  if (lower.contains('invalid login credentials')) {
    return 'Wrong email or password.';
  }
  if (lower.contains('email not confirmed')) {
    return 'Confirm your email address before signing in.';
  }
  if (lower.contains('not a support agent')) {
    return 'This account is not registered as a support agent.';
  }
  if (lower.contains('not authorized')) {
    return 'You do not have permission to do that.';
  }
  if (lower.contains('jwt') || lower.contains('token is expired')) {
    return 'Your session expired. Please sign in again.';
  }
  if (lower.contains('function') && lower.contains('does not exist')) {
    return 'Support backend is not fully installed. Apply the latest migrations.';
  }

  final cleaned = text.trim();
  if (cleaned.isEmpty) return 'Something went wrong. Please try again.';
  return cleaned.endsWith('.') ? cleaned : '$cleaned.';
}

/// Human-readable duration for SLA and response-time figures.
String formatDurationSeconds(num? seconds) {
  if (seconds == null || seconds <= 0) return '—';
  final total = seconds.round();
  if (total < 60) return '${total}s';
  final minutes = total ~/ 60;
  if (minutes < 60) {
    final rem = total % 60;
    return rem == 0 ? '${minutes}m' : '${minutes}m ${rem}s';
  }
  final hours = minutes ~/ 60;
  final remMin = minutes % 60;
  return remMin == 0 ? '${hours}h' : '${hours}h ${remMin}m';
}

/// Compact "time ago" used across the inbox.
String timeAgo(DateTime? value) {
  if (value == null) return '';
  final diff = DateTime.now().difference(value.toLocal());
  if (diff.inSeconds < 60) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 7) return '${diff.inDays}d';
  return '${(diff.inDays / 7).floor()}w';
}
