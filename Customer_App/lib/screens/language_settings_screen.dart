import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/locale_service.dart';

class LanguageSettingsScreen extends StatelessWidget {
  const LanguageSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final localeService = context.watch<LocaleService>();
    final current = localeService.locale.languageCode;

    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(title: Text(l10n.language)),
      body: ListView(
        children: [
          RadioListTile<String>(
            value: 'en',
            groupValue: current,
            title: Text(l10n.languageEnglish),
            onChanged: (_) => localeService.setLocale(const Locale('en')),
          ),
          RadioListTile<String>(
            value: 'ar',
            groupValue: current,
            title: Text(l10n.languageArabic),
            onChanged: (_) =>
                localeService.setLocale(const Locale('ar', 'EG')),
          ),
        ],
      ),
    );
  }
}
