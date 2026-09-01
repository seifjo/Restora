import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/screens/order_detail_screen.dart';
import 'package:restora_customer/services/address_service.dart';
import 'package:restora_customer/services/cart_service.dart';
import 'package:restora_customer/services/checkout_service.dart';
import 'package:restora_customer/services/customer_account_service.dart';
import 'package:restora_customer/services/payment_gateway_service.dart';
import 'package:restora_customer/services/voucher_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/utils/checkout_errors.dart';
import 'package:restora_customer/utils/format.dart';
import 'package:restora_customer/widgets/require_phone.dart';
import 'package:restora_customer/widgets/voucher_card.dart';

extension _FirstOrNull<E> on Iterable<E> {
  E? get firstOrNull {
    final it = iterator;
    if (it.moveNext()) return it.current;
    return null;
  }
}

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _checkout = CheckoutService();
  final _addressService = AddressService();
  final _gateway = PaymentGatewayService();
  final _account = CustomerAccountService();
  final _voucherService = VoucherService();
  final _notes = TextEditingController();
  final _coupon = TextEditingController();

  List<CustomerAddress> _addresses = [];
  List<CustomerVoucher> _myVouchers = [];
  CustomerAddress? _selectedAddress;
  String _paymentMethod = 'cash';
  bool _loading = false;
  String? _error;
  String? _couponMessage;
  double? _couponDiscount;

  /// A contact number is mandatory before an order can be placed.
  String? _phone;
  bool _phoneChecked = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _notes.dispose();
    _coupon.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    // Read before the first await so no BuildContext is used across a gap.
    final cartRestaurantId = context.read<CartService>().restaurantId;

    final list = await _addressService.fetchAddresses();
    if (!mounted) return;
    setState(() {
      _addresses = list;
      _selectedAddress = list.where((a) => a.isDefault).firstOrNull ??
          (list.isNotEmpty ? list.first : null);
    });

    String? phone;
    try {
      phone = await _account.fetchPhone();
    } catch (_) {
      // Leave it unknown; the hard check before placing the order still runs.
      phone = null;
    }
    // Vouchers are a convenience on top of the manual code field, so a
    // failure here must not block checkout.
    try {
      final vouchers = await _voucherService.fetchVouchers();
      if (mounted) {
        setState(() {
          _myVouchers = vouchers
              .where((v) =>
                  v.isUsable &&
                  (v.restaurantId == null ||
                      v.restaurantId == cartRestaurantId))
              .toList();
        });
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _phone = phone;
      _phoneChecked = true;
    });
  }

  /// Opens the mandatory phone prompt and refreshes local state on success.
  Future<bool> _resolvePhone() async {
    final ok = await ensureCustomerPhone(context);
    if (!ok) return false;
    try {
      final phone = await _account.fetchPhone();
      if (mounted) setState(() => _phone = phone);
    } catch (_) {
      // The number saved successfully; a refresh failure is not fatal.
    }
    return true;
  }

  /// Lets the customer pick a saved voucher instead of typing its code.
  Future<void> _pickVoucher() async {
    final l10n = AppLocalizations.of(context);
    final picked = await showModalBottomSheet<CustomerVoucher>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.t('Choose a voucher', 'اختر كوبون'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _myVouchers.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.pop(ctx, _myVouchers[i]),
                    child: VoucherCard(voucher: _myVouchers[i], compact: true),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );

    if (picked == null || !mounted) return;
    _coupon.text = picked.code;
    await _applyCoupon();
  }

  Future<void> _applyCoupon() async {
    final cart = context.read<CartService>();
    final code = _coupon.text.trim();
    if (code.isEmpty || cart.restaurantId == null) return;

    try {
      final result = await _checkout.validateCoupon(
        code: code,
        restaurantId: cart.restaurantId!,
        subtotal: cart.subtotal,
      );
      if (!mounted) return;
      if (result['is_valid'] == true) {
        cart.setCoupon(code);
        setState(() {
          _couponDiscount = (result['discount_amount'] as num?)?.toDouble();
          _couponMessage = AppLocalizations.of(context).t(
            'Coupon applied',
            'تم تطبيق الكوبون',
          );
        });
      } else {
        setState(() {
          _couponDiscount = null;
          _couponMessage = result['error_message'] as String? ??
              AppLocalizations.of(context).t(
                'Invalid coupon',
                'كوبون غير صالح',
              );
        });
      }
    } catch (e) {
      setState(() => _couponMessage = friendlyAppError(e));
    }
  }

  Future<void> _placeOrder() async {
    final cart = context.read<CartService>();
    final l10n = AppLocalizations.of(context);

    // The restaurant and rider need a way to reach the customer, so this is a
    // hard requirement rather than a nudge.
    if (!isValidPhone(_phone)) {
      final resolved = await _resolvePhone();
      if (!resolved) {
        if (mounted) {
          setState(() => _error = l10n.t(
                'Add a phone number to place your order.',
                'أضف رقم هاتف لإتمام طلبك.',
              ));
        }
        return;
      }
    }
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final payOnline = _paymentMethod == 'card_online';

      // The order is created first so the amount charged is the order total
      // computed by the backend — delivery fee, tax and discount included —
      // rather than a figure this screen guesses at.
      final orderResult = await _checkout.placeOrder(
        cart: cart,
        addressId: cart.orderType == 'delivery' ? _selectedAddress?.id : null,
        paymentMethod: payOnline ? 'card' : _paymentMethod,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        awaitingPayment: payOnline,
      );

      if (payOnline) {
        await _gateway.markOrderPaysOnline(orderResult.orderId);
        final result = await _gateway.payForOrder(orderId: orderResult.orderId);

        if (!result.success) {
          // The order was never announced to the restaurant, so discarding it
          // leaves nothing behind: a card order is only placed once paid.
          await _gateway.discardUnpaidOrder(orderResult.orderId);
          if (!mounted) return;
          setState(() {
            _error = result.cancelled
                ? l10n.t(
                    'Payment was not completed, so the order was not placed. '
                        'Your cart is still here — you can try again.',
                    'لم يكتمل الدفع، لذلك لم يتم إنشاء الطلب. سلتك ما زالت '
                        'موجودة — يمكنك المحاولة مرة أخرى.',
                  )
                : l10n.t(
                    'Payment failed, so the order was not placed. '
                        '${result.errorMessage ?? ''}',
                    'فشل الدفع، لذلك لم يتم إنشاء الطلب. '
                        '${result.errorMessage ?? ''}',
                  );
          });
          return;
        }
      }

      // Only cleared once the order is genuinely placed, so a failed card
      // payment does not cost the customer their basket.
      cart.clear();

      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => OrderDetailScreen(orderId: orderResult.orderId),
        ),
        (route) => route.isFirst,
      );
    } catch (e) {
      setState(() => _error = e is CheckoutException ? e.message : friendlyCheckoutError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartService>();
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.checkout)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'delivery',
                label: Text(l10n.t('Delivery', 'توصيل')),
              ),
              ButtonSegment(
                value: 'pickup',
                label: Text(l10n.t('Pickup', 'استلام')),
              ),
            ],
            selected: {cart.orderType},
            onSelectionChanged: (s) => cart.setOrderType(s.first),
          ),
          const SizedBox(height: 20),
          _contactCard(l10n),
          const SizedBox(height: 20),
          if (cart.orderType == 'delivery') ...[
            Text(
              l10n.t('Delivery address', 'عنوان التوصيل'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (_addresses.isEmpty)
              Text(l10n.t(
                'Add an address from your profile first.',
                'ضيف عنوان من حسابك الأول.',
              ))
            else
              ..._addresses.map((a) => RadioListTile<CustomerAddress>(
                    value: a,
                    groupValue: _selectedAddress,
                    onChanged: (v) => setState(() => _selectedAddress = v),
                    title: Text(a.label),
                    subtitle: Text(a.display),
                  )),
            const SizedBox(height: 16),
          ],
          Text(l10n.payment, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          RadioListTile<String>(
            value: 'cash',
            groupValue: _paymentMethod,
            onChanged: (v) => setState(() => _paymentMethod = v!),
            title: Text(l10n.payCash),
          ),
          RadioListTile<String>(
            value: 'card',
            groupValue: _paymentMethod,
            onChanged: (v) => setState(() => _paymentMethod = v!),
            title: Text(l10n.payCardDelivery),
          ),
          // Only offered when a payment provider is actually configured, so
          // the option is never a dead end.
          if (_gateway.isOnlineEnabled) ...[
            RadioListTile<String>(
              value: 'card_online',
              groupValue: _paymentMethod,
              onChanged: (v) => setState(() => _paymentMethod = v!),
              title: Text(l10n.paySavedCard),
              subtitle: Text(l10n.t(
                'Pay now — saved cards appear in the secure payment sheet',
                'ادفع الآن — بطاقاتك المحفوظة تظهر في نافذة الدفع الآمنة',
              )),
            ),
            if (_paymentMethod == 'card_online') ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.lock_outline,
                      size: 15, color: kTextSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.t(
                        'Card details are entered in our payment provider\'s '
                            'secure sheet and are never stored by this app.',
                        'تُدخل بيانات البطاقة في نافذة مزود الدفع الآمنة ولا '
                            'يحتفظ بها هذا التطبيق.',
                      ),
                      style: const TextStyle(
                        fontSize: 12,
                        color: kTextSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _coupon,
            decoration: InputDecoration(
              labelText: l10n.t('Coupon code', 'كود الخصم'),
              suffixIcon: IconButton(
                icon: const Icon(Icons.check),
                onPressed: _applyCoupon,
              ),
            ),
          ),
          if (_myVouchers.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _pickVoucher,
                icon: const Icon(Icons.local_activity_outlined, size: 18),
                label: Text(
                  l10n.t(
                    'Use one of my vouchers (${_myVouchers.length})',
                    'استخدم أحد كوبوناتي (${_myVouchers.length})',
                  ),
                ),
              ),
            ),
          if (_couponMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _couponMessage!,
                style: TextStyle(
                  color: _couponDiscount != null
                      ? Colors.greenAccent
                      : Colors.orangeAccent,
                ),
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _notes,
            decoration: InputDecoration(
              labelText: l10n.t('Order notes (optional)', 'ملاحظات الطلب (اختياري)'),
            ),
            maxLines: 2,
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(l10n.t('Subtotal', 'المجموع')),
              Text(formatMoney(cart.subtotal)),
            ],
          ),
          if (_couponDiscount != null) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(l10n.t('Coupon discount', 'خصم الكوبون')),
                Text('-${formatMoney(_couponDiscount!)}'),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, color: Colors.redAccent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _loading ||
                    (cart.orderType == 'delivery' && _selectedAddress == null)
                ? null
                : (_phoneChecked && !isValidPhone(_phone))
                    // Route straight to the prompt rather than dead-ending.
                    ? _resolvePhone
                    : _placeOrder,
            child: _loading
                ? SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  )
                : Text(l10n.placeOrder),
          ),
        ],
      ),
    );
  }

  /// Contact number block. Shown as a blocking requirement until a valid
  /// number is on the account, since orders cannot be placed without one.
  Widget _contactCard(AppLocalizations l10n) {
    final hasPhone = isValidPhone(_phone);

    if (!_phoneChecked) {
      return const SizedBox.shrink();
    }

    if (hasPhone) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kBorderLight),
        ),
        child: Row(
          children: [
            const Icon(Icons.phone_in_talk_outlined,
                size: 20, color: kPrimaryColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.t('Contact number', 'رقم التواصل'),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: kTextSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _phone!,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _loading ? null : _resolvePhone,
              child: Text(l10n.t('Change', 'تغيير')),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.phone_outlined,
                  size: 20, color: Colors.deepOrange),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.t('Phone number required', 'رقم الهاتف مطلوب'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      l10n.t(
                        'The restaurant and your rider need a way to reach '
                        'you before we can place the order.',
                        'يحتاج المطعم والمندوب طريقة للتواصل معك قبل إتمام الطلب.',
                      ),
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: kTextSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loading ? null : _resolvePhone,
            icon: const Icon(Icons.add_call, size: 18),
            label: Text(l10n.t('Add phone number', 'أضف رقم الهاتف')),
          ),
        ],
      ),
    );
  }
}
