/// ISIS MARKET — Permission Guard Widget
///
/// A widget that conditionally shows its child based on the current
/// user's permissions. Use this to hide/show UI elements.
///
/// Important: This is a UI convenience only. The real enforcement
/// happens in use cases via [PermissionState.enforce()].
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/permissions/permission_service.dart';

/// Shows [child] only if the user has the required [permission].
class PermissionGuard extends ConsumerWidget {
  const PermissionGuard({
    super.key,
    required this.permission,
    required this.child,
    this.fallback,
  });

  /// The permission key to check.
  final String permission;

  /// Widget to show if the user has the permission.
  final Widget child;

  /// Widget to show if the user does NOT have the permission.
  /// Defaults to an empty SizedBox (invisible).
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permState = ref.watch(permissionProvider);
    if (permState.hasPermission(permission)) {
      return child;
    }
    return fallback ?? const SizedBox.shrink();
  }
}

/// Shows [child] only if the user has ALL of the required [permissions].
class MultiPermissionGuard extends ConsumerWidget {
  const MultiPermissionGuard({
    super.key,
    required this.permissions,
    required this.child,
    this.requireAll = true,
    this.fallback,
  });

  /// The permission keys to check.
  final List<String> permissions;

  /// If true, requires ALL permissions. If false, requires ANY.
  final bool requireAll;

  /// Widget to show if the user has the permission(s).
  final Widget child;

  /// Widget to show if denied.
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permState = ref.watch(permissionProvider);
    final hasAccess = requireAll
        ? permState.hasAllPermissions(permissions)
        : permState.hasAnyPermission(permissions);

    if (hasAccess) {
      return child;
    }
    return fallback ?? const SizedBox.shrink();
  }
}

/// Shows [child] only if the user has the [role].
class RoleGuard extends ConsumerWidget {
  const RoleGuard({
    super.key,
    required this.roles,
    required this.child,
    this.fallback,
  });

  /// Allowed roles.
  final List<String> roles;

  /// Widget to show if the user has one of the allowed roles.
  final Widget child;

  /// Widget to show if denied.
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permState = ref.watch(permissionProvider);
    final userRoleName = permState.role?.name;
    if (userRoleName != null && roles.contains(userRoleName)) {
      return child;
    }
    return fallback ?? const SizedBox.shrink();
  }
}
