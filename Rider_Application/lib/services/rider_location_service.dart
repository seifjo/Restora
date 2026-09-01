/// Push rider GPS to Supabase via `upsert_rider_location` RPC.
library;

import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:restora_rider/config.dart';
import 'package:restora_rider/session.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RiderLocationService {
  RiderLocationService._();
  static final instance = RiderLocationService._();

  Timer? _timer;
  StreamSubscription<Position>? _stream;
  String? _activeOrderId;
  bool _running = false;

  bool get isRunning => _running;

  Future<bool> ensurePermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return false;

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  Future<void> start({String? activeOrderId}) async {
    final riderId = RiderSession.instance.riderId;
    if (riderId == null) return;

    _activeOrderId = activeOrderId;
    if (_running) return;

    if (!await ensurePermission()) return;

    _running = true;
    await _pushOnce(riderId);

    _stream?.cancel();
    _stream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
      ),
    ).listen((pos) async {
      await _upsert(riderId, pos);
    });

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) async {
      await _pushOnce(riderId);
    });
  }

  void setActiveOrder(String? orderId) {
    _activeOrderId = orderId;
  }

  Future<void> stop() async {
    _running = false;
    _activeOrderId = null;
    _timer?.cancel();
    _timer = null;
    await _stream?.cancel();
    _stream = null;
  }

  Future<void> _pushOnce(String riderId) async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      await _upsert(riderId, pos);
    } catch (_) {}
  }

  Future<void> _upsert(String riderId, Position pos) async {
    try {
      await withTimeout(
        Supabase.instance.client.rpc('upsert_rider_location', params: {
          'p_rider_id': riderId,
          'p_latitude': pos.latitude,
          'p_longitude': pos.longitude,
          'p_accuracy_meters': pos.accuracy,
          'p_heading': pos.heading,
          'p_speed_mps': pos.speed,
          'p_active_order_id': _activeOrderId,
        }),
        seconds: 8,
      );
    } catch (_) {}
  }
}
