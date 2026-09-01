import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/screens/checkout_screen.dart';
import 'package:restora_customer/models/cart_models.dart';
import 'package:restora_customer/services/cart_service.dart';
import 'package:restora_customer/utils/app_images.dart';
import 'package:restora_customer/utils/format.dart';
import 'package:restora_customer/utils/storage_urls.dart';
import 'package:restora_customer/widgets/app_state_view.dart';
import 'package:restora_customer/widgets/visual_widgets.dart';

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartService>();
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('Your cart', 'سلتك'))),
      body: cart.isEmpty
          ? AppStateView.empty(
              title: l10n.t('Your cart is empty', 'سلتك فاضية'),
              message: l10n.t(
                'Browse restaurants and add something tasty to get started.',
                'اتفرج على المطاعم وضيف حاجة حلوة تبدأ بيها.',
              ),
              imageAsset: AppImages.heroOrder,
            )
          : Column(
              children: [
                if (cart.restaurantName != null)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      l10n.t(
                        'From ${cart.restaurantName}',
                        'من ${cart.restaurantName}',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: cart.lines.length,
                    itemBuilder: (context, i) {
                      final line = cart.lines[i];
                      return Card(
                        child: ListTile(
                          leading: _LineThumb(line: line),
                          title: Text(line.productName),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (line.modifiers.isNotEmpty)
                                Text(
                                  line.modifiers.map((m) => m.name).join(', '),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              Text(formatMoney(line.lineTotal)),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove),
                                onPressed: () => cart.updateQuantity(
                                  line,
                                  line.quantity - 1,
                                ),
                              ),
                              Text('${line.quantity}'),
                              IconButton(
                                icon: const Icon(Icons.add),
                                onPressed: () => cart.updateQuantity(
                                  line,
                                  line.quantity + 1,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => cart.removeLine(line),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(l10n.t('Subtotal', 'الإجمالي الفرعي')),
                            Text(
                              formatMoney(cart.subtotal),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const CheckoutScreen(),
                              ),
                            );
                          },
                          child: Text(
                            l10n.t('Proceed to checkout', 'إتمام الطلب'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Item photo for a cart line, falling back to the item's initial when the
/// menu item has no picture uploaded.
class _LineThumb extends StatelessWidget {
  const _LineThumb({required this.line});

  final CartLine line;

  @override
  Widget build(BuildContext context) {
    final url = cacheBustedProductUrl(line.imageUrl);
    return LetterAvatar(
      label: line.productName,
      size: 48,
      radius: 10,
      imageUrl: url.isEmpty ? null : url,
    );
  }
}
