/// Restora — Login Screen
///
/// Advanced POS login with staged loading dialog, smooth entrance motion,
/// and online/offline awareness.
library;

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/app/app.dart';
import 'package:isis_market/app/theme.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/errors/app_exception.dart';
import 'package:isis_market/core/network/connectivity_service.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;
  String? _lastLoginHint;

  late final AnimationController _entranceController;
  late final AnimationController _pulseController;
  late final Animation<double> _fadeIn;
  late final Animation<Offset> _slideForm;
  late final Animation<double> _brandScale;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);

    _fadeIn = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
    );
    _slideForm = Tween<Offset>(
      begin: const Offset(0.06, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.2, 1.0, curve: Curves.easeOutCubic),
    ));
    _brandScale = Tween<double>(begin: 0.92, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.0, 0.7, curve: Curves.easeOutBack),
      ),
    );

    _entranceController.forward();
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreLastLogin());
  }

  Future<void> _restoreLastLogin() async {
    final last = await ref.read(authServiceProvider).loadLastLogin();
    if (!mounted) return;
    if (last == null) {
      _emailFocusNode.requestFocus();
      return;
    }
    setState(() {
      _emailController.text = last.email;
      _lastLoginHint = (last.name == null || last.name!.isEmpty)
          ? last.email
          : '${last.name} · ${last.email}';
    });
    _passwordFocusNode.requestFocus();
  }

  Future<void> _pasteInto(TextEditingController controller) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) {
      setState(() =>
          _errorMessage = 'Clipboard is empty — copy text first, then paste.');
      return;
    }
    controller.text = text.trim();
    controller.selection =
        TextSelection.collapsed(offset: controller.text.length);
    setState(() => _errorMessage = null);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocusNode.dispose();
    _passwordFocusNode.dispose();
    _entranceController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _showLoginProgressDialog() {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Signing in',
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (ctx, anim, _) => const _LoginProgressDialog(),
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  void _dismissLoginProgressDialog() {
    if (Navigator.of(context, rootNavigator: true).canPop()) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  Future<void> _showLoginErrorDialog(AppException exception) async {
    final (title, icon, iconColor) = switch (exception) {
      EmailNotFoundException() => (
          'Email not found',
          Icons.email_outlined,
          AppTheme.error,
        ),
      WrongPasswordException() => (
          'Wrong password',
          Icons.lock_outline_rounded,
          AppTheme.warning,
        ),
      AccountSuspendedException() => (
          'Account suspended',
          Icons.block_rounded,
          AppTheme.error,
        ),
      UserDisabledException() => (
          'Account disabled',
          Icons.person_off_outlined,
          AppTheme.error,
        ),
      _ => (
          'Sign in failed',
          Icons.error_outline_rounded,
          AppTheme.error,
        ),
    };

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        icon: Icon(icon, color: iconColor, size: 40),
        title: Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
        content: Text(
          exception.message,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            color: AppTheme.textSecondary,
            height: 1.5,
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          SizedBox(
            width: 160,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryColor,
                foregroundColor: Colors.white,
              ),
              child: const Text('Try again'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleLogin() async {
    if (_isLoading) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please enter email and password.');
      return;
    }
    if (!email.contains('@')) {
      setState(() => _errorMessage = 'Enter a valid email address.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    // Show progress overlay while auth + post-login sync run.
    // ignore: unawaited_futures
    _showLoginProgressDialog();

    try {
      await ref.read(authStateProvider.notifier).login(
            email: email,
            password: password,
          );
    } finally {
      if (mounted) _dismissLoginProgressDialog();
    }

    if (!mounted) return;

    final authState = ref.read(authStateProvider);
    if (authState is AuthError) {
      setState(() {
        _isLoading = false;
        _errorMessage = authState.exception.message;
      });
      await _showLoginErrorDialog(authState.exception);
      return;
    }

    if (authState is Authenticated) {
      setState(() => _isLoading = false);
      rootScaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            'Welcome, ${authState.displayName} (${authState.role.displayName})',
          ),
          backgroundColor: AppTheme.success,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
      return;
    }

    setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final connectivity = ref.watch(connectivityStateProvider);
    final wide = size.width > 960;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const _AnimatedBackdrop(),
          FadeTransition(
            opacity: _fadeIn,
            child: wide
                ? Row(
                    children: [
                      Expanded(
                        flex: 11,
                        child: ScaleTransition(
                          scale: _brandScale,
                          child: _BrandingPanel(pulse: _pulseController),
                        ),
                      ),
                      Expanded(
                        flex: 9,
                        child: SlideTransition(
                          position: _slideForm,
                          child: _buildLoginPane(connectivity),
                        ),
                      ),
                    ],
                  )
                : SlideTransition(
                    position: _slideForm,
                    child: SafeArea(child: _buildLoginPane(connectivity)),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginPane(AsyncValue<ConnectivityState> connectivity) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                padding: const EdgeInsets.fromLTRB(32, 36, 32, 28),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceBg.withValues(alpha: 0.82),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 40,
                      offset: const Offset(0, 18),
                    ),
                  ],
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildConnectivityBanner(connectivity),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: AppTheme.primaryColor
                                      .withValues(alpha: 0.35),
                                  blurRadius: 16,
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.asset(
                                'assets/images/app_icon.png',
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Sign in',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Access your restaurant workspace',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13,
                                    color: AppTheme.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (_lastLoginHint != null) ...[
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppTheme.accentColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color:
                                  AppTheme.accentColor.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.history_rounded,
                                  size: 16, color: AppTheme.accentColor),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Continue as $_lastLoginHint',
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.accentColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      if (_errorMessage != null) ...[
                        _ErrorBanner(message: _errorMessage!),
                        const SizedBox(height: 16),
                      ],
                      const _FieldLabel('Email'),
                      const SizedBox(height: 8),
                      _LoginTextField(
                        controller: _emailController,
                        focusNode: _emailFocusNode,
                        hint: 'you@restaurant.com',
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        prefix: Icons.mail_outline_rounded,
                        onPaste: () => _pasteInto(_emailController),
                        onSubmitted: (_) =>
                            _passwordFocusNode.requestFocus(),
                      ),
                      const SizedBox(height: 18),
                      const _FieldLabel('Password'),
                      const SizedBox(height: 8),
                      _LoginTextField(
                        controller: _passwordController,
                        focusNode: _passwordFocusNode,
                        hint: 'Enter your password',
                        obscure: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        prefix: Icons.lock_outline_rounded,
                        onPaste: () => _pasteInto(_passwordController),
                        onSubmitted: (_) => _handleLogin(),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Paste password',
                              icon: const Icon(Icons.content_paste_rounded,
                                  color: AppTheme.textTertiary, size: 18),
                              onPressed: () =>
                                  _pasteInto(_passwordController),
                            ),
                            IconButton(
                              tooltip: _obscurePassword
                                  ? 'Show password'
                                  : 'Hide password',
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                color: AppTheme.textTertiary,
                                size: 18,
                              ),
                              onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        height: 54,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            gradient: LinearGradient(
                              colors: [
                                AppTheme.primaryColor,
                                AppTheme.primaryDark,
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.primaryColor
                                    .withValues(alpha: 0.35),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ElevatedButton(
                            onPressed: _isLoading ? null : _handleLogin,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              disabledBackgroundColor: Colors.transparent,
                              foregroundColor: AppTheme.textOnPrimary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              child: _isLoading
                                  ? const Row(
                                      key: ValueKey('loading'),
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.4,
                                            color: AppTheme.textOnPrimary,
                                          ),
                                        ),
                                        SizedBox(width: 12),
                                        Text(
                                          'Signing in…',
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    )
                                  : const Row(
                                      key: ValueKey('idle'),
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          'Sign In',
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        SizedBox(width: 8),
                                        Icon(Icons.arrow_forward_rounded,
                                            size: 18),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          Expanded(
                            child: Divider(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              'v${AppConfig.appVersion}',
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                color: AppTheme.textTertiary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Divider(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Secure local-first POS · Online sync when available',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          color: AppTheme.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConnectivityBanner(AsyncValue<ConnectivityState> connectivity) {
    return connectivity.when(
      data: (state) {
        final online = state != ConnectivityState.offline;
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: (online ? AppTheme.success : AppTheme.warning)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: (online ? AppTheme.success : AppTheme.warning)
                      .withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    online
                        ? Icons.cloud_done_rounded
                        : Icons.cloud_off_rounded,
                    size: 14,
                    color: online ? AppTheme.success : AppTheme.warning,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    online ? 'Online' : 'Offline · cached login only',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: online ? AppTheme.success : AppTheme.warning,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      loading: () => const SizedBox(height: 8),
      error: (_, __) => const SizedBox.shrink(),
    );
  }
}

// ---------------------------------------------------------------------------
// Progress dialog shown while login + sync runs
// ---------------------------------------------------------------------------

class _LoginProgressDialog extends StatefulWidget {
  const _LoginProgressDialog();

  @override
  State<_LoginProgressDialog> createState() => _LoginProgressDialogState();
}

class _LoginProgressDialogState extends State<_LoginProgressDialog> {
  int _step = 0;
  late final List<_ProgressStep> _steps;

  @override
  void initState() {
    super.initState();
    _steps = const [
      _ProgressStep('Verifying credentials', Icons.verified_user_outlined),
      _ProgressStep('Loading workspace', Icons.storefront_outlined),
      _ProgressStep('Syncing catalog', Icons.sync_rounded),
      _ProgressStep('Opening dashboard', Icons.dashboard_customize_outlined),
    ];
    _advance();
  }

  Future<void> _advance() async {
    for (var i = 0; i < _steps.length; i++) {
      if (!mounted) return;
      setState(() => _step = i);
      await Future<void>.delayed(Duration(milliseconds: i == 0 ? 700 : 900));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 360,
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.fromLTRB(28, 30, 28, 24),
          decoration: BoxDecoration(
            color: AppTheme.surfaceBg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppTheme.borderColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 32,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 56,
                height: 56,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 56,
                      height: 56,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: AppTheme.primaryColor,
                        backgroundColor:
                            AppTheme.primaryColor.withValues(alpha: 0.15),
                      ),
                    ),
                    Icon(
                      _steps[_step.clamp(0, _steps.length - 1)].icon,
                      color: AppTheme.primaryColor,
                      size: 22,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Signing you in',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: Text(
                  _steps[_step.clamp(0, _steps.length - 1)].label,
                  key: ValueKey(_step),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              ...List.generate(_steps.length, (i) {
                final done = i < _step;
                final current = i == _step;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: done
                              ? AppTheme.success
                              : current
                                  ? AppTheme.primaryColor
                                  : AppTheme.elevatedBg,
                          border: Border.all(
                            color: done || current
                                ? Colors.transparent
                                : AppTheme.borderColor,
                          ),
                        ),
                        child: Icon(
                          done
                              ? Icons.check_rounded
                              : current
                                  ? Icons.more_horiz_rounded
                                  : Icons.circle,
                          size: done || current ? 14 : 6,
                          color: done || current
                              ? AppTheme.textOnPrimary
                              : AppTheme.textTertiary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _steps[i].label,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight:
                                current ? FontWeight.w700 : FontWeight.w500,
                            color: done || current
                                ? AppTheme.textPrimary
                                : AppTheme.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  value: (_step + 1) / _steps.length,
                  backgroundColor: AppTheme.elevatedBg,
                  color: AppTheme.primaryColor,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Please wait — do not close the app',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11,
                  color: AppTheme.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressStep {
  const _ProgressStep(this.label, this.icon);
  final String label;
  final IconData icon;
}

// ---------------------------------------------------------------------------
// Branding + backdrop
// ---------------------------------------------------------------------------

class _AnimatedBackdrop extends StatelessWidget {
  const _AnimatedBackdrop();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0B0D14),
            Color(0xFF12162A),
            Color(0xFF0F1117),
          ],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -120,
            left: -80,
            child: _GlowOrb(
              size: 380,
              color: AppTheme.primaryColor.withValues(alpha: 0.14),
            ),
          ),
          Positioned(
            bottom: -140,
            right: -60,
            child: _GlowOrb(
              size: 420,
              color: AppTheme.accentColor.withValues(alpha: 0.1),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, Colors.transparent]),
      ),
    );
  }
}

class _BrandingPanel extends StatelessWidget {
  const _BrandingPanel({required this.pulse});
  final AnimationController pulse;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(56, 48, 40, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(flex: 2),
          AnimatedBuilder(
            animation: pulse,
            builder: (context, child) {
              final t = pulse.value;
              return Transform.translate(
                offset: Offset(0, (t - 0.5) * 6),
                child: child,
              );
            },
            child: Container(
              width: 108,
              height: 108,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primaryColor.withValues(alpha: 0.4),
                    blurRadius: 36,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Image.asset(
                  'assets/images/app_icon.png',
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),
          Text(
            AppConfig.appName,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 42,
              fontWeight: FontWeight.w900,
              color: AppTheme.textPrimary,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Run your restaurant with confidence —\nPOS, kitchen, inventory & delivery in one place.',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              height: 1.45,
              color: AppTheme.textSecondary.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 36),
          const Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _FeatureChip(Icons.flash_on_rounded, 'Fast POS'),
              _FeatureChip(Icons.cloud_off_rounded, 'Works offline'),
              _FeatureChip(Icons.delivery_dining_rounded, 'Delivery ready'),
              _FeatureChip(Icons.inventory_2_rounded, 'Stock control'),
            ],
          ),
          const Spacer(flex: 3),
          Text(
            'Staff · Kitchen · Manager · Owner',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              letterSpacing: 0.6,
              color: AppTheme.textTertiary.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: AppTheme.primaryColor),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
        color: AppTheme.textSecondary,
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.error.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.error.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppTheme.error, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppTheme.error,
                fontSize: 13,
                fontFamily: 'Inter',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginTextField extends StatelessWidget {
  const _LoginTextField({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.prefix,
    required this.onPaste,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final IconData prefix;
  final VoidCallback onPaste;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      obscureText: obscure,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      enableInteractiveSelection: true,
      enableSuggestions: !obscure,
      autocorrect: false,
      style: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 15,
        color: AppTheme.textPrimary,
      ),
      contextMenuBuilder: (context, editableTextState) {
        return AdaptiveTextSelectionToolbar.editableText(
          editableTextState: editableTextState,
        );
      },
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: AppTheme.textTertiary, fontSize: 14),
        prefixIcon: Icon(prefix, color: AppTheme.textTertiary, size: 20),
        suffixIcon: trailing ??
            IconButton(
              tooltip: 'Paste',
              icon: const Icon(Icons.content_paste_rounded,
                  color: AppTheme.textTertiary, size: 18),
              onPressed: onPaste,
            ),
        suffixIconConstraints: trailing != null
            ? const BoxConstraints(minWidth: 96, minHeight: 40)
            : null,
        filled: true,
        fillColor: AppTheme.inputBg.withValues(alpha: 0.9),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppTheme.borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: Colors.white.withValues(alpha: 0.06),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide:
              const BorderSide(color: AppTheme.primaryColor, width: 1.6),
        ),
      ),
      onSubmitted: onSubmitted,
    );
  }
}
