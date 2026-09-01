import 'package:flutter/material.dart';

import 'boc_service.dart';
import 'config.dart';
import 'screens/login_screen.dart';
import 'screens/shell_screen.dart';
import 'theme.dart';
import 'widgets/ui.dart';

class BackOfficeApp extends StatelessWidget {
  const BackOfficeApp({super.key, this.configError});

  final String? configError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: BocTheme.build(),
      home: configError != null
          ? Scaffold(
              body: MessageBox(
                icon: Icons.settings_outlined,
                title: 'Configuration needed',
                detail: configError,
              ),
            )
          : const _Root(),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  bool _checking = true;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  /// A refresh should not force a fresh sign-in, but a restored session still
  /// has to pass the back-office check.
  Future<void> _restore() async {
    if (!BocService.instance.isSignedIn) {
      setState(() {
        _checking = false;
        _ready = false;
      });
      return;
    }
    try {
      await BocService.instance.bootstrap();
      if (!mounted) return;
      setState(() {
        _checking = false;
        _ready = true;
      });
    } catch (e) {
      await BocService.instance.signOut();
      if (!mounted) return;
      setState(() {
        _checking = false;
        _ready = false;
        _error = friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        backgroundColor: BocTheme.chrome,
        body: Center(
          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
        ),
      );
    }
    if (!_ready) {
      return LoginScreen(
        key: ValueKey(_error),
        initialError: _error,
        onSignedIn: () => setState(() {
          _ready = true;
          _error = null;
        }),
      );
    }
    return ShellScreen(
      onSignedOut: () => setState(() => _ready = false),
    );
  }
}
