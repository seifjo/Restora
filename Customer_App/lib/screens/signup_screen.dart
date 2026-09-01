import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/auth_service.dart';
import 'package:restora_customer/utils/app_images.dart';
import 'package:restora_customer/utils/auth_errors.dart';
import 'package:restora_customer/widgets/auth_widgets.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  String? _error;
  String? _success;

  bool get _isRateLimited =>
      _error != null &&
      (_error!.toLowerCase().contains('too many emails') ||
          _error!.toLowerCase().contains('too many attempts'));

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final validation = validateSignupInput(
      name: _name.text,
      email: _email.text,
      password: _password.text,
    );
    if (validation != null) {
      setState(() {
        _error = validation;
        _success = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _success = null;
    });
    try {
      await context.read<AuthService>().signUp(
        email: _email.text.trim(),
        password: _password.text,
        displayName: _name.text.trim(),
        phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
      );
      if (!mounted) return;

      final l10n = AppLocalizations.of(context);
      final signedIn = context.read<AuthService>().isSignedIn;
      setState(() {
        _success = signedIn
            ? l10n.t(
                'Welcome! Your account is ready.',
                'أهلاً بيك! حسابك جاهز.',
              )
            : l10n.t(
                'We sent a confirmation email. Tap the link — Restora will open '
                    'automatically. If the browser shows an error, your email may '
                    'still be confirmed; go back and sign in.',
                'بعتنا لك رسالة تأكيد. اضغط على الرابط وريستورا هتفتح لوحدها. '
                    'لو المتصفح ظهر فيه خطأ، يمكن بريدك يكون اتأكد بالفعل؛ ارجع '
                    'وسجل دخول.',
              );
      });

      if (signedIn) {
        // GateScreen will switch to the app shell via auth listener.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AuthUserException ? e.message : friendlyAuthError(e);
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AuthScaffold(
      showBack: true,
      backgroundImage: AppImages.photoRider,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FadeSlideIn(
              delay: Duration.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.t('Create account', 'إنشاء حساب'),
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.t(
                      'Join Restora and start ordering in minutes.',
                      'انضم لريستورا وابدأ تطلب في دقائق.',
                    ),
                    style: Theme.of(
                      context,
                    ).textTheme.bodyLarge?.copyWith(color: Colors.white60),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            FadeSlideIn(
              delay: const Duration(milliseconds: 60),
              child: TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n.t('Full name', 'الاسم الكامل'),
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                ),
              ),
            ),
            const SizedBox(height: 14),
            FadeSlideIn(
              delay: const Duration(milliseconds: 110),
              child: TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n.t('Email', 'البريد الإلكتروني'),
                  prefixIcon: const Icon(Icons.mail_outline_rounded),
                ),
              ),
            ),
            const SizedBox(height: 14),
            FadeSlideIn(
              delay: const Duration(milliseconds: 160),
              child: TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n.t('Phone (optional)', 'الهاتف (اختياري)'),
                  prefixIcon: const Icon(Icons.phone_outlined),
                ),
              ),
            ),
            const SizedBox(height: 14),
            FadeSlideIn(
              delay: const Duration(milliseconds: 210),
              child: TextField(
                controller: _password,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: l10n.t('Password', 'كلمة السر'),
                  hintText: l10n.t('At least 6 characters', '٦ حروف على الأقل'),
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
              child: _error != null
                  ? Padding(
                      key: ValueKey(_error),
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AuthMessageBanner(message: _error!),
                          if (_isRateLimited) ...[
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: _loading
                                  ? null
                                  : () => Navigator.of(context).pop(),
                              child: Text(
                                l10n.t('Go to sign in', 'اذهب لتسجيل الدخول'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  : _success != null
                  ? Padding(
                      key: ValueKey(_success),
                      padding: const EdgeInsets.only(top: 16),
                      child: AuthMessageBanner(
                        message: _success!,
                        isError: false,
                      ),
                    )
                  : const SizedBox(height: 20),
            ),
            const SizedBox(height: 8),
            FadeSlideIn(
              delay: const Duration(milliseconds: 260),
              child: AuthPrimaryButton(
                label: l10n.t('Create account', 'إنشاء حساب'),
                loading: _loading,
                onPressed: _submit,
              ),
            ),
            const SizedBox(height: 16),
            FadeSlideIn(
              delay: const Duration(milliseconds: 300),
              child: TextButton(
                onPressed: _loading ? null : () => Navigator.of(context).pop(),
                child: Text(l10n.t(
                  'Already have an account? Sign in',
                  'عندك حساب بالفعل؟ سجّل دخول',
                )),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
