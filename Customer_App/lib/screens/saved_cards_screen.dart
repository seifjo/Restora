import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/services/payment_card_service.dart';
import 'package:restora_customer/services/payment_gateway_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/widgets/app_state_view.dart';

class SavedCardsScreen extends StatefulWidget {
  const SavedCardsScreen({super.key});

  @override
  State<SavedCardsScreen> createState() => _SavedCardsScreenState();
}

class _SavedCardsScreenState extends State<SavedCardsScreen> {
  final _service = PaymentCardService();
  final _gateway = PaymentGatewayService();

  List<SavedCard> _cards = const [];
  bool _loading = true;
  bool _adding = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _service.fetchCards();
      if (!mounted) return;
      setState(() {
        _cards = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyAppError(e);
      });
    }
  }

  /// Card entry happens inside Stripe's sheet, so nothing sensitive is typed
  /// into this app.
  Future<void> _addCard() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _adding = true);
    final result = await _gateway.addCard();
    if (!mounted) return;
    setState(() => _adding = false);

    if (result.success) {
      // The card is recorded before addCard returns, so the list is accurate
      // straight away without waiting on webhook delivery.
      await _reload();
      if (!mounted) return;
      AppToast.success(context, l10n.t('Card saved', 'تم حفظ البطاقة'));
      return;
    }

    if (result.cancelled) return;
    AppToast.error(
      context,
      result.errorMessage ??
          l10n.t('Could not add card', 'لم نتمكن من إضافة البطاقة'),
    );
  }

  Future<void> _setDefault(SavedCard card) async {
    final l10n = AppLocalizations.of(context);
    try {
      await _service.setDefault(card.id);
      await _reload();
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyAppError(e));
    }
    if (!mounted) return;
    AppToast.success(
      context,
      l10n.t('Default card updated', 'تم تحديث البطاقة الأساسية'),
    );
  }

  Future<void> _delete(SavedCard card) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.t('Remove card?', 'إزالة البطاقة؟')),
        content: Text(
          l10n.t(
            'Remove the ${card.brandLabel} ending ${card.last4}? You can add '
                'it again at any time.',
            'إزالة بطاقة ${card.brandLabel} المنتهية بـ ${card.last4}؟ '
                'يمكنك إضافتها مرة أخرى في أي وقت.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _service.deleteCard(card.id);
      await _reload();
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyAppError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final canAdd = _gateway.isOnlineEnabled;

    return Scaffold(
      backgroundColor: kLightScaffold,
      appBar: AppBar(title: Text(l10n.savedCards)),
      floatingActionButton: canAdd
          ? FloatingActionButton.extended(
              backgroundColor: kPrimaryColor,
              onPressed: _adding ? null : _addCard,
              icon: _adding
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.add),
              label: Text(l10n.addNewCard),
            )
          : null,
      body: _body(l10n, canAdd),
    );
  }

  Widget _body(AppLocalizations l10n, bool canAdd) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_error != null) {
      return AppStateView.error(message: _error, onAction: _reload);
    }

    if (!canAdd) {
      return AppStateView.empty(
        title: l10n.t('Card payments unavailable',
            'الدفع بالبطاقة غير متاح'),
        message: l10n.t(
          'Online card payment is not set up yet. You can still pay with cash '
              'on delivery.',
          'الدفع الإلكتروني غير مفعل حاليًا. يمكنك الدفع نقدًا عند التوصيل.',
        ),
      );
    }

    if (_cards.isEmpty) {
      return AppStateView.empty(
        title: l10n.noSavedCards,
        message: l10n.t(
          'Add a card to check out faster. Your details are held securely by '
              'our payment provider, never by this app.',
          'أضف بطاقة لإتمام الدفع بسرعة. بياناتك محفوظة بأمان عند مزود الدفع '
              'وليست في هذا التطبيق.',
        ),
        actionLabel: l10n.addNewCard,
        onAction: _addCard,
      );
    }

    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          for (final card in _cards) ...[
            _CardTile(
              card: card,
              onSetDefault: card.isDefault ? null : () => _setDefault(card),
              onDelete: () => _delete(card),
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.lock_outline, size: 15, color: kTextSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.t(
                    'Cards are stored by our payment provider. This app only '
                        'keeps the brand and last four digits.',
                    'البطاقات محفوظة عند مزود الدفع. هذا التطبيق يحتفظ فقط '
                        'بنوع البطاقة وآخر أربعة أرقام.',
                  ),
                  style: const TextStyle(fontSize: 11.5, color: kTextSecondary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A card presented the way customers expect to see one: brand, masked number
/// and expiry, with the default clearly marked.
class _CardTile extends StatelessWidget {
  const _CardTile({
    required this.card,
    required this.onSetDefault,
    required this.onDelete,
  });

  final SavedCard card;
  final VoidCallback? onSetDefault;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: card.isExpired
              ? [Colors.grey.shade400, Colors.grey.shade600]
              : _brandColors(card.brand),
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                card.brandLabel,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              const SizedBox(width: 8),
              if (card.isDefault)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    l10n.defaultCard,
                    style: const TextStyle(color: Colors.white, fontSize: 10.5),
                  ),
                ),
              const Spacer(),
              PopupMenuButton<String>(
                iconColor: Colors.white,
                onSelected: (action) {
                  if (action == 'default') onSetDefault?.call();
                  if (action == 'delete') onDelete();
                },
                itemBuilder: (_) => [
                  if (onSetDefault != null)
                    PopupMenuItem(
                      value: 'default',
                      child: Text(l10n.setDefault),
                    ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(l10n.delete),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            card.display,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.5,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (card.expiry != null)
                Text(
                  '${l10n.expiry}  ${card.expiry}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 12,
                  ),
                ),
              const Spacer(),
              if (card.isExpired)
                Text(
                  l10n.t('Expired', 'منتهية'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<Color> _brandColors(String brand) {
    switch (brand) {
      case 'visa':
        return [const Color(0xFF1A1F71), const Color(0xFF2A4DB8)];
      case 'mastercard':
        return [const Color(0xFFB8501A), const Color(0xFFE8A33D)];
      case 'amex':
        return [const Color(0xFF016FD0), const Color(0xFF3FA9F5)];
      default:
        return [kPrimaryColor, kPrimaryColor.withValues(alpha: 0.7)];
    }
  }
}
