/// ISIS MARKET — Secure Storage Service
///
/// Wraps flutter_secure_storage for typed access to sensitive local data.
/// Used for session tokens, device ID, and other secrets.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:uuid/uuid.dart';

/// Keys used in secure storage.
abstract final class StorageKeys {
  static const deviceId = 'isis_device_id';
  static const sessionToken = 'isis_session_token';
  static const cachedProfile = 'isis_market_profile';
  static const lastLoginEmail = 'isis_last_login_email';
  static const lastLoginName = 'isis_last_login_name';
  static const restaurantId = 'isis_restaurant_id';
}

/// Typed secure storage service.
class SecureStorageService {
  SecureStorageService({
    FlutterSecureStorage? storage,
  }) : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              wOptions: WindowsOptions(),
            );

  final FlutterSecureStorage _storage;

  // ---------------------------------------------------------------------------
  // Device ID
  // ---------------------------------------------------------------------------

  /// Get or create a stable device ID.
  /// This persists across app restarts and identifies this installation.
  Future<String> getOrCreateDeviceId() async {
    var deviceId = await _storage.read(key: StorageKeys.deviceId);
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = const Uuid().v4();
      await _storage.write(key: StorageKeys.deviceId, value: deviceId);
      AppLogger.instance.info(
        'New device ID generated: $deviceId',
        tag: 'SecureStorage',
      );
    }
    return deviceId;
  }

  // ---------------------------------------------------------------------------
  // Generic read/write
  // ---------------------------------------------------------------------------

  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e) {
      AppLogger.instance.warning(
        'Secure storage read failed for key: $key',
        tag: 'SecureStorage',
        error: e,
      );
      return null;
    }
  }

  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (e) {
      AppLogger.instance.warning(
        'Secure storage write failed for key: $key',
        tag: 'SecureStorage',
        error: e,
      );
    }
  }

  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (e) {
      AppLogger.instance.warning(
        'Secure storage delete failed for key: $key',
        tag: 'SecureStorage',
        error: e,
      );
    }
  }

  Future<void> clearAll() async {
    try {
      await _storage.deleteAll();
    } catch (e) {
      AppLogger.instance.warning(
        'Secure storage clearAll failed',
        tag: 'SecureStorage',
        error: e,
      );
    }
  }
}

/// Provider for the secure storage service.
final secureStorageProvider = Provider<SecureStorageService>((ref) {
  return SecureStorageService();
});
