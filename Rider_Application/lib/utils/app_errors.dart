/// Maps raw API/network errors to user-friendly messages.
library;

import 'dart:async';
import 'dart:io';

const kOfflineMessage =
    'No internet connection. Please turn on your internet and tap Reload.';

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

  final raw = error.toString().toLowerCase();

  if (raw.contains('row-level security') || raw.contains('permission denied')) {
    return 'You don’t have access to this data.';
  }
  if (raw.contains('not found') || raw.contains('pgrst116')) {
    return 'We could not find that record. Check your Rider ID and try again.';
  }

  return 'Something went wrong. Please try again.';
}
