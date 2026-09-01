/// Periodic SQLite ↔ Supabase sync plus kitchen realtime subscription.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/auth/restaurant_service.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/settings/app_settings.dart';
import 'package:isis_market/core/sync/cloud_sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

class AutoSyncController {
  AutoSyncController(this._ref);

  final Ref _ref;
  Timer? _timer;
  RealtimeChannel? _channel;
  String? _restaurantId;
  bool _running = false;
  bool enabled = true;
  DateTime? lastSyncAt;

  void start(Authenticated auth) {
    if (_restaurantId == auth.restaurantId && _timer != null) return;
    stop();
    _restaurantId = auth.restaurantId;
    if (enabled) {
      _tick();
      _timer = Timer.periodic(const Duration(seconds: 6), (_) => _tick());
      _subscribe(auth.restaurantId);
    }
  }

  void setEnabled(bool value) {
    enabled = value;
    final auth = _ref.read(authStateProvider);
    if (!value) {
      _timer?.cancel();
      _timer = null;
      _channel?.unsubscribe();
      _channel = null;
    } else if (auth is Authenticated) {
      _restaurantId = null; // force restart
      start(auth);
    }
    _ref.invalidate(lastSyncAtProvider);
  }

  Future<void> syncNow() => _tick();

  void stop() {
    _timer?.cancel();
    _timer = null;
    _channel?.unsubscribe();
    _channel = null;
    _restaurantId = null;
  }

  Future<void> _tick() async {
    if (!enabled || _running) return;
    final auth = _ref.read(authStateProvider);
    if (auth is! Authenticated) return;
    if (!AppConfig.isSupabaseConfigured) return;

    _running = true;
    try {
      final sync = CloudSyncService(_ref.read(appDatabaseProvider));
      await sync.pullKitchenOrders(auth.restaurantId);
      await sync.pullDeliveryOrders(auth.restaurantId);
      await sync.pullTables(auth.restaurantId);
      await sync.syncPendingOrders();
      await sync.syncActivityLogs();
      await _ref.read(restaurantServiceProvider).resolve(auth.restaurantId);
      _ref.invalidate(currentRestaurantProvider);
      lastSyncAt = DateTime.now();
      _ref.invalidate(lastSyncAtProvider);
    } catch (e) {
      AppLogger.instance.warning('Auto-sync tick failed: $e', tag: 'AutoSync');
    } finally {
      _running = false;
    }
  }

  void _subscribe(String restaurantId) {
    if (!AppConfig.isSupabaseConfigured) return;
    try {
      final client = Supabase.instance.client;
      if (client.auth.currentSession == null) return;

      _channel = client
          .channel('kitchen-orders-$restaurantId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: restaurantId,
            ),
            callback: (_) => _tick(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'restaurant_tables',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: restaurantId,
            ),
            callback: (_) => _tick(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'riders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'restaurant_id',
              value: restaurantId,
            ),
            callback: (_) => _tick(),
          )
          .subscribe();
    } catch (e) {
      AppLogger.instance.warning(
        'Supabase realtime subscribe failed: $e',
        tag: 'AutoSync',
      );
    }
  }
}

final autoSyncProvider = Provider<AutoSyncController>((ref) {
  final controller = AutoSyncController(ref);
  final settings = ref.read(appSettingsProvider);
  controller.enabled = settings.autoSync;

  final auth = ref.read(authStateProvider);
  if (auth is Authenticated) controller.start(auth);

  ref.listen<AuthState>(authStateProvider, (_, next) {
    if (next is Authenticated) {
      controller.start(next);
    } else {
      controller.stop();
    }
  });

  ref.onDispose(controller.stop);
  return controller;
});

final lastSyncAtProvider = Provider<DateTime?>((ref) {
  return ref.watch(autoSyncProvider).lastSyncAt;
});
