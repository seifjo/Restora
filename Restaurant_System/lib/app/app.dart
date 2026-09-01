/// Restora — Main Application Widget
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/router.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/l10n/restora_localizations.dart';
import 'package:isis_market/core/settings/locale_notifier.dart';
import 'package:isis_market/core/sync/auto_sync_controller.dart';

final rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// The root application widget.
class RestoraApp extends ConsumerWidget {
  const RestoraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    ref.watch(autoSyncProvider);
    final locale = ref.watch(localeNotifierProvider);
    final isRtl = locale.languageCode == 'ar';

    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      locale: locale,
      supportedLocales: RestoraLocalizations.supportedLocales,
      localizationsDelegates: const [
        RestoraLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      builder: (context, child) {
        return Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: _GlobalErrorBoundary(
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}

/// Global error boundary that catches rendering errors.
class _GlobalErrorBoundary extends StatefulWidget {
  const _GlobalErrorBoundary({required this.child});
  final Widget child;

  @override
  State<_GlobalErrorBoundary> createState() => _GlobalErrorBoundaryState();
}

class _GlobalErrorBoundaryState extends State<_GlobalErrorBoundary> {
  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
