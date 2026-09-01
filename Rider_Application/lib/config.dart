/// Shared constants and helpers for Delivra.
library;

import 'dart:async';

import 'package:flutter_dotenv/flutter_dotenv.dart';

const kFallbackUrl = 'https://fbuksylxoilwrnmupngw.supabase.co';
const kFallbackAnonKey =
    'sb_publishable_akashD-5LKonRYEGjpZL8Q_vBUrGrbS';

const statusFlow = [
  'confirmed',
  'preparing',
  'ready',
  'out_for_delivery',
  'delivered',
];

String supabaseUrl() => dotenv.env['SUPABASE_URL'] ?? kFallbackUrl;

Future<T> withTimeout<T>(Future<T> future, {int seconds = 12}) {
  return future.timeout(
    Duration(seconds: seconds),
    onTimeout: () => throw TimeoutException('Request timed out'),
  );
}

String formatStatus(String status) =>
    status.replaceAll('_', ' ').toUpperCase();
