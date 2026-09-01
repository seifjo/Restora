/// App configuration and shared constants.
library;

import 'package:flutter/material.dart';

const kFallbackUrl = 'https://fbuksylxoilwrnmupngw.supabase.co';
const kFallbackAnonKey = 'sb_publishable_akashD-5LKonRYEGjpZL8Q_vBUrGrbS';

const kAuthRedirectUrl = 'com.restora.restora_customer://login-callback/';

// Brand
const kPrimaryColor = Color(0xFF6C5CE7);
const kAccentGreen = Color(0xFF9BE015);
const kAccentOrange = Color(0xFFFF6B35);

// Light UI (main app)
const kLightScaffold = Color(0xFFF8F9FC);
const kLightSurface = Colors.white;
const kLightCream = Color(0xFFFFF6EB);
const kTextPrimary = Color(0xFF1A1D26);
const kTextSecondary = Color(0xFF6B7280);
const kBorderLight = Color(0xFFE8ECF4);

// Legacy dark (auth screens)
const kSurfaceColor = Color(0xFF1A1D2E);
const kScaffoldColor = Color(0xFF121420);

Future<T> withTimeout<T>(Future<T> future, {int seconds = 15}) {
  return future.timeout(
    Duration(seconds: seconds),
    onTimeout: () => throw TimeoutException('Request timed out. Try again.'),
  );
}

class TimeoutException implements Exception {
  TimeoutException(this.message);
  final String message;
  @override
  String toString() => message;
}

String statusLabel(String status) => switch (status) {
      'pending' => 'Waiting for restaurant',
      'confirmed' => 'Order confirmed',
      'rejected' => 'Rejected',
      'preparing' => 'Preparing your food',
      'ready' => 'Ready for pickup',
      'driver_assigned' => 'Driver assigned',
      'driver_arrived_at_restaurant' => 'Driver at restaurant',
      'out_for_delivery' => 'Out for delivery',
      'picked_up' => 'Picked up',
      'on_the_way' => 'On the way',
      'driver_arrived' => 'Driver arrived',
      'delivered' => 'Delivered',
      'completed' => 'Completed',
      'cancelled' => 'Cancelled',
      'refunded' => 'Refunded',
      _ => status.replaceAll('_', ' '),
    };
