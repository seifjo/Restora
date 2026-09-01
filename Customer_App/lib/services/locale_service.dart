/// App locale — English or Egyptian Arabic.
library;

import 'package:flutter/material.dart';
import 'package:restora_customer/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocaleService extends ChangeNotifier {
  LocaleService(this._auth);

  final AuthService _auth;
  static const _key = 'app_locale';
  static const _permissionsDone = 'permissions_prompt_done';

  Locale _locale = const Locale('en');
  bool _permissionsPromptDone = false;

  Locale get locale => _locale;
  bool get isArabic => _locale.languageCode == 'ar';
  bool get permissionsPromptDone => _permissionsPromptDone;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _permissionsPromptDone = prefs.getBool(_permissionsDone) ?? false;

    final code = prefs.getString(_key);
    if (code == 'ar') {
      _locale = const Locale('ar', 'EG');
    } else if (code == 'en') {
      _locale = const Locale('en');
    } else {
      await _syncFromProfile();
    }
    notifyListeners();
  }

  Future<void> _syncFromProfile() async {
    try {
      final profile = await _auth.fetchProfile();
      final lang = profile?['preferred_language'] as String?;
      if (lang == 'ar') {
        _locale = const Locale('ar', 'EG');
      } else {
        _locale = const Locale('en');
      }
    } catch (_) {}
  }

  Future<void> setLocale(Locale locale) async {
    _locale = locale.languageCode == 'ar'
        ? const Locale('ar', 'EG')
        : const Locale('en');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, _locale.languageCode);

    if (_auth.isSignedIn) {
      try {
        final profile = await _auth.fetchProfile();
        if (profile != null) {
          await _auth.updateProfile(
            displayName: profile['display_name'] as String? ?? 'Customer',
            phone: profile['phone'] as String?,
            preferredLanguage: _locale.languageCode,
          );
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> markPermissionsDone() async {
    _permissionsPromptDone = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_permissionsDone, true);
    notifyListeners();
  }
}
