import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:restora_rider/config.dart';
import 'package:restora_rider/services/rider_earnings_service.dart';
import 'package:restora_rider/services/rider_location_service.dart';
import 'package:restora_rider/services/rider_notification_service.dart';
import 'package:restora_rider/session.dart';
import 'package:restora_rider/utils/app_errors.dart';
import 'package:restora_rider/utils/app_images.dart';
import 'package:restora_rider/widgets/app_state_view.dart';
import 'package:restora_rider/widgets/order_card.dart';

class HomeTab extends StatefulWidget {
  const HomeTab({super.key, this.onShellHint});

  /// Soft hint for shell (e.g. nav label) — must NOT remount this tab.
  final VoidCallback? onShellHint;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  List<Map<String, dynamic>> _mine = [];
  List<Map<String, dynamic>> _available = [];
  Timer? _poll;
  bool _initialLoading = true;
  bool _refreshing = false;
  bool _toggling = false;
  String? _error;
  bool? _lastOnline;
  final Set<String> _seenAvailableIds = {};

  Map<String, dynamic> get _rider => RiderSession.instance.rider;
  String get _riderId => RiderSession.instance.riderId!;
  String get _status => (_rider['status'] as String?) ?? 'UNASSIGNED';
  String? get _restaurantId => _rider['restaurant_id'] as String?;
  bool get _online => _rider['is_online'] == true;
  bool get _active => _status == 'ACTIVE' && _restaurantId != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh(silent: false));
    _poll = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _refresh(silent: true),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh({required bool silent}) async {
    if (!mounted || _refreshing) return;
    _refreshing = true;
    if (!silent) {
      setState(() {
        _initialLoading = _mine.isEmpty && _available.isEmpty;
        _error = null;
      });
    }

    try {
      await RiderSession.instance.refreshFromCloud();
    } catch (_) {}

    if (!_active) {
      if (!mounted) {
        _refreshing = false;
        return;
      }
      setState(() {
        _mine = [];
        _available = [];
        _initialLoading = false;
      });
      _notifyShellIfNeeded();
      _refreshing = false;
      return;
    }

    try {
      final client = Supabase.instance.client;
      final mine = await withTimeout(
        client
            .from('orders')
            .select()
            .eq('rider_id', _riderId)
            .eq('order_type', 'delivery')
            .inFilter('status', [
          'confirmed',
          'preparing',
          'ready',
          'out_for_delivery',
        ]).order('updated_at', ascending: false),
      );

      final availableRaw = _online
          ? await withTimeout(
              client
                  .from('orders')
                  .select()
                  .eq('restaurant_id', _restaurantId!)
                  .eq('order_type', 'delivery')
                  .eq('status', 'ready')
                  .isFilter('rider_id', null)
                  .order('created_at'),
            )
          : const <dynamic>[];

      if (!mounted) {
        _refreshing = false;
        return;
      }
      setState(() {
        _mine = List<Map<String, dynamic>>.from(mine as List);
        _available = List<Map<String, dynamic>>.from(availableRaw);
        _initialLoading = false;
        _error = null;
      });
      _notifyNewAvailableOrders();
      _notifyShellIfNeeded();
      _syncActiveDeliveryGps();
    } catch (e) {
      if (!mounted) {
        _refreshing = false;
        return;
      }
      setState(() {
        _initialLoading = false;
        if (!silent) _error = friendlyAppError(e);
      });
    } finally {
      _refreshing = false;
    }
  }

  void _notifyShellIfNeeded() {
    if (_lastOnline != _online) {
      _lastOnline = _online;
      widget.onShellHint?.call();
    }
  }

  void _syncActiveDeliveryGps() {
    if (!_online) return;
    Map<String, dynamic>? active;
    for (final o in _mine) {
      if (o['status'] == 'out_for_delivery') {
        active = o;
        break;
      }
    }
    RiderLocationService.instance
        .setActiveOrder(active?['id'] as String?);
  }

  void _notifyNewAvailableOrders() {
    if (!_online || !_active) return;
    for (final order in _available) {
      final id = order['id'] as String?;
      if (id == null || _seenAvailableIds.contains(id)) continue;
      _seenAvailableIds.add(id);
      final number = order['order_number'];
      RiderNotificationService.instance.showLocal(
        title: 'New delivery ready',
        body: 'Order #$number is available for pickup',
      );
    }
  }

  Future<void> _toggleOnline() async {
    if (!_active || _toggling) return;
    setState(() => _toggling = true);
    try {
      final goingOnline = !_online;
      await RiderSession.instance.setOnline(goingOnline);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(goingOnline
                ? 'You are online — new deliveries can be assigned to you'
                : 'You are offline'),
          ),
        );
      }
      await _refresh(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Shift update failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  Future<void> _accept(Map<String, dynamic> order) async {
    try {
      await withTimeout(
        Supabase.instance.client.from('orders').update({
          'rider_id': _riderId,
          'assigned_at': DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', order['id']).eq('status', 'ready').isFilter('rider_id', null),
      );
      await _refresh(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Accept failed: $e')));
      }
    }
  }

  final _earnings = RiderEarningsService();

  Future<void> _setStatus(String orderId, String status) async {
    if (status == 'delivered') {
      try {
        final result = await _earnings.completeDelivery(
          orderId: orderId,
          riderId: _riderId,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Delivered! You earned \$${result.driverEarnings.toStringAsFixed(2)}',
              ),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Delivery update failed: $e')),
          );
        }
      }
      await _refresh(silent: true);
      return;
    }

    final patch = <String, dynamic>{
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (status == 'out_for_delivery') {
      patch['picked_up_at'] = DateTime.now().toUtc().toIso8601String();
    }
    await withTimeout(
      Supabase.instance.client.from('orders').update(patch).eq('id', orderId),
    );
    await _refresh(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final name = (_rider['name'] as String?) ?? 'Rider';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Deliveries'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refreshing ? null : () => _refresh(silent: false),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _refresh(silent: false),
        child: _initialLoading && _error != null
            ? ListView(
                children: [
                  SizedBox(
                    height: MediaQuery.sizeOf(context).height * 0.55,
                    child: AppStateView.error(
                      message: _error!,
                      onAction: () => _refresh(silent: false),
                    ),
                  ),
                ],
              )
            : ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _ShiftCard(
              name: name,
              status: _status,
              online: _online,
              active: _active,
              toggling: _toggling,
              riderId: _riderId,
              onToggle: _toggleOnline,
            ),
            if (_error != null && !_initialLoading) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.orangeAccent),
              ),
              const SizedBox(height: 8),
              Center(
                child: OutlinedButton(
                  onPressed: () => _refresh(silent: false),
                  child: const Text('Reload'),
                ),
              ),
            ],
            if (_initialLoading)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()),
              ),
            const SizedBox(height: 18),
            const Text('Active orders',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (!_initialLoading && _mine.isEmpty)
              const _EmptyHint(
                icon: Icons.inbox_outlined,
                text: 'No active deliveries assigned to you yet.',
                artwork: AppImages.heroDelivery,
              )
            else
              ..._mine.map((o) => OrderCard(
                    order: o,
                    showFlow: true,
                    onChanged: () => _refresh(silent: true),
                    onPickup: () =>
                        _setStatus(o['id'] as String, 'out_for_delivery'),
                    onDelivered: () =>
                        _setStatus(o['id'] as String, 'delivered'),
                  )),
            if (_online) ...[
              const SizedBox(height: 22),
              const Text('Open READY orders',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (!_initialLoading && _available.isEmpty)
                const _EmptyHint(
                  icon: Icons.check_circle_outline,
                  text: 'No unassigned READY orders right now.',
                )
              else
                ..._available.map((o) => OrderCard(
                      order: o,
                      onAccept: () => _accept(o),
                      onChanged: () => _refresh(silent: true),
                    )),
            ],
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

class _ShiftCard extends StatelessWidget {
  const _ShiftCard({
    required this.name,
    required this.status,
    required this.online,
    required this.active,
    required this.toggling,
    required this.riderId,
    required this.onToggle,
  });

  final String name;
  final String status;
  final bool online;
  final bool active;
  final bool toggling;
  final String riderId;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor:
                      const Color(0xFF0D9488).withValues(alpha: 0.25),
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : 'R',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800)),
                      Text(status,
                          style: TextStyle(
                            color: status == 'ACTIVE'
                                ? Colors.greenAccent
                                : Colors.orangeAccent,
                            fontWeight: FontWeight.w600,
                          )),
                    ],
                  ),
                ),
                if (active)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: online
                          ? Colors.green.withValues(alpha: 0.2)
                          : Colors.white10,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.circle,
                            size: 10,
                            color: online ? Colors.greenAccent : Colors.grey),
                        const SizedBox(width: 6),
                        Text(online ? 'ONLINE' : 'OFFLINE',
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
              ],
            ),
            if (status == 'UNASSIGNED')
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Share your Rider ID with the manager to get assigned.',
                  style: TextStyle(color: Colors.orangeAccent),
                ),
              ),
            if (status == 'DISABLED')
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'You are deactivated. Ask the manager to activate you.',
                  style: TextStyle(color: Colors.orangeAccent),
                ),
              ),
            if (active) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: toggling ? null : onToggle,
                  icon: Icon(online
                      ? Icons.stop_circle_outlined
                      : Icons.play_circle_outline),
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        online ? Colors.orange.shade800 : const Color(0xFF0D9488),
                  ),
                  label: Text(online
                      ? 'Go offline / close shift'
                      : 'Go online / open shift'),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                const Text('ID: ',
                    style: TextStyle(color: Colors.white54, fontSize: 12)),
                Expanded(
                  child: Text(
                    riderId,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: Color(0xFF2DD4BF),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Copy ID',
                  icon: const Icon(Icons.copy, size: 16),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: riderId));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Rider ID copied')),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({
    required this.icon,
    required this.text,
    this.artwork,
  });

  final IconData icon;
  final String text;

  /// Optional illustration shown above the message.
  final String? artwork;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF151C24),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          if (artwork != null)
            HeroIllustration(
              asset: artwork!,
              fallbackIcon: icon,
              height: 130,
            )
          else
            Icon(icon, color: Colors.white38, size: 32),
          const SizedBox(height: 12),
          Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54)),
        ],
      ),
    );
  }
}
