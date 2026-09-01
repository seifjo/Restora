/// Shared formatting helpers.
library;

import 'package:intl/intl.dart';

final _currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

String formatMoney(double amount) => _currency.format(amount);

/// Short customer-facing order tag: the last four digits of the 12-digit
/// reference, e.g. `#4821`. Falls back to the restaurant's own order number for
/// orders created before references existed.
String orderTag(String? reference, int orderNumber) {
  final digits = reference?.replaceAll(RegExp(r'\D'), '') ?? '';
  if (digits.length >= 4) {
    return '#${digits.substring(digits.length - 4)}';
  }
  return '#$orderNumber';
}

String formatDateTime(DateTime dt) =>
    DateFormat('MMM d, y • h:mm a').format(dt.toLocal());
