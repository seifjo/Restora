import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:restora_rider/order_stage.dart';
import 'package:restora_rider/screens/order_detail_screen.dart';
import 'package:restora_rider/widgets/status_flow.dart';

class OrderCard extends StatelessWidget {
  const OrderCard({
    super.key,
    required this.order,
    this.showFlow = false,
    this.onAccept,
    this.onPickup,
    this.onDelivered,
    this.onChanged,
  });

  final Map<String, dynamic> order;
  final bool showFlow;
  final VoidCallback? onAccept;
  final Future<void> Function()? onPickup;
  final Future<void> Function()? onDelivered;
  final Future<void> Function()? onChanged;

  Future<void> _open(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OrderDetailScreen(
          order: order,
          onPickup: onPickup,
          onDelivered: onDelivered,
        ),
      ),
    );
    await onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final status = order['status'] as String? ?? '';
    final stage = stageFor(status);
    final created = order['created_at'] != null
        ? DateFormat('MMM d · HH:mm')
            .format(DateTime.parse(order['created_at'] as String).toLocal())
        : '';
    final name = order['customer_name'] as String?;
    final phone = order['customer_phone'] as String?;
    final address = order['delivery_address'] as String?;
    final total =
        '\$${(order['total'] as num?)?.toStringAsFixed(2) ?? '0.00'}';
    final action = nextActionLabel(status);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 4,
              color: stage.color,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '#${order['order_number']}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      StatusBadge(status: status),
                      const Spacer(),
                      Text(
                        total,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: Color(0xFF2DD4BF),
                        ),
                      ),
                    ],
                  ),
                  if (showFlow) ...[
                    const SizedBox(height: 12),
                    StatusFlow(current: status, compact: true),
                  ],
                  const SizedBox(height: 12),
                  if (name != null && name.isNotEmpty)
                    _MetaRow(icon: Icons.person_outline, text: name),
                  if (phone != null && phone.isNotEmpty)
                    _MetaRow(
                      icon: Icons.phone_outlined,
                      text: phone,
                      trailing: IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Copy phone',
                        icon: const Icon(Icons.copy, size: 16),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: phone));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Phone copied')),
                          );
                        },
                      ),
                    ),
                  if (address != null && address.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF2DD4BF).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.location_on_rounded,
                              size: 18, color: Color(0xFF2DD4BF)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              address,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    created,
                    style: const TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                  if (action != null &&
                      (status == 'confirmed' || status == 'preparing')) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(Icons.hourglass_top_rounded,
                            size: 16, color: stage.color),
                        const SizedBox(width: 6),
                        Text(
                          action,
                          style: TextStyle(
                            color: stage.color,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _open(context),
                          child: const Text('View flow'),
                        ),
                      ),
                      if (onAccept != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: onAccept,
                            child: const Text('Accept'),
                          ),
                        ),
                      ],
                      if (onPickup != null && status == 'ready') ...[
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            onPressed: () async {
                              await onPickup!();
                              await onChanged?.call();
                            },
                            icon: const Icon(Icons.shopping_bag_outlined,
                                size: 18),
                            label: const Text('Pick up'),
                          ),
                        ),
                      ],
                      if (onDelivered != null &&
                          status == 'out_for_delivery') ...[
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF059669),
                            ),
                            onPressed: () async {
                              await onDelivered!();
                              await onChanged?.call();
                            },
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: const Text('Delivered'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({
    required this.icon,
    required this.text,
    this.trailing,
  });

  final IconData icon;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.white54),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
