import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/screens/signup_screen.dart';
import 'package:restora_customer/services/auth_service.dart';
import 'package:restora_customer/utils/app_images.dart';
import 'package:restora_customer/utils/auth_errors.dart';
import 'package:restora_customer/widgets/auth_widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  bool _resending = false;
  String? _error;
  bool get _needsEmailConfirmation =>
      _error != null &&
      (_error!.toLowerCase().contains('confirm') ||
          _error!.toLowerCase().contains('verified'));

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final validation = validateLoginInput(
      email: _email.text,
      password: _password.text,
    );
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await context.read<AuthService>().signIn(
        _email.text.trim(),
        _password.text,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AuthUserException ? e.message : friendlyAuthError(e);
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resendConfirmation() async {
    final l10n = AppLocalizations.of(context);
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() => _error = l10n.t(
            'Enter your email first.',
            'اكتب بريدك الإلكتروني الأول.',
          ));
      return;
    }
    setState(() => _resending = true);
    try {
      await context.read<AuthService>().resendConfirmationEmail(email);
      if (!mounted) return;
      setState(() {
        _error = null;
      });
      AppToast.success(
        context,
        l10n.t(
          'Confirmation email sent. Check your inbox.',
          'تم إرسال رسالة التأكيد. شوف بريدك.',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AuthUserException ? e.message : friendlyAuthError(e);
      });
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AuthScaffold(
      backgroundImage: AppImages.photoAuth,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            FadeSlideIn(
              delay: Duration.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: kPrimaryColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: kPrimaryColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: const Icon(
                      Icons.restaurant_menu_rounded,
                      color: kPrimaryColor,
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    l10n.appName,
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.t(
                      'Order from restaurants you love,\ndelivered to your door.',
                      'اطلب من المطاعم اللي بتحبها،\nويوصلك لحد باب البيت.',
                    ),
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: Colors.white60,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 40),
            FadeSlideIn(
              delay: const Duration(milliseconds: 80),
              child: TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(
                  labelText: l10n.t('Email', 'البريد الإلكتروني'),
                  prefixIcon: const Icon(Icons.mail_outline_rounded),
                ),
              ),
            ),
            const SizedBox(height: 14),
            FadeSlideIn(
              delay: const Duration(milliseconds: 140),
              child: TextField(
                controller: _password,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(
                  labelText: l10n.t('Password', 'كلمة السر'),
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                onSubmitted: (_) => _submit(),
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: _error == null
                  ? const SizedBox(height: 20)
                  : Padding(
                      key: ValueKey(_error),
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AuthMessageBanner(message: _error!),
                          if (_needsEmailConfirmation) ...[
                            const SizedBox(height: 10),
                            TextButton(
                              onPressed: _resending
                                  ? null
                                  : _resendConfirmation,
                              child: _resending
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(l10n.t(
                                      'Resend confirmation email',
                                      'إعادة إرسال رسالة التأكيد',
                                    )),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            FadeSlideIn(
              delay: const Duration(milliseconds: 200),
              child: AuthPrimaryButton(
                label: l10n.t('Sign in', 'تسجيل الدخول'),
                loading: _loading,
                onPressed: _submit,
              ),
            ),
            const SizedBox(height: 20),
            FadeSlideIn(
              delay: const Duration(milliseconds: 260),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    l10n.t('New here?', 'أول مرة معانا؟'),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
                  TextButton(
                    onPressed: _loading
                        ? null
                        : () {
                            Navigator.of(context).push(
                              PageRouteBuilder(
                                pageBuilder: (_, a, __) => const SignupScreen(),
                                transitionsBuilder: (_, a, __, child) {
                                  return FadeTransition(
                                    opacity: a,
                                    child: SlideTransition(
                                      position:
                                          Tween<Offset>(
                                            begin: const Offset(0.06, 0),
                                            end: Offset.zero,
                                          ).animate(
                                            CurvedAnimation(
                                              parent: a,
                                              curve: Curves.easeOutCubic,
                                            ),
                                          ),
                                      child: child,
                                    ),
                                  );
                                },
                                transitionDuration: const Duration(
                                  milliseconds: 320,
                                ),
                              ),
                            );
                          },
                    child: Text(l10n.t('Create an account', 'إنشاء حساب')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
