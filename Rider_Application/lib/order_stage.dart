import 'package:flutter/material.dart';
import 'package:restora_rider/config.dart';

/// Visual + copy helpers for delivery order stages.
class OrderStage {
  const OrderStage({
    required this.key,
    required this.shortLabel,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  final String key;
  final String shortLabel;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
}

const orderStages = [
  OrderStage(
    key: 'confirmed',
    shortLabel: 'New',
    title: 'Order confirmed',
    subtitle: 'Kitchen has received the order',
    icon: Icons.receipt_long_rounded,
    color: Color(0xFF60A5FA),
  ),
  OrderStage(
    key: 'preparing',
    shortLabel: 'Prep',
    title: 'Preparing',
    subtitle: 'Kitchen is cooking your order',
    icon: Icons.soup_kitchen_rounded,
    color: Color(0xFFFBBF24),
  ),
  OrderStage(
    key: 'ready',
    shortLabel: 'Ready',
    title: 'Ready for pickup',
    subtitle: 'Collect the order from the restaurant',
    icon: Icons.shopping_bag_rounded,
    color: Color(0xFF2DD4BF),
  ),
  OrderStage(
    key: 'out_for_delivery',
    shortLabel: 'En route',
    title: 'Out for delivery',
    subtitle: 'On the way to the customer',
    icon: Icons.delivery_dining_rounded,
    color: Color(0xFFA78BFA),
  ),
  OrderStage(
    key: 'delivered',
    shortLabel: 'Done',
    title: 'Delivered',
    subtitle: 'Order completed successfully',
    icon: Icons.check_circle_rounded,
    color: Color(0xFF34D399),
  ),
];

OrderStage stageFor(String status) {
  return orderStages.firstWhere(
    (s) => s.key == status,
    orElse: () => orderStages.first,
  );
}

int stageIndex(String status) {
  final i = statusFlow.indexOf(status);
  return i < 0 ? 0 : i;
}

String? nextActionLabel(String status) {
  return switch (status) {
    'ready' => 'Pick up order',
    'out_for_delivery' => 'Mark as delivered',
    'confirmed' || 'preparing' => 'Waiting on kitchen',
    'delivered' => null,
    _ => null,
  };
}

Color statusBadgeColor(String status) => stageFor(status).color;
