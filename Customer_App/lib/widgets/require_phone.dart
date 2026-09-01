import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/customer_account_service.dart';
import 'package:restora_customer/utils/app_errors.dart';

/// A phone number is mandatory before an order can be placed — the restaurant
/// and the rider both need a way to reach the customer.
///
/// Returns `true` once a usable phone number is on the account, either because
/// one was already stored or because the customer just saved one.
Future<bool> ensureCustomerPhone(BuildContext context) async {
  final service = CustomerAccountService();

  String? existing;
  try {
    existing = await service.fetchPhone();
  } catch (e) {
    if (!context.mounted) return false;
    AppToast.error(context, friendlyAppError(e));
    return false;
  }

  if (isValidPhone(existing)) return true;
  if (!context.mounted) return false;

  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _PhoneRequiredDialog(),
  );
  return saved == true;
}

/// Minimum viable phone number: digits only, long enough to dial.
bool isValidPhone(String? value) {
  final digits = (value ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  return digits.length >= 8;
}

class _PhoneRequiredDialog extends StatefulWidget {
  const _PhoneRequiredDialog();

  @override
  State<_PhoneRequiredDialog> createState() => _PhoneRequiredDialogState();
}

class _PhoneRequiredDialogState extends State<_PhoneRequiredDialog> {
  final _controller = TextEditingController();
  final _service = CustomerAccountService();

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final phone = _controller.text.trim();

    if (!isValidPhone(phone)) {
      setState(() => _error = l10n.t(
            'Enter a valid phone number so we can reach you.',
            'أدخل رقم هاتف صحيح حتى نتمكن من التواصل معك.',
          ));
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _service.savePhone(phone);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyAppError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return AlertDialog(
      title: Text(l10n.t('Add your phone number', 'أضف رقم هاتفك')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.t(
              'We need a phone number before your first order. The '
              'restaurant and your rider use it to reach you about the '
              'delivery.',
              'نحتاج رقم هاتف قبل إتمام طلبك. يستخدمه المطعم والمندوب '
              'للتواصل معك بخصوص التوصيل.',
            ),
            style: const TextStyle(fontSize: 13.5, height: 1.45),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.phone,
            autofocus: true,
            enabled: !_saving,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: l10n.t('Phone number', 'رقم الهاتف'),
              prefixIcon: const Icon(Icons.phone_outlined),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.t('Save and continue', 'حفظ ومتابعة')),
        ),
      ],
    );
  }
}
