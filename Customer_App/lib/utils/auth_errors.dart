/// Maps raw Supabase/network errors to short messages users can understand.
library;

import 'package:restora_customer/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String friendlyAuthError(Object error) {
  if (error is TimeoutException) {
    return 'Connection timed out. Check your internet and try again.';
  }

  if (error is AuthException) {
    return _fromAuthMessage(error.message, error.statusCode);
  }

  if (error is AuthApiException) {
    return _fromAuthMessage(error.message, error.statusCode);
  }

  final raw = error.toString().toLowerCase();

  if (raw.contains('database error saving new user') ||
      raw.contains('unexpected_failure')) {
    return 'We couldn’t create your account right now. Please try again in a moment.';
  }
  if (raw.contains('invalid login credentials') ||
      raw.contains('invalid_credentials')) {
    return 'Incorrect email or password.';
  }
  if (raw.contains('email not confirmed') ||
      raw.contains('email_not_confirmed')) {
    return 'Please confirm your email, then sign in.';
  }
  if (raw.contains('user already registered') ||
      raw.contains('already been registered')) {
    return 'An account with this email already exists. Try signing in.';
  }
  if (raw.contains('password') &&
      (raw.contains('weak') || raw.contains('least') || raw.contains('short'))) {
    return 'Password must be at least 6 characters.';
  }
  if (raw.contains('rate limit') ||
      raw.contains('too many') ||
      raw.contains('email rate limit') ||
      raw.contains('over_email_send_rate_limit')) {
    return _rateLimitMessage(raw);
  }
  if (raw.contains('network') ||
      raw.contains('socket') ||
      raw.contains('failed host lookup') ||
      raw.contains('connection')) {
    return 'No internet connection. Check your network and try again.';
  }
  if (raw.contains('timeout')) {
    return 'Connection timed out. Check your internet and try again.';
  }

  return 'Something went wrong. Please try again.';
}

String _fromAuthMessage(String message, String? statusCode) {
  final lower = message.toLowerCase();
  final code = statusCode ?? '';

  if (_isRateLimited(lower, code)) {
    return _rateLimitMessage(lower);
  }
  if (lower.contains('database error saving new user') ||
      lower.contains('unexpected_failure') ||
      code == '500') {
    return 'We couldn’t create your account right now. Please try again in a moment.';
  }
  if (lower.contains('invalid login credentials') ||
      lower.contains('invalid_credentials')) {
    return 'Incorrect email or password.';
  }
  if (lower.contains('email not confirmed') ||
      lower.contains('email_not_confirmed')) {
    return 'Please confirm your email, then sign in.';
  }
  if (lower.contains('user already registered') ||
      lower.contains('already been registered') ||
      lower.contains('already registered')) {
    return 'An account with this email already exists. Try signing in.';
  }
  if (lower.contains('password') && lower.contains('6')) {
    return 'Password must be at least 6 characters.';
  }
  if (lower.contains('valid email') || lower.contains('invalid email')) {
    return 'Please enter a valid email address.';
  }
  if (lower.contains('signup is disabled')) {
    return 'New sign-ups are temporarily disabled.';
  }

  // Never leak raw JSON / API payloads or internal error codes to the UI.
  if (message.trim().startsWith('{') ||
      message.contains('statusCode') ||
      _looksTechnical(lower)) {
    return 'Something went wrong. Please try again.';
  }

  if (message.length > 120) {
    return 'Something went wrong. Please try again.';
  }

  return 'Something went wrong. Please try again.';
}

bool _isRateLimited(String lower, String code) {
  return code == '429' ||
      lower.contains('rate limit') ||
      lower.contains('too many') ||
      lower.contains('over_email_send_rate_limit') ||
      lower.contains('over_request_rate_limit') ||
      lower.contains('email rate limit');
}

String _rateLimitMessage(String lower) {
  if (lower.contains('email') || lower.contains('signup') || lower.contains('confirm')) {
    return 'Too many emails sent. Wait about an hour, or try signing in if you already registered.';
  }
  return 'Too many attempts. Please wait a few minutes and try again.';
}

bool _looksTechnical(String lower) {
  return lower.contains('exception') ||
      lower.contains('error code') ||
      lower.contains('_') && lower.split(' ').length <= 4;
}

String? validateSignupInput({
  required String name,
  required String email,
  required String password,
}) {
  if (name.trim().isEmpty) return 'Please enter your name.';
  if (email.trim().isEmpty) return 'Please enter your email.';
  if (!email.contains('@') || !email.contains('.')) {
    return 'Please enter a valid email address.';
  }
  if (password.length < 6) {
    return 'Password must be at least 6 characters.';
  }
  return null;
}

String? validateLoginInput({required String email, required String password}) {
  if (email.trim().isEmpty) return 'Please enter your email.';
  if (password.isEmpty) return 'Please enter your password.';
  return null;
}
