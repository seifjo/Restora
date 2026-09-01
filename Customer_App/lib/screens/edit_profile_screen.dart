import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/auth_service.dart';
import 'package:restora_customer/services/locale_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/widgets/auth_widgets.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.initialProfile});

  final Map<String, dynamic> initialProfile;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final _name = TextEditingController(
    text: widget.initialProfile['display_name'] as String? ?? '',
  );
  late final _phone = TextEditingController(
    text: widget.initialProfile['phone'] as String? ?? '',
  );
  late String _language =
      widget.initialProfile['preferred_language'] as String? ?? 'en';

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    if (_name.text.trim().isEmpty) {
      setState(() => _error = l10n.t(
            'Please enter your name.',
            'من فضلك اكتب اسمك.',
          ));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final localeService = context.read<LocaleService>();
      await context.read<AuthService>().updateProfile(
            displayName: _name.text.trim(),
            phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
            preferredLanguage: _language,
          );
      // Saving the preference is not enough: switch the running app over so
      // the change is visible immediately.
      await localeService.setLocale(Locale(_language));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _error = friendlyAppError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(title: Text(l10n.t('Edit profile', 'تعديل الملف الشخصي'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: CircleAvatar(
              radius: 44,
              backgroundColor: kPrimaryColor.withValues(alpha: 0.15),
              child: Text(
                _name.text.isNotEmpty ? _name.text[0].toUpperCase() : '?',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: kPrimaryColor,
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: l10n.t('Full name', 'الاسم الكامل'),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: l10n.t('Phone number', 'رقم الهاتف'),
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _language,
            decoration: InputDecoration(labelText: l10n.language),
            items: const [
              DropdownMenuItem(value: 'en', child: Text('English')),
              DropdownMenuItem(value: 'ar', child: Text('العربية')),
            ],
            onChanged: (v) => setState(() => _language = v ?? 'en'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            AuthMessageBanner(message: _error!),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.t('Save changes', 'حفظ التغييرات')),
          ),
        ],
      ),
    );
  }
}
