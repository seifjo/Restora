import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/cart_models.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/services/cart_service.dart';
import 'package:restora_customer/services/catalog_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/utils/format.dart';
import 'package:restora_customer/widgets/favourite_heart.dart';

class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({
    super.key,
    required this.restaurant,
    required this.product,
  });

  final RestaurantSummary restaurant;
  final ProductSummary product;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final _catalog = CatalogService();
  late Future<List<ProductOption>> _optionsFuture;
  final Map<String, Set<String>> _selected = {};
  int _qty = 1;
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _optionsFuture = _catalog.fetchProductOptions(widget.product.id);
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  List<SelectedModifier> _buildModifiers(List<ProductOption> options) {
    final out = <SelectedModifier>[];
    for (final opt in options) {
      if (_selected[opt.groupName]?.contains(opt.id) ?? false) {
        out.add(SelectedModifier(
          optionId: opt.id,
          groupName: opt.groupName,
          name: opt.name,
          priceAdjustment: opt.priceAdjustment,
        ));
      }
    }
    return out;
  }

  double _lineTotal(List<ProductOption> options) {
    final mods = _buildModifiers(options);
    final modTotal = mods.fold(0.0, (s, m) => s + m.priceAdjustment);
    return (widget.product.effectivePrice + modTotal) * _qty;
  }

  void _addToCart(List<ProductOption> options) {
    final cart = context.read<CartService>();
    try {
      cart.setRestaurant(widget.restaurant);
      cart.addProduct(
        product: widget.product,
        modifiers: _buildModifiers(options),
        quantity: _qty,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      );
      final l10n = AppLocalizations.of(context);
      final navigator = Navigator.of(context);
      AppToast.success(
        context,
        l10n.t('Added to cart', 'تمت الإضافة للسلة'),
      );
      navigator.pop();
    } catch (e) {
      AppToast.error(context, friendlyAppError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.product.name),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12, top: 4, bottom: 4),
            child: FavouriteHeart(
              product: widget.product,
              restaurantName: widget.restaurant.name,
              size: 22,
            ),
          ),
        ],
      ),
      body: FutureBuilder<List<ProductOption>>(
        future: _optionsFuture,
        builder: (context, snap) {
          final options = snap.data ?? [];
          final grouped = <String, List<ProductOption>>{};
          for (final o in options) {
            grouped.putIfAbsent(o.groupName, () => []).add(o);
          }
          for (final entry in grouped.entries) {
            _selected.putIfAbsent(entry.key, () => {});
            if (_selected[entry.key]!.isEmpty) {
              for (final o in entry.value) {
                if (o.isDefault) _selected[entry.key]!.add(o.id);
              }
            }
          }

          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (widget.product.imageUrl != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          widget.product.imageUrl!,
                          height: 200,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      widget.product.name,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(formatMoney(widget.product.effectivePrice),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.greenAccent,
                        )),
                    if (widget.product.description != null) ...[
                      const SizedBox(height: 12),
                      Text(widget.product.description!),
                    ],
                    for (final entry in grouped.entries) ...[
                      const SizedBox(height: 24),
                      Text(
                        entry.key,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      ...entry.value.map((o) => CheckboxListTile(
                            value: _selected[entry.key]?.contains(o.id) ?? false,
                            onChanged: (v) {
                              setState(() {
                                if (v == true) {
                                  _selected[entry.key]!.add(o.id);
                                } else {
                                  _selected[entry.key]!.remove(o.id);
                                }
                              });
                            },
                            title: Text(o.name),
                            subtitle: o.priceAdjustment > 0
                                ? Text('+${formatMoney(o.priceAdjustment)}')
                                : null,
                          )),
                    ],
                    const SizedBox(height: 16),
                    TextField(
                      controller: _notes,
                      decoration: InputDecoration(
                        labelText: l10n.t(
                          'Special instructions (optional)',
                          'تعليمات خاصة (اختياري)',
                        ),
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        IconButton(
                          onPressed:
                              _qty > 1 ? () => setState(() => _qty--) : null,
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text('$_qty', style: const TextStyle(fontSize: 18)),
                        IconButton(
                          onPressed: () => setState(() => _qty++),
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    onPressed: snap.connectionState == ConnectionState.waiting
                        ? null
                        : () => _addToCart(options),
                    child: Text(
                      l10n.t(
                        'Add to cart • ${formatMoney(_lineTotal(options))}',
                        'أضف للسلة • ${formatMoney(_lineTotal(options))}',
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
