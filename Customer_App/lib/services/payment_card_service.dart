/// Saved cards, stored as Stripe references on the backend.
///
/// This app never sees or stores a card number: adding a card happens inside
/// Stripe's sheet, and the backend keeps only the brand, last four digits and
/// expiry so the card can be shown in a list.
library;

import 'package:restora_customer/config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SavedCard {
  const SavedCard({
    required this.id,
    required this.brand,
    required this.last4,
    required this.isDefault,
    required this.isExpired,
    this.expMonth,
    this.expYear,
    this.funding,
    this.country,
    this.label,
  });

  factory SavedCard.fromMap(Map<String, dynamic> m) => SavedCard(
        id: m['id']?.toString() ?? '',
        brand: (m['brand']?.toString() ?? 'card').toLowerCase(),
        last4: m['last4']?.toString() ?? '••••',
        isDefault: m['is_default'] == true,
        isExpired: m['is_expired'] == true,
        expMonth: (m['exp_month'] as num?)?.toInt(),
        expYear: (m['exp_year'] as num?)?.toInt(),
        funding: m['funding']?.toString(),
        country: m['country']?.toString(),
        label: m['label']?.toString(),
      );

  final String id;
  final String brand;
  final String last4;
  final bool isDefault;
  final bool isExpired;
  final int? expMonth;
  final int? expYear;
  final String? funding;
  final String? country;
  final String? label;

  String get display => '•••• $last4';

  /// Brand as customers recognise it, since Stripe returns lowercase keys.
  String get brandLabel {
    switch (brand) {
      case 'visa':
        return 'Visa';
      case 'mastercard':
        return 'Mastercard';
      case 'amex':
        return 'American Express';
      case 'discover':
        return 'Discover';
      case 'jcb':
        return 'JCB';
      case 'diners':
        return 'Diners Club';
      case 'unionpay':
        return 'UnionPay';
      default:
        return 'Card';
    }
  }

  String? get expiry {
    if (expMonth == null || expYear == null) return null;
    final mm = expMonth!.toString().padLeft(2, '0');
    final yy = (expYear! % 100).toString().padLeft(2, '0');
    return '$mm/$yy';
  }
}

class PaymentCardService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<List<SavedCard>> fetchCards() async {
    final result = await withTimeout(_client.rpc('list_my_payment_methods'));
    if (result is! Map) return const [];
    final rows = (result['payment_methods'] as List? ?? const [])
        .map((e) => SavedCard.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
    return rows;
  }

  Future<void> setDefault(String id) async {
    await withTimeout(
      _client.rpc('set_default_payment_method', params: {'p_id': id}),
    );
  }

  Future<void> deleteCard(String id) async {
    await withTimeout(
      _client.rpc('delete_my_payment_method', params: {'p_id': id}),
    );
  }
}
