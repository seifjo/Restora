/// ISIS MARKET — Network Connectivity Service
///
/// Monitors internet connectivity and provides reactive state.
/// Used by the Sync Engine to decide when to upload queued operations.
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/logging/app_logger.dart';

/// Reactive connectivity state.
enum ConnectivityState {
  /// Internet is available.
  online,

  /// No internet connection.
  offline,

  /// Checking connectivity status.
  checking,
}

/// Service that monitors network connectivity changes.
class ConnectivityService {
  ConnectivityService() {
    _subscription = Connectivity()
        .onConnectivityChanged
        .listen(_onConnectivityChanged);
  }

  final _controller = StreamController<ConnectivityState>.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  ConnectivityState _currentState = ConnectivityState.checking;

  /// Stream of connectivity state changes.
  Stream<ConnectivityState> get stateStream => _controller.stream;

  /// Current connectivity state.
  ConnectivityState get currentState => _currentState;

  /// Whether the device currently has internet.
  bool get isOnline => _currentState == ConnectivityState.online;

  /// Check current connectivity status.
  Future<ConnectivityState> checkConnectivity() async {
    try {
      final results = await Connectivity().checkConnectivity();
      final state = _mapResults(results);
      _updateState(state);
      return state;
    } catch (e) {
      AppLogger.instance.warning(
        'Connectivity check failed: $e',
        tag: 'ConnectivityService',
      );
      _updateState(ConnectivityState.offline);
      return ConnectivityState.offline;
    }
  }

  void _onConnectivityChanged(List<ConnectivityResult> results) {
    final state = _mapResults(results);
    _updateState(state);
  }

  ConnectivityState _mapResults(List<ConnectivityResult> results) {
    if (results.contains(ConnectivityResult.none) || results.isEmpty) {
      return ConnectivityState.offline;
    }
    return ConnectivityState.online;
  }

  void _updateState(ConnectivityState newState) {
    if (_currentState != newState) {
      _currentState = newState;
      _controller.add(newState);
      AppLogger.instance.info(
        'Connectivity changed: $newState',
        tag: 'ConnectivityService',
      );
    }
  }

  /// Release resources.
  void dispose() {
    _subscription?.cancel();
    _controller.close();
  }
}

/// Riverpod provider for the ConnectivityService singleton.
final connectivityServiceProvider = Provider<ConnectivityService>((ref) {
  final service = ConnectivityService();
  ref.onDispose(service.dispose);
  return service;
});

/// Riverpod provider for the current connectivity state stream.
final connectivityStateProvider = StreamProvider<ConnectivityState>((ref) {
  final service = ref.watch(connectivityServiceProvider);
  return service.stateStream;
});
