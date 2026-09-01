/// Maps raw API/network errors to user-friendly messages across the app.
library;

import 'dart:async';
import 'dart:io';

import 'package:restora_customer/services/auth_service.dart';
import 'package:restora_customer/utils/auth_errors.dart';

const kOfflineMessage =
    'No internet connection. Please turn on your internet and tap Reload.';

/// True when the failure is likely due to no connectivity.
bool isOfflineError(Object error) {
  if (error is SocketException || error is TimeoutException) {
    return true;
  }

  final raw = error.toString().toLowerCase();
  return raw.contains('socketexception') ||
      raw.contains('clientexception') ||
      raw.contains('failed host lookup') ||
      raw.contains('could not resolve host') ||
      raw.contains('network is unreachable') ||
      raw.contains('no address associated with hostname') ||
      raw.contains('connection refused') ||
      raw.contains('connection reset') ||
      raw.contains('connection timed out') ||
      raw.contains('semaphore timeout') ||
      raw.contains('network error') ||
      raw.contains('no internet') ||
      raw.contains('offline') ||
      raw.contains('service_not_available') ||
      (raw.contains('timeout') && !raw.contains('deadline exceeded'));
}

bool isOfflineMessage(String message) {
  final lower = message.toLowerCase();
  return lower == kOfflineMessage.toLowerCase() ||
      lower.contains('internet') ||
      lower.contains('connection timed out') ||
      lower.contains('network');
}

String friendlyAppError(Object error) {
  if (isOfflineError(error)) return kOfflineMessage;

  if (error is AuthUserException) return error.message;

  final raw = error.toString().toLowerCase();

  if (raw.contains('realtime') ||
      raw.contains('subscribe') ||
      raw.contains('channelerror')) {
    return 'Live updates are unavailable. Pull down to refresh.';
  }
  if (raw.contains('row-level security') || raw.contains('permission denied')) {
    return 'You don’t have access to this data.';
  }
  if (raw.contains('jwt') || raw.contains('not authenticated')) {
    return 'Your session expired. Please sign in again.';
  }

  final authMapped = friendlyAuthError(error);
  if (authMapped != 'Something went wrong. Please try again.') {
    return authMapped;
  }

  return 'Something went wrong. Please try again.';
}
