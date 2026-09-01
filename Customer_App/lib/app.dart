import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/screens/gate_screen.dart';
import 'package:restora_customer/services/locale_service.dart';
import 'package:restora_customer/theme/app_theme.dart';

class RestoraCustomerApp extends StatelessWidget {
  const RestoraCustomerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final localeService = context.watch<LocaleService>();
    final isRtl = localeService.isArabic;

    return MaterialApp(
      title: 'Restora',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.authDark,
      themeMode: ThemeMode.light,
      locale: localeService.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        return Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const GateScreen(),
    );
  }
}
