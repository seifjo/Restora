/// Persisted app preferences for Restora settings.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  AppSettings(this._prefs);

  final SharedPreferences _prefs;

  static const _kAutoSync = 'settings.auto_sync';
  static const _kAutoBackup = 'settings.auto_backup';
  static const _kAutoPrintReceipts = 'settings.auto_print_receipts';
  static const _kAutoPrintKitchen = 'settings.auto_print_kitchen';
  static const _kLocale = 'settings.locale';

  bool get autoSync => _prefs.getBool(_kAutoSync) ?? true;
  bool get autoBackup => _prefs.getBool(_kAutoBackup) ?? false;
  bool get autoPrintReceipts => _prefs.getBool(_kAutoPrintReceipts) ?? true;
  bool get autoPrintKitchen => _prefs.getBool(_kAutoPrintKitchen) ?? true;
  String get localeCode => _prefs.getString(_kLocale) ?? 'en';

  Future<void> setAutoSync(bool value) => _prefs.setBool(_kAutoSync, value);
  Future<void> setAutoBackup(bool value) => _prefs.setBool(_kAutoBackup, value);
  Future<void> setAutoPrintReceipts(bool value) =>
      _prefs.setBool(_kAutoPrintReceipts, value);
  Future<void> setAutoPrintKitchen(bool value) =>
      _prefs.setBool(_kAutoPrintKitchen, value);
  Future<void> setLocaleCode(String code) => _prefs.setString(_kLocale, code);
}

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden');
});

final appSettingsProvider = Provider<AppSettings>((ref) {
  return AppSettings(ref.watch(sharedPreferencesProvider));
});
