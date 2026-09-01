/// Supabase auth for customers.
library;

import 'package:flutter/foundation.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/utils/auth_errors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService extends ChangeNotifier {
  AuthService();

  SupabaseClient get _client => Supabase.instance.client;

  bool get isSignedIn => _client.auth.currentSession != null;

  User? get user => _client.auth.currentUser;

  String? get userId => user?.id;

  String? get email => user?.email;

  Future<void> signIn(String email, String password) async {
    try {
      await withTimeout(
        _client.auth.signInWithPassword(email: email, password: password),
      );
      final u = _client.auth.currentUser;
      if (u != null) {
        try {
          await ensureCustomerProfile(
            displayName: (u.userMetadata?['display_name'] as String?) ??
                (u.email?.split('@').first ?? 'Customer'),
            phone: u.userMetadata?['phone'] as String?,
          );
        } catch (_) {}
      }
      notifyListeners();
    } catch (e) {
      throw AuthUserException(friendlyAuthError(e));
    }
  }

  Future<void> signUp({
    required String email,
    required String password,
    required String displayName,
    String? phone,
  }) async {
    try {
      final response = await withTimeout(
        _client.auth.signUp(
          email: email,
          password: password,
          emailRedirectTo: kAuthRedirectUrl,
          data: {
            'user_type': 'customer',
            'display_name': displayName,
            if (phone != null && phone.isNotEmpty) 'phone': phone,
          },
        ),
      );

      // If email confirmation is off, session may already exist — ensure profile.
      if (response.session != null) {
        await ensureCustomerProfile(
          displayName: displayName,
          phone: phone,
        );
      }

      notifyListeners();
    } catch (e) {
      throw AuthUserException(friendlyAuthError(e));
    }
  }

  /// Creates customer + wallet rows if the signup trigger did not.
  Future<void> ensureCustomerProfile({
    required String displayName,
    String? phone,
  }) async {
    final uid = userId;
    final mail = email;
    if (uid == null || mail == null) return;

    try {
      final existing = await _client
          .from('customers')
          .select('id')
          .eq('id', uid)
          .maybeSingle();

      if (existing == null) {
        await _client.from('customers').insert({
          'id': uid,
          'email': mail,
          'display_name': displayName,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
        });
      }

      final wallet = await _client
          .from('wallets')
          .select('id')
          .eq('owner_type', 'customer')
          .eq('owner_id', uid)
          .maybeSingle();

      if (wallet == null) {
        await _client.from('wallets').insert({
          'owner_type': 'customer',
          'owner_id': uid,
        });
      }
    } catch (_) {
      // Best-effort self-heal; trigger should own this after SQL fix.
    }
  }

  Future<void> resendConfirmationEmail(String email) async {
    try {
      await withTimeout(
        _client.auth.resend(
          type: OtpType.signup,
          email: email,
          emailRedirectTo: kAuthRedirectUrl,
        ),
      );
    } catch (e) {
      throw AuthUserException(friendlyAuthError(e));
    }
  }

  Future<void> signOut() async {
    await _client.auth.signOut();
    notifyListeners();
  }

  Future<Map<String, dynamic>?> fetchProfile() async {
    if (userId == null) return null;
    final row = await withTimeout(
      _client.from('customers').select().eq('id', userId!).maybeSingle(),
    );
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  Future<void> updateProfile({
    required String displayName,
    String? phone,
    String? preferredLanguage,
  }) async {
    if (userId == null) return;
    await withTimeout(
      _client.from('customers').update({
        'display_name': displayName,
        if (phone != null) 'phone': phone,
        if (preferredLanguage != null) 'preferred_language': preferredLanguage,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', userId!),
    );
    notifyListeners();
  }
}

/// Exception whose [message] is already safe to show in the UI.
class AuthUserException implements Exception {
  AuthUserException(this.message);
  final String message;

  @override
  String toString() => message;
}
