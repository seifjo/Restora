/// Shared helpers for Supabase cloud RPC calls from the owner app.
library;

import 'dart:async';
import 'dart:io';

import 'package:isis_market/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CloudRequestException implements Exception {
  CloudRequestException(this.message);
  final String message;

  @override
  String toString() => message;
}

SupabaseClient? get cloudClient {
  if (!AppConfig.isSupabaseConfigured) return null;
  return Supabase.instance.client;
}

bool get hasCloudSession =>
    cloudClient?.auth.currentSession != null;

void ensureCloudSession() {
  if (!AppConfig.isSupabaseConfigured) {
    throw CloudRequestException(
      'Supabase is not configured. Check SUPABASE_URL and SUPABASE_ANON_KEY in .env.',
    );
  }
  if (!hasCloudSession) {
    throw CloudRequestException(
      'Cloud session expired. Sign out and sign in again to load payout requests.',
    );
  }
}

Future<T> cloudRpc<T>(
  Future<T> Function(SupabaseClient client) call, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  ensureCloudSession();
  final client = cloudClient!;

  try {
    return await call(client).timeout(timeout);
  } on TimeoutException {
    throw CloudRequestException(
      'No internet connection. Please turn on your internet and tap Reload.',
    );
  } on SocketException {
    throw CloudRequestException(
      'No internet connection. Please turn on your internet and tap Reload.',
    );
  } catch (e) {
    throw CloudRequestException(friendlyCloudError(e));
  }
}

String friendlyCloudError(Object error) {
  if (_isOfflineError(error)) {
    return 'No internet connection. Please turn on your internet and tap Reload.';
  }
  final text = error.toString().toLowerCase();
  if (text.contains('not authorized') || text.contains('42501')) {
    return 'Not authorized for this restaurant. Sign out and sign in again.';
  }
  if (text.contains('get_restaurant_payout_requests') &&
      (text.contains('42883') || text.contains('does not exist'))) {
    return 'Payout feature is not set up yet. Contact support.';
  }
  return 'Something went wrong. Please try again.';
}

bool _isOfflineError(Object error) {
  if (error is SocketException || error is TimeoutException) {
    return true;
  }
  final text = error.toString().toLowerCase();
  return text.contains('socketexception') ||
      text.contains('clientexception') ||
      text.contains('failed host lookup') ||
      text.contains('could not resolve host') ||
      text.contains('network is unreachable') ||
      text.contains('semaphore timeout') ||
      text.contains('connection timed out') ||
      text.contains('connection refused');
}
