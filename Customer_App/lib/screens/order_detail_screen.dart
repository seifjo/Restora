import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:flutter/material.dart';
import 'package:restora_customer/widgets/app_toast.dart';
import 'package:restora_customer/config.dart';
import 'package:restora_customer/l10n/app_localizations.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:restora_customer/screens/support_chat_screen.dart';
import 'package:restora_customer/services/catalog_service.dart';
import 'package:restora_customer/services/order_service.dart';
import 'package:restora_customer/services/payment_gateway_service.dart';
import 'package:restora_customer/services/support_service.dart';
import 'package:restora_customer/utils/app_errors.dart';
import 'package:restora_customer/utils/format.dart';
import 'package:restora_customer/utils/storage_urls.dart';
import 'package:restora_customer/widgets/app_state_view.dart';
import 'package:restora_customer/widgets/delivery_tracking_card.dart';
import 'package:restora_customer/widgets/order_chat_card.dart';
import 'package:restora_customer/widgets/restaurant_cards.dart';
import 'package:restora_customer/widgets/visual_widgets.dart';

class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen>
    with SingleTickerProviderStateMixin {
  final _orders = OrderService();
  final _catalog = CatalogService();
  CustomerOrder? _order;
  RestaurantSummary? _restaurant;
  List<OrderStatusEvent> _timeline = [];
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _riderLocation;
  String? _error;
  Timer? _timer;
  late AnimationController _enterCtrl;
  late Animation<double> _fadeIn;
  late Animation<Offset> _slideUp;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _fadeIn = CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOut);
    _slideUp = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOutCubic));
    _load();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _enterCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final order = await _orders.fetchOrder(widget.orderId);
      if (order == null) {
        if (!mounted) return;
        setState(() => _error = 'Order not found.');
        return;
      }
      final results = await Future.wait([
        _orders.fetchStatusTimeline(widget.orderId),
        _orders.fetchOrderItems(widget.orderId),
        _catalog.fetchRestaurant(order.restaurantId),
      ]);
      if (!mounted) return;
      Map<String, dynamic>? riderLoc;
      if (order.riderId != null && order.isOutForDelivery) {
        riderLoc = await _orders.fetchRiderLocation(order.riderId!);
      }
      if (!mounted) return;
      final firstLoad = _order == null;
      setState(() {
        _order = order;
        _timeline = results[0] as List<OrderStatusEvent>;
        _items = results[1] as List<Map<String, dynamic>>;
        _restaurant = results[2] as RestaurantSummary?;
        _riderLocation = riderLoc;
        _error = null;
      });
      if (firstLoad) {
        _enterCtrl.forward(from: 0);
      }
    } catch (e) {
      if (!mounted) return;
      if (!silent || _order == null) {
        setState(() => _error = friendlyAppError(e));
      }
    }
  }

  Color _statusColor(String status) => switch (status) {
        'pending' => kAccentOrange,
        'confirmed' || 'preparing' => kPrimaryColor,
        'rejected' || 'cancelled' => Colors.redAccent,
        'delivered' || 'completed' => kAccentGreen,
        _ => kTextSecondary,
      };

  @override
  Widget build(BuildContext context) {
    if (_error != null && _order == null) {
      return Scaffold(
        appBar: AppBar(),
        body: AppStateView.error(
          message: _error!,
          onAction: () {
            setState(() => _error = null);
            _load();
          },
        ),
      );
    }
    if (_order == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const AppStateView.loading(),
      );
    }

    final order = _order!;
    final restaurant = _restaurant;

    return Scaffold(
      backgroundColor: kLightScaffold,
      body: RefreshIndicator(
        onRefresh: () => _load(),
        color: kPrimaryColor,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              expandedHeight: 200,
              pinned: true,
              stretch: true,
              backgroundColor: kPrimaryColor,
              foregroundColor: Colors.white,
              flexibleSpace: FlexibleSpaceBar(
                title: Text(
                  'Order ${order.shortTag}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (restaurant?.coverImage != null)
                      Image.network(
                        cacheBustedUrl(
                          restaurant!.coverImage,
                          updatedAt: restaurant.updatedAt,
                        ),
                        fit: BoxFit.cover,
                        color: Colors.black.withValues(alpha: 0.35),
                        colorBlendMode: BlendMode.darken,
                        errorBuilder: (_, __, ___) => _headerGradient(),
                      )
                    else
                      _headerGradient(),
                    Positioned(
                      left: 20,
                      bottom: 52,
                      child: Row(
                        children: [
                          RestaurantLogo(restaurant: restaurant ?? RestaurantSummary(id: order.restaurantId, name: 'Restaurant'), size: 48, radius: 12),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                restaurant?.name ?? 'Your order',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                ),
                              ),
                              Text(
                                formatDateTime(order.createdAt),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: FadeTransition(
                opacity: _fadeIn,
                child: SlideTransition(
                  position: _slideUp,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _StatusHeroCard(
                          status: order.status,
                          color: _statusColor(order.status),
                          total: order.total,
                          deliveryAddress: order.deliveryAddress,
                        ),
                        if (_riderLocation != null &&
                            order.isOutForDelivery) ...[
                          const SizedBox(height: 16),
                          DeliveryTrackingCard(
                            location: _riderLocation!,
                          ),
                        ],
                        if (order.orderType == 'delivery' &&
                            order.riderId != null &&
                            !const {
                              'cancelled',
                              'rejected',
                              'refunded',
                            }.contains(order.status)) ...[
                          const SizedBox(height: 16),
                          OrderChatCard(
                            orderId: order.id,
                            customerId:
                                Supabase.instance.client.auth.currentUser!.id,
                          ),
                        ],
                        const SizedBox(height: 16),
                        _PaymentCard(orderId: order.id),
                        const SizedBox(height: 16),
                        _SupportCard(order: order),
                        const SizedBox(height: 24),
                        const Text(
                          'Live timeline',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: kTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _TimelineSection(
                          timeline: _timeline,
                          currentStatus: order.status,
                          statusColor: _statusColor,
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'Your items',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: kTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ..._items.asMap().entries.map((entry) {
                          final i = entry.key;
                          final item = entry.value;
                          return TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: Duration(milliseconds: 350 + i * 80),
                            curve: Curves.easeOutCubic,
                            builder: (_, value, child) => Opacity(
                              opacity: value,
                              child: Transform.translate(
                                offset: Offset(0, 16 * (1 - value)),
                                child: child,
                              ),
                            ),
                            child: _ItemTile(item: item),
                          );
                        }),
                        const SizedBox(height: 32),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerGradient() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kPrimaryColor, Color(0xFF8B7CF6)],
        ),
      ),
    );
  }
}

class _StatusHeroCard extends StatelessWidget {
  const _StatusHeroCard({
    required this.status,
    required this.color,
    required this.total,
    this.deliveryAddress,
  });

  final String status;
  final Color color;
  final double total;
  final String? deliveryAddress;

  @override
  Widget build(BuildContext context) {
    final isWaiting = status == 'pending';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: kLightSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (isWaiting) PulsingDot(color: color) else Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  AppLocalizations.of(context).orderStatus(status),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          if (isWaiting) ...[
            const SizedBox(height: 12),
            const ShimmerBar(height: 6, width: double.infinity),
            const SizedBox(height: 6),
            Text(
              'The restaurant will confirm your order shortly',
              style: TextStyle(color: kTextSecondary.withValues(alpha: 0.9), fontSize: 13),
            ),
          ],
          if (deliveryAddress != null) ...[
            const SizedBox(height: 14),
            Text(
              'Deliver to',
              style: TextStyle(fontSize: 12, color: kTextSecondary.withValues(alpha: 0.9)),
            ),
            const SizedBox(height: 4),
            Text(
              deliveryAddress!,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Total',
                style: TextStyle(fontSize: 14, color: kTextSecondary),
              ),
              Text(
                formatMoney(total),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: kTextPrimary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimelineSection extends StatelessWidget {
  const _TimelineSection({
    required this.timeline,
    required this.currentStatus,
    required this.statusColor,
  });

  final List<OrderStatusEvent> timeline;
  final String currentStatus;
  final Color Function(String) statusColor;

  @override
  Widget build(BuildContext context) {
    if (timeline.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: kLightSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kBorderLight),
        ),
        child: Row(
          children: [
            PulsingDot(color: statusColor(currentStatus)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                AppLocalizations.of(context).orderStatus(currentStatus),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kLightSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kBorderLight),
      ),
      child: Column(
        children: timeline.asMap().entries.map((entry) {
          final i = entry.key;
          final e = entry.value;
          final isLast = i == timeline.length - 1;
          final color = statusColor(e.status);
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: color.withValues(alpha: 0.4),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                    ),
                    if (!isLast)
                      Expanded(
                        child: Container(
                          width: 2,
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          color: kBorderLight,
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: isLast ? 0 : 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppLocalizations.of(context).orderStatus(e.status),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatDateTime(e.createdAt),
                          style: const TextStyle(
                            fontSize: 12,
                            color: kTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final qty = (item['quantity'] as num?)?.toInt() ?? 1;
    final name = item['product_name'] as String? ?? 'Item';
    final total = (item['total_price'] as num?)?.toDouble() ?? 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kLightSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorderLight),
      ),
      child: Row(
        children: [
          LetterAvatar(label: name, size: 44, radius: 10),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Qty $qty',
                  style: const TextStyle(fontSize: 12, color: kTextSecondary),
                ),
              ],
            ),
          ),
          Text(
            formatMoney(total),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// Opens a support conversation with this order already attached, so the
/// customer never has to re-explain which order they mean.
/// Payment state for the order, with a retry when a card payment was started
/// but not completed. Hidden entirely for cash orders and settled payments.
class _PaymentCard extends StatefulWidget {
  const _PaymentCard({required this.orderId});

  final String orderId;

  @override
  State<_PaymentCard> createState() => _PaymentCardState();
}

class _PaymentCardState extends State<_PaymentCard> {
  final _gateway = PaymentGatewayService();

  OrderPaymentState? _payment;
  bool _loading = true;
  bool _paying = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final state = await _gateway.fetchOrderPayment(widget.orderId);
    if (!mounted) return;
    setState(() {
      _payment = state;
      _loading = false;
    });
  }

  Future<void> _pay() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _paying = true);
    final result = await _gateway.payForOrder(orderId: widget.orderId);
    if (!mounted) return;
    setState(() => _paying = false);

    if (result.success) {
      // The webhook settles the charge, which can trail the sheet closing.
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      AppToast.success(context, l10n.t('Payment received', 'تم استلام الدفع'));
      return;
    }

    if (result.cancelled) return;
    AppToast.error(
      context,
      result.errorMessage ?? l10n.t('Payment failed', 'فشل الدفع'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final payment = _payment;

    if (_loading || payment == null) return const SizedBox.shrink();
    // Cash and pay-on-delivery orders are settled with the rider, so there is
    // nothing for this card to say about them.
    if (payment.provider == null) return const SizedBox.shrink();

    if (payment.isPaid) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.verified_rounded, color: Colors.green),
          title: Text(l10n.t('Paid', 'مدفوع')),
          subtitle: Text(formatMoney(payment.amount)),
        ),
      );
    }

    return Card(
      color: Colors.orange.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.schedule_rounded, color: Colors.deepOrange),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.t('Awaiting payment', 'في انتظار الدفع'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  formatMoney(payment.amount),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              payment.failureReason ??
                  l10n.t(
                    'Your order is placed. Complete the payment to confirm it.',
                    'تم إنشاء طلبك. أكمل الدفع لتأكيده.',
                  ),
              style: const TextStyle(fontSize: 12.5, color: kTextSecondary),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _paying ? null : _pay,
              icon: _paying
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.lock_outline, size: 18),
              label: Text(l10n.t('Pay now', 'ادفع الآن')),
            ),
          ],
        ),
      ),
    );
  }
}

class _SupportCard extends StatefulWidget {
  const _SupportCard({required this.order});

  final CustomerOrder order;

  @override
  State<_SupportCard> createState() => _SupportCardState();
}

class _SupportCardState extends State<_SupportCard> {
  final _support = SupportService();
  bool _busy = false;

  Future<void> _openSupport() async {
    final customerId = Supabase.instance.client.auth.currentUser?.id;
    if (customerId == null || _busy) return;

    setState(() => _busy = true);
    try {
      final conversationId = await _support.openConversation(
        customerId: customerId,
        subject: 'Order ${widget.order.shortTag}',
        orderId: widget.order.id,
        categoryKey: 'order_issue',
      );
      if (!mounted || conversationId.isEmpty) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SupportChatScreen(
            conversationId: conversationId,
            customerId: customerId,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyAppError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      child: ListTile(
        onTap: _busy ? null : _openSupport,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: kPrimaryColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(11),
          ),
          child: const Icon(
            Icons.support_agent_rounded,
            color: kPrimaryColor,
            size: 21,
          ),
        ),
        title: Text(
          l10n.t('Need help with this order?', 'محتاج مساعدة في الطلب؟'),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
        ),
        subtitle: Text(
          l10n.t(
            'Chat with support about order ${widget.order.shortTag}',
            'تواصل مع الدعم بخصوص الطلب رقم ${widget.order.orderNumber}',
          ),
          style: const TextStyle(fontSize: 12, color: kTextSecondary),
        ),
        trailing: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right_rounded, color: kTextSecondary),
      ),
    );
  }
}
