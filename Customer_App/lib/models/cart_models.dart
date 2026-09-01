/// Shopping cart state models.
library;

class SelectedModifier {
  SelectedModifier({
    required this.optionId,
    required this.groupName,
    required this.name,
    required this.priceAdjustment,
  });

  factory SelectedModifier.fromJson(Map<String, dynamic> j) => SelectedModifier(
        optionId: j['option_id'] as String,
        groupName: j['group_name'] as String,
        name: j['name'] as String,
        priceAdjustment: (j['price_adjustment'] as num).toDouble(),
      );

  final String optionId;
  final String groupName;
  final String name;
  final double priceAdjustment;

  Map<String, dynamic> toJson() => {
        'option_id': optionId,
        'group_name': groupName,
        'name': name,
        'price_adjustment': priceAdjustment,
      };
}

class CartLine {
  CartLine({
    required this.productId,
    required this.productName,
    required this.unitPrice,
    this.imageUrl,
    this.quantity = 1,
    this.modifiers = const [],
    this.notes,
  });

  factory CartLine.fromJson(Map<String, dynamic> j) => CartLine(
        productId: j['product_id'] as String,
        productName: j['product_name'] as String,
        unitPrice: (j['unit_price'] as num).toDouble(),
        imageUrl: j['image_url'] as String?,
        quantity: (j['quantity'] as num?)?.toInt() ?? 1,
        modifiers: (j['modifiers'] as List? ?? [])
            .map((m) => SelectedModifier.fromJson(Map<String, dynamic>.from(m as Map)))
            .toList(),
        notes: j['notes'] as String?,
      );

  final String productId;
  final String productName;
  final double unitPrice;

  /// Kept on the line so the cart can show the item's photo without refetching
  /// the menu; the cart is restored from local storage between sessions.
  final String? imageUrl;
  int quantity;
  List<SelectedModifier> modifiers;
  String? notes;

  double get modifierTotal =>
      modifiers.fold(0.0, (s, m) => s + m.priceAdjustment);

  double get lineTotal => (unitPrice + modifierTotal) * quantity;

  Map<String, dynamic> toCheckoutJson() => {
        'product_id': productId,
        'quantity': quantity,
        'modifier_total': modifierTotal,
        'modifiers': modifiers
            .map((m) => {
                  'id': m.optionId,
                  'group': m.groupName,
                  'name': m.name,
                  'price': m.priceAdjustment,
                })
            .toList(),
        'notes': notes,
      };

  Map<String, dynamic> toJson() => {
        'product_id': productId,
        'product_name': productName,
        'unit_price': unitPrice,
        'image_url': imageUrl,
        'quantity': quantity,
        'modifiers': modifiers.map((m) => m.toJson()).toList(),
        'notes': notes,
      };

  String get key =>
      '$productId|${modifiers.map((m) => m.optionId).join(",")}|${notes ?? ""}';
}
