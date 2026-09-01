import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:restora_rider/config.dart';
import 'package:restora_rider/order_stage.dart';
import 'package:restora_rider/screens/support_chat_screen.dart';
import 'package:restora_rider/services/support_service.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/utils/app_errors.dart';
import 'package:restora_rider/widgets/order_chat_card.dart';
import 'package:restora_rider/widgets/order_report_card.dart';
import 'package:restora_rider/widgets/restaurant_driver_chat_card.dart';
import 'package:restora_rider/widgets/status_flow.dart';

class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({
    super.key,
    required this.order,
    this.onPickup,
    this.onDelivered,
  });

  final Map<String, dynamic> order;
  final Future<void> Function()? onPickup;
  final Future<void> Function()? onDelivered;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  late Map<String, dynamic> _order;
  List<Map<String, dynamic>> _items = [];
  bool _loadingItems = true;
  bool _acting = false;

  @override
  void initState() {
    super.initState();
    _order = Map<String, dynamic>.from(widget.order);
    _load();
  }

  String? _fmt(dynamic iso) {
    if (iso == null) return null;
    final dt = DateTime.tryParse(iso.toString());
    if (dt == null) return null;
    return DateFormat('MMM d · HH:mm').format(dt.toLocal());
  }

  Map<String, String?> get _stamps => {
        'confirmed': _fmt(_order['created_at']),
        'preparing': null,
        'ready': _fmt(_order['assigned_at']),
        'out_for_delivery': _fmt(_order['picked_up_at']),
        'delivered': _fmt(_order['delivered_at']),
      };

  Future<void> _load() async {
    try {
      final orderRow = await withTimeout(
        Supabase.instance.client
            .from('orders')
            .select()
            .eq('id', _order['id'])
            .maybeSingle(),
      );
      final itemRows = await withTimeout(
        Supabase.instance.client
            .from('order_items')
            .select()
            .eq('order_id', _order['id'])
            .order('created_at'),
      );
      if (!mounted) return;
      setState(() {
        if (orderRow != null) {
          _order = Map<String, dynamic>.from(orderRow);
        }
        _items = List<Map<String, dynamic>>.from(itemRows as List);
        _loadingItems = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingItems = false);
    }
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      await action();
      await _load();
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = (_order['status'] as String?) ?? '';
    final stage = stageFor(status);
    final phone = _order['customer_phone'] as String?;
    final address = _order['delivery_address'] as String?;
    final name = _order['customer_name'] as String?;
    final total =
        '\$${(_order['total'] as num?)?.toStringAsFixed(2) ?? '0.00'}';

    final canPickup = status == 'ready' && widget.onPickup != null;
    final canDeliver =
        status == 'out_for_delivery' && widget.onDelivered != null;
    final waitingKitchen = status == 'confirmed' || status == 'preparing';

    return Scaffold(
      appBar: AppBar(
        title: Text('Order #${_order['order_number']}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(child: StatusBadge(status: status)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          // Hero next-step banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  stage.color.withValues(alpha: 0.28),
                  stage.color.withValues(alpha: 0.08),
                ],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: stage.color.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: stage.color,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(stage.icon, color: const Color(0xFF0F1419)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stage.title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        stage.subtitle,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  total,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    color: stage.color,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Vertical flow
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Delivery flow',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Follow each step from kitchen to customer',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  const SizedBox(height: 16),
                  StatusFlow(
                    current: status,
                    vertical: true,
                    timestamps: _stamps,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Customer / location
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Customer & location',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 14),
                  _InfoTile(
                    icon: Icons.person_rounded,
                    label: 'Customer',
                    value: name?.isNotEmpty == true ? name! : '—',
                  ),
                  _InfoTile(
                    icon: Icons.phone_rounded,
                    label: 'Phone',
                    value: phone?.isNotEmpty == true ? phone! : '—',
                    actions: phone?.isNotEmpty == true
                        ? [
                            IconButton(
                              tooltip: 'Copy',
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: phone!));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('Phone copied')),
                                );
                              },
                              icon: const Icon(Icons.copy, size: 18),
                            ),
                          ]
                        : null,
                  ),
                  if (address != null && address.isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color:
                            const Color(0xFF0D9488).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.location_on_rounded,
                              color: Color(0xFF2DD4BF)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Delivery location',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.white54,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  address,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    height: 1.35,
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy address',
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: address));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Address copied')),
                              );
                            },
                            icon: const Icon(Icons.copy, size: 18),
                          ),
                        ],
                      ),
                    ),
                  if ((_order['notes'] as String?)?.isNotEmpty == true) ...[
                    const SizedBox(height: 10),
                    _InfoTile(
                      icon: Icons.sticky_note_2_outlined,
                      label: 'Notes',
                      value: _order['notes'] as String,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!const {'cancelled', 'rejected', 'refunded'}.contains(status) &&
              RiderSession.instance.riderId != null) ...[
            const SizedBox(height: 12),
            OrderChatCard(
              orderId: _order['id'] as String,
              riderId: RiderSession.instance.riderId!,
            ),
            const SizedBox(height: 12),
            RestaurantDriverChatCard(
              orderId: _order['id'] as String,
              riderId: RiderSession.instance.riderId!,
            ),
            const SizedBox(height: 12),
            _SupportCard(
              orderId: _order['id'] as String,
              orderNumber: '${_order['order_number']}',
              riderId: RiderSession.instance.riderId!,
            ),
            const SizedBox(height: 12),
            OrderReportCard(
              orderId: _order['id'] as String,
              orderNumber: '${_order['order_number']}',
              riderId: RiderSession.instance.riderId!,
            ),
          ],
          const SizedBox(height: 16),

          Row(
            children: [
              const Text(
                'Order items',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const Spacer(),
              if (!_loadingItems)
                Text(
                  '${_items.length} item${_items.length == 1 ? '' : 's'}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loadingItems)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_items.isEmpty)
            const Text('No items', style: TextStyle(color: Colors.white54))
          else
            ..._items.map((item) {
              final qty = item['quantity'] ?? 1;
              final itemName = item['product_name'] ?? 'Item';
              final price =
                  (item['total_price'] as num?)?.toStringAsFixed(2) ?? '0.00';
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor:
                        const Color(0xFF0D9488).withValues(alpha: 0.2),
                    child: Text(
                      '$qty',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF2DD4BF),
                      ),
                    ),
                  ),
                  title: Text(
                    '$itemName',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: (item['notes'] as String?)?.isNotEmpty == true
                      ? Text(item['notes'] as String)
                      : null,
                  trailing: Text(
                    '\$$price',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              );
            }),

          if (waitingKitchen) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.soup_kitchen_outlined, color: Colors.amber),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Kitchen is still preparing. Pickup unlocks when status reaches Ready.',
                      style: TextStyle(height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: (canPickup || canDeliver)
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: canPickup
                    ? FilledButton.icon(
                        onPressed: _acting
                            ? null
                            : () => _runAction(widget.onPickup!),
                        icon: _acting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2),
                              )
                            : const Icon(Icons.shopping_bag_rounded),
                        label: Text(_acting
                            ? 'Updating…'
                            : 'Pick up — start delivery'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      )
                    : FilledButton.icon(
                        onPressed: _acting
                            ? null
                            : () async {
                                await _runAction(widget.onDelivered!);
                                if (context.mounted) Navigator.pop(context);
                              },
                        icon: _acting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2),
                              )
                            : const Icon(Icons.check_circle_rounded),
                        label: Text(
                            _acting ? 'Updating…' : 'Mark as delivered'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          minimumSize: const Size.fromHeight(52),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
              ),
            )
          : null,
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
    this.actions,
  });

  final IconData icon;
  final String label;
  final String value;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: const Color(0xFF2DD4BF)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(value,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15)),
              ],
            ),
          ),
          if (actions != null) ...actions!,
        ],
      ),
    );
  }
}

/// Opens a support conversation with this delivery already attached, so the
/// agent immediately sees the order, restaurant and customer.
class _SupportCard extends StatefulWidget {
  const _SupportCard({
    required this.orderId,
    required this.orderNumber,
    required this.riderId,
  });

  final String orderId;
  final String orderNumber;
  final String riderId;

  @override
  State<_SupportCard> createState() => _SupportCardState();
}

class _SupportCardState extends State<_SupportCard> {
  final _support = SupportService();
  bool _busy = false;

  Future<void> _openSupport() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final conversationId = await _support.openConversation(
        riderId: widget.riderId,
        subject: 'Delivery #${widget.orderNumber}',
        orderId: widget.orderId,
        categoryKey: 'delivery_issue',
      );
      if (!mounted || conversationId.isEmpty) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SupportChatScreen(
            conversationId: conversationId,
            riderId: widget.riderId,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyAppError(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        onTap: _busy ? null : _openSupport,
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Colors.orange.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(11),
          ),
          child: const Icon(
            Icons.support_agent_rounded,
            color: Colors.orange,
            size: 21,
          ),
        ),
        title: const Text(
          'Problem with this delivery?',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
        ),
        subtitle: Text(
          'Chat with support about delivery #${widget.orderNumber}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}
