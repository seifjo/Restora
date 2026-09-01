/// ISIS MARKET — Permission Service
///
/// Provides permission checking at the application level.
/// Loaded after login with the user's assigned permissions.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/errors/app_exception.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/permissions/permission_keys.dart';

/// Holds the current user's resolved permissions.
class PermissionState {
  const PermissionState({
    required this.userId,
    required this.role,
    required this.permissions,
    required this.restaurantId,
  });

  const PermissionState.empty()
      : userId = '',
        role = null,
        permissions = const {},
        restaurantId = '';

  final String userId;
  final UserRole? role;
  final Set<String> permissions;
  final String restaurantId;

  bool get isAuthenticated => userId.isNotEmpty && role != null;
  bool get isOwner => role == UserRole.owner;
  bool get isManager => role == UserRole.manager;
  bool get isCashier => role == UserRole.cashier;
  bool get isKitchen => role == UserRole.kitchen;
  bool get isInventory => role == UserRole.inventory;

  /// Check if the user has a specific permission.
  bool hasPermission(String permissionKey) {
    // Owner always has all permissions
    if (isOwner) return true;
    return permissions.contains(permissionKey);
  }

  /// Check if the user has ALL of the given permissions.
  bool hasAllPermissions(List<String> keys) {
    if (isOwner) return true;
    return keys.every(permissions.contains);
  }

  /// Check if the user has ANY of the given permissions.
  bool hasAnyPermission(List<String> keys) {
    if (isOwner) return true;
    return keys.any(permissions.contains);
  }

  /// Enforce a permission — throws [PermissionDeniedException] if denied.
  void enforce(String permissionKey) {
    if (!hasPermission(permissionKey)) {
      AppLogger.instance.warning(
        'Permission denied: $permissionKey for user $userId',
        tag: 'PermissionService',
      );
      throw PermissionDeniedException(permission: permissionKey);
    }
  }

  PermissionState copyWith({
    String? userId,
    UserRole? role,
    Set<String>? permissions,
    String? restaurantId,
  }) {
    return PermissionState(
      userId: userId ?? this.userId,
      role: role ?? this.role,
      permissions: permissions ?? this.permissions,
      restaurantId: restaurantId ?? this.restaurantId,
    );
  }
}

/// Notifier that manages the current user's permission state.
class PermissionNotifier extends StateNotifier<PermissionState> {
  PermissionNotifier() : super(const PermissionState.empty());

  /// Load permissions after successful login.
  void loadPermissions({
    required String userId,
    required UserRole role,
    required Set<String> permissions,
    required String restaurantId,
  }) {
    state = PermissionState(
      userId: userId,
      role: role,
      permissions: permissions,
      restaurantId: restaurantId,
    );
    AppLogger.instance.info(
      'Permissions loaded for $userId (${role.displayName}): ${permissions.length} permissions',
      tag: 'PermissionService',
    );
  }

  /// Add a single permission override.
  void addPermission(String permissionKey) {
    state = state.copyWith(
      permissions: {...state.permissions, permissionKey},
    );
  }

  /// Remove a single permission override.
  void removePermission(String permissionKey) {
    state = state.copyWith(
      permissions: state.permissions.where((p) => p != permissionKey).toSet(),
    );
  }

  /// Clear permissions on logout.
  void clear() {
    state = const PermissionState.empty();
    AppLogger.instance.info('Permissions cleared', tag: 'PermissionService');
  }
}

/// Provider for the permission state.
final permissionProvider =
    StateNotifierProvider<PermissionNotifier, PermissionState>((ref) {
  return PermissionNotifier();
});
