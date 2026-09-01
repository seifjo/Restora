/// App locale preference for Restora.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/settings/app_settings.dart';

final localeNotifierProvider =
    NotifierProvider<LocaleNotifier, Locale>(LocaleNotifier.new);

class LocaleNotifier extends Notifier<Locale> {
  @override
  Locale build() {
    final code = ref.watch(appSettingsProvider).localeCode;
    return code == 'ar' ? const Locale('ar') : const Locale('en');
  }

  Future<void> setLocale(Locale locale) async {
    final settings = ref.read(appSettingsProvider);
    await settings.setLocaleCode(locale.languageCode);
    ref.invalidate(appSettingsProvider);
    state = locale.languageCode == 'ar' ? const Locale('ar') : const Locale('en');
  }
}
