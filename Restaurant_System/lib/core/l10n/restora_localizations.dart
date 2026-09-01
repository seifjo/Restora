/// English & Arabic strings for Restora (owner app).
library;

import 'package:flutter/material.dart';

class RestoraLocalizations {
  RestoraLocalizations(this.locale);

  final Locale locale;

  bool get isArabic => locale.languageCode == 'ar';

  static RestoraLocalizations of(BuildContext context) {
    return Localizations.of<RestoraLocalizations>(context, RestoraLocalizations)!;
  }

  static const supportedLocales = [Locale('en'), Locale('ar')];

  static const LocalizationsDelegate<RestoraLocalizations> delegate =
      _RestoraLocalizationsDelegate();

  String t(String en, String ar) => isArabic ? ar : en;

  String get settings => t('Settings', 'الإعدادات');
  String get settingsSubtitle =>
      t('Application and restaurant configuration', 'إعدادات التطبيق والمطعم');
  String get language => t('Language', 'اللغة');
  String get languageEnglish => t('English', 'English');
  String get languageArabic => t('Arabic', 'العربية');
  String get application => t('Application', 'التطبيق');
  String get restaurant => t('Restaurant', 'المطعم');
  String get syncBackup => t('Sync & Backup', 'المزامنة والنسخ الاحتياطي');
  String get printing => t('Printing', 'الطباعة');
  String get customerApp => t('Customer app', 'تطبيق العملاء');
  String get deliveryProfile => t('Delivery profile', 'ملف التوصيل');
  String get coupons => t('Coupons', 'كوبونات');
  String get back => t('Back', 'رجوع');
  String get edit => t('Edit', 'تعديل');
  String get save => t('Save', 'حفظ');
  String get cancel => t('Cancel', 'إلغاء');
}

class _RestoraLocalizationsDelegate
    extends LocalizationsDelegate<RestoraLocalizations> {
  const _RestoraLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'ar';

  @override
  Future<RestoraLocalizations> load(Locale locale) async =>
      RestoraLocalizations(locale);

  @override
  bool shouldReload(_RestoraLocalizationsDelegate old) => false;
}
