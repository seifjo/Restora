/// ISIS MARKET — Authentication Service
///
/// Manages user authentication via Supabase Auth with local session
/// caching for offline-first operation.
///
/// Reference: PDF Sections 4, 5 (Step 1)
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/logging/activity_logger.dart';
import 'package:isis_market/core/permissions/permission_service.dart';
import 'package:isis_market/core/auth/restaurant_service.dart';
import 'package:isis_market/core/sync/cloud_sync_service.dart';
import 'package:isis_market/core/errors/errors.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:isis_market/core/permissions/permission_keys.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;
import 'package:isis_market/core/errors/app_exception.dart' as app;

/// Represents the current authentication state.
sealed class AuthState {
  const AuthState();
}

class AuthInitial extends AuthState {
  const AuthInitial();
}

class AuthLoading extends AuthState {
  const AuthLoading();
}

class Authenticated extends AuthState {
  const Authenticated({
    required this.userId,
    required this.email,
    required this.displayName,
    required this.role,
    required this.restaurantId,
    required this.permissions,
    this.restaurantName,
    this.branchId,
  });

  final String userId;
  final String email;
  final String displayName;
  final UserRole role;
  final String restaurantId;
  final String? restaurantName;
  final Set<String> permissions;
  final String? branchId;
}

class Unauthenticated extends AuthState {
  const Unauthenticated({this.message});
  final String? message;
}

class AuthError extends AuthState {
  const AuthError(this.exception);
  final app.AppException exception;
}

/// Authentication service backed by Supabase Auth.
class AuthService {
  AuthService({FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _secureStorage;

  static const _sessionKey = 'isis_market_session';
  static const _profileKey = 'isis_market_profile';

  /// Log in with email and password.
  Future<Result<Authenticated>> login({
    required String email,
    required String password,
  }) async {
    try {
      AppLogger.instance.info('Login attempt for: $email', tag: 'AuthService');

      if (!AppConfig.isSupabaseConfigured) {
        return _tryOfflineLogin(email);
      }

      final supabase = Supabase.instance.client;

      // Pre-check email / account status before password attempt.
      final hint = await _fetchLoginHint(email);
      if (hint != null) {
        if (hint['found'] != true) {
          return const Result.failure(EmailNotFoundException());
        }
        final status = hint['status'] as String?;
        if (status == 'suspended') {
          return const Result.failure(AccountSuspendedException());
        }
        if (status == 'disabled') {
          return const Result.failure(UserDisabledException());
        }
      }

      final response = await supabase.auth.signInWithPassword(
        email: email,
        password: password,
      );

      if (response.user == null) {
        return const Result.failure(WrongPasswordException());
      }

      // Load profile with role and permissions
      final profile = await _loadProfile(response.user!.id);
      if (profile == null) {
        await supabase.auth.signOut();
        return const Result.failure(
          app.AuthException(
            message:
                'Your profile is not set up yet. Ask the restaurant owner to add you as staff.',
          ),
        );
      }

      // Profile must belong to the authenticated Supabase user.
      if (profile['id']?.toString() != response.user!.id) {
        await supabase.auth.signOut();
        return const Result.failure(
          app.AuthException(
            message: 'Account profile mismatch. Contact the restaurant owner.',
          ),
        );
      }

      final profileEmail =
          (profile['email'] as String?)?.trim().toLowerCase() ?? '';
      if (profileEmail.isNotEmpty &&
          profileEmail != email.trim().toLowerCase()) {
        await supabase.auth.signOut();
        return const Result.failure(
          app.AuthException(
            message:
                'Email does not match your staff profile. Use the email assigned by your manager.',
          ),
        );
      }

      // Block suspended / disabled accounts (cloud source of truth).
      final status = profile['status'] as String?;
      if (status == 'suspended') {
        await supabase.auth.signOut();
        return const Result.failure(AccountSuspendedException());
      }
      if (status == 'disabled') {
        await supabase.auth.signOut();
        return const Result.failure(UserDisabledException());
      }

      // Parse role
      final role = _parseRole(profile['role'] as String?);
      if (role == null) {
        return Result.failure(
          app.AuthException(
            message: 'Invalid role assigned. Contact the owner.',
            technicalMessage: 'Unknown role: ${profile['role']}',
          ),
        );
      }

      // Load permissions
      final restaurantId = profile['restaurant_id'] as String?;

      if (restaurantId == null || restaurantId.isEmpty) {
        await supabase.auth.signOut();
        return const Result.failure(
          app.AuthException(
            message: 'User is not assigned to a restaurant. Contact the owner.',
          ),
        );
      }

      final restaurantRow = await _loadRestaurant(restaurantId);
      if (restaurantRow == null) {
        await supabase.auth.signOut();
        return const Result.failure(
          app.AuthException(
            message:
                'Restaurant not found in Supabase. Check restaurant_id on your profile.',
          ),
        );
      }

      final restaurantStatus = restaurantRow['status'] as String? ?? 'active';
      if (restaurantStatus == 'suspended' || restaurantStatus == 'inactive') {
        await supabase.auth.signOut();
        return const Result.failure(
          app.AuthException(
            message:
                'This restaurant is not active. Contact support or the account owner.',
          ),
        );
      }

      final restaurantName = restaurantRow['name'] as String? ?? 'Restaurant';

      final permissions = await _loadPermissions(
        response.user!.id,
        role,
        restaurantId,
      );

      final authState = Authenticated(
        userId: response.user!.id,
        email: email.trim().toLowerCase(),
        displayName: profile['display_name'] as String? ?? email,
        role: role,
        restaurantId: restaurantId,
        restaurantName: restaurantName,
        permissions: permissions,
        branchId: profile['branch_id'] as String?,
      );

      // Cache session for offline access
      await _cacheSession(authState);
      await _saveLastLogin(email, authState.displayName);

      AppLogger.instance.info(
        'Login successful: $email (${role.displayName}) @ $restaurantName [$restaurantId]',
        tag: 'AuthService',
      );

      return Result.success(authState);
    } on AuthApiException catch (e) {
      AppLogger.instance.warning(
        'Auth API error: ${e.message}',
        tag: 'AuthService',
      );
      final msg = e.message.toLowerCase();
      if (msg.contains('invalid login credentials') ||
          msg.contains('invalid credentials')) {
        final hint = await _fetchLoginHint(email);
        if (hint != null && hint['found'] != true) {
          return const Result.failure(EmailNotFoundException());
        }
        return const Result.failure(WrongPasswordException());
      }
      if (msg.contains('email not confirmed')) {
        return const Result.failure(
          app.AuthException(
            message:
                'Email not confirmed yet. Check your inbox or ask the owner to confirm your account.',
          ),
        );
      }
      return Result.failure(
        app.AuthException(
          message: 'Authentication failed. Please try again.',
          technicalMessage: e.message,
        ),
      );
    } catch (e, st) {
      AppLogger.instance.error(
        'Login error',
        tag: 'AuthService',
        error: e,
        stackTrace: st,
      );
      // Try offline login as fallback
      return _tryOfflineLogin(email);
    }
  }

  /// Log out the current user.
  Future<Result<void>> logout() async {
    try {
      if (AppConfig.isSupabaseConfigured) {
        try {
          await Supabase.instance.client.auth.signOut();
        } catch (_) {
          // Ignore Supabase errors during logout — clear local state anyway
        }
      }

      await _secureStorage.delete(key: _sessionKey);
      AppLogger.instance.info('Logout successful', tag: 'AuthService');
      return const Result.success(null);
    } catch (e, st) {
      AppLogger.instance.error(
        'Logout error',
        tag: 'AuthService',
        error: e,
        stackTrace: st,
      );
      // Force clear local session even if errors
      await _secureStorage.delete(key: _sessionKey);
      return const Result.success(null);
    }
  }

  /// Try to restore a cached session (for offline-first startup).
  Future<Authenticated?> restoreSession() async {
    try {
      final cached = await _secureStorage.read(key: _profileKey);
      if (cached == null) return null;

      final data = jsonDecode(cached) as Map<String, dynamic>;
      final role = _parseRole(data['role'] as String?);
      if (role == null) return null;

      if (AppConfig.isSupabaseConfigured) {
        try {
          final client = Supabase.instance.client;
          if (client.auth.currentSession != null) {
            final profile = await _loadProfile(data['userId'] as String);
            final status = profile?['status'] as String?;
            if (status == 'suspended' || status == 'disabled') {
              await _secureStorage.delete(key: _profileKey);
              await client.auth.signOut();
              return null;
            }
          }
        } catch (e) {
          AppLogger.instance.warning(
            'Could not verify cached session status: $e',
            tag: 'AuthService',
          );
        }
      }

      final permissions =
          (data['permissions'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toSet() ??
          role.defaultPermissions.toSet();

      AppLogger.instance.info(
        'Session restored from cache: ${data['email']}',
        tag: 'AuthService',
      );

      return Authenticated(
        userId: data['userId'] as String,
        email: data['email'] as String,
        displayName: data['displayName'] as String,
        role: role,
        restaurantId: data['restaurantId'] as String,
        restaurantName: data['restaurantName'] as String?,
        permissions: permissions,
        branchId: data['branchId'] as String?,
      );
    } catch (e) {
      AppLogger.instance.warning(
        'Failed to restore session: $e',
        tag: 'AuthService',
      );
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> _fetchLoginHint(String email) async {
    try {
      final supabase = Supabase.instance.client;
      final result = await supabase.rpc(
        'get_staff_login_hint',
        params: {'p_email': email.trim().toLowerCase()},
      );
      if (result is Map<String, dynamic>) return result;
      if (result is Map) return Map<String, dynamic>.from(result);
      return null;
    } catch (e) {
      AppLogger.instance.warning(
        'Login hint RPC unavailable (apply migration 004): $e',
        tag: 'AuthService',
      );
      return null;
    }
  }

  Future<Map<String, dynamic>?> _loadRestaurant(String restaurantId) async {
    try {
      final supabase = Supabase.instance.client;
      final response = await supabase
          .from('restaurants')
          .select()
          .eq('id', restaurantId)
          .maybeSingle();
      return response == null ? null : Map<String, dynamic>.from(response);
    } catch (e) {
      AppLogger.instance.warning(
        'Failed to load restaurant: $e',
        tag: 'AuthService',
      );
      return null;
    }
  }

  Future<Map<String, dynamic>?> _loadProfile(String userId) async {
    try {
      final supabase = Supabase.instance.client;
      final response = await supabase
          .from('profiles')
          .select()
          .eq('id', userId)
          .maybeSingle();
      return response;
    } catch (e) {
      AppLogger.instance.warning(
        'Failed to load profile: $e',
        tag: 'AuthService',
      );
      return null;
    }
  }

  Future<Set<String>> _loadPermissions(
    String userId,
    UserRole role,
    String restaurantId,
  ) async {
    // Always start from role defaults so incomplete Supabase role_permissions
    // seeds cannot leave managers/owners with almost no UI access.
    final permissions = role.defaultPermissions.toSet();

    try {
      final supabase = Supabase.instance.client;

      // Find the actual role record for this restaurant.
      final roleRecord = await supabase
          .from('roles')
          .select('id')
          .eq('restaurant_id', restaurantId)
          .eq('name', role.name)
          .maybeSingle();

      if (roleRecord == null) {
        AppLogger.instance.warning(
          'Role not found in database: ${role.name} — using defaults '
          '(${permissions.length})',
          tag: 'AuthService',
        );
        return permissions;
      }

      final roleId = roleRecord['id'] as String;

      // Merge cloud role permissions on top of defaults.
      final rolePerms = await supabase
          .from('role_permissions')
          .select('permission_key')
          .eq('role_id', roleId);

      for (final row in rolePerms) {
        final key = row['permission_key'] as String;
        permissions.add(key);
      }

      // Load user-specific permission overrides.
      final userPerms = await supabase
          .from('user_permissions')
          .select('permission_key, granted')
          .eq('user_id', userId);

      for (final row in userPerms) {
        final key = row['permission_key'] as String;
        final granted = row['granted'] as bool;

        if (granted) {
          permissions.add(key);
        } else {
          permissions.remove(key);
        }
      }

      AppLogger.instance.info(
        'Loaded ${permissions.length} permissions for ${role.name} '
        '(defaults + cloud)',
        tag: 'AuthService',
      );

      return permissions;
    } catch (e, st) {
      AppLogger.instance.warning(
        'Failed to load permissions from cloud, using defaults: $e',
        tag: 'AuthService',
      );

      AppLogger.instance.error(
        'Permission loading stack trace',
        tag: 'AuthService',
        error: e,
        stackTrace: st,
      );

      return permissions;
    }
  }

  Future<void> _cacheSession(Authenticated state) async {
    try {
      final data = jsonEncode({
        'userId': state.userId,
        'email': state.email,
        'displayName': state.displayName,
        'role': state.role.name,
        'restaurantId': state.restaurantId,
        'restaurantName': state.restaurantName,
        'branchId': state.branchId,
        'permissions': state.permissions.toList(),
        'cachedAt': DateTime.now().toIso8601String(),
      });
      await _secureStorage.write(key: _profileKey, value: data);
    } catch (e) {
      AppLogger.instance.warning(
        'Failed to cache session: $e',
        tag: 'AuthService',
      );
    }
  }

  Future<Result<Authenticated>> _tryOfflineLogin(String email) async {
    final cached = await restoreSession();
    if (cached != null && cached.email == email) {
      AppLogger.instance.info(
        'Offline login from cache: $email',
        tag: 'AuthService',
      );
      return Result.success(cached);
    }
    return const Result.failure(
      app.AuthException(
        message:
            'Cannot log in offline without a cached session. Connect to the internet for first login.',
      ),
    );
  }

  Future<void> _saveLastLogin(String email, String displayName) async {
    try {
      await _secureStorage.write(key: 'isis_last_login_email', value: email);
      await _secureStorage.write(
        key: 'isis_last_login_name',
        value: displayName,
      );
    } catch (_) {}
  }

  Future<({String email, String? name})?> loadLastLogin() async {
    try {
      final email = await _secureStorage.read(key: 'isis_last_login_email');
      if (email == null || email.isEmpty) return null;
      final name = await _secureStorage.read(key: 'isis_last_login_name');
      return (email: email, name: name);
    } catch (_) {
      return null;
    }
  }

  UserRole? _parseRole(String? roleName) {
    if (roleName == null) return null;
    return UserRole.values.where((r) => r.name == roleName).firstOrNull;
  }
}

/// Flash message after login (success or error) shown on the next screen.
final authToastProvider = StateProvider<String?>((ref) => null);

/// Provider for the AuthService.
final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService();
});

/// Provider for the current auth state.
final authStateProvider = StateNotifierProvider<AuthStateNotifier, AuthState>((
  ref,
) {
  return AuthStateNotifier(ref.read(authServiceProvider), ref);
});

/// Notifier for auth state changes.
class AuthStateNotifier extends StateNotifier<AuthState> {
  AuthStateNotifier(this._authService, this._ref) : super(const AuthInitial());

  final AuthService _authService;
  final Ref _ref;

  /// Seed local DB records after authentication succeeds.
  Future<void> _seedLocalDb(Authenticated auth) async {
    try {
      final db = _ref.read(appDatabaseProvider);
      await db.ensureLocalRecords(
        restaurantId: auth.restaurantId,
        userId: auth.userId,
        email: auth.email,
        displayName: auth.displayName,
        role: auth.role.name,
        restaurantName: auth.restaurantName,
      );
      if (auth.restaurantName != null) {
        await _ref
            .read(restaurantServiceProvider)
            .syncToLocal(
              RestaurantInfo(id: auth.restaurantId, name: auth.restaurantName!),
            );
      } else {
        await _ref.read(restaurantServiceProvider).resolve(auth.restaurantId);
      }
    } catch (e) {
      AppLogger.instance.warning(
        'Failed to seed local DB: $e',
        tag: 'AuthStateNotifier',
      );
    }
  }

  Future<void> _applyAuthState(Authenticated auth) async {
    _ref
        .read(permissionProvider.notifier)
        .loadPermissions(
          userId: auth.userId,
          role: auth.role,
          permissions: auth.permissions,
          restaurantId: auth.restaurantId,
        );
    await _seedLocalDb(auth);
  }

  /// Attempt to restore a cached session on app start.
  Future<void> initialize() async {
    state = const AuthLoading();
    final cached = await _authService.restoreSession();
    if (cached != null) {
      state = cached;
      await _applyAuthState(cached);
      _ref.invalidate(currentRestaurantProvider);
    } else {
      state = const Unauthenticated();
    }
  }

  /// Log in with credentials.
  Future<void> login({required String email, required String password}) async {
    state = const AuthLoading();
    final result = await _authService.login(email: email, password: password);
    await result.when(
      success: (authState) async {
        state = authState;
        await _applyAuthState(authState);
        _ref
            .read(activityLoggerProvider)
            .log(
              action: 'LOGIN',
              entityType: 'auth',
              description: '${authState.displayName} signed in',
            );
        _ref.read(authToastProvider.notifier).state =
            'Welcome back, ${authState.displayName} (${authState.role.displayName})';
        try {
          final sync = CloudSyncService(_ref.read(appDatabaseProvider));
          await sync.syncCatalog(authState.restaurantId);
          await sync.pullKitchenOrders(authState.restaurantId);
          await sync.syncPendingOrders();
          _ref.invalidate(currentRestaurantProvider);
        } catch (e) {
          AppLogger.instance.warning(
            'Cloud sync after login failed: $e',
            tag: 'AuthStateNotifier',
          );
        }
      },
      failure: (exception) async {
        state = AuthError(exception);
        _ref.read(authToastProvider.notifier).state = exception.message;
      },
    );
  }

  /// Log out.
  Future<void> logout() async {
    final auth = state;
    if (auth is Authenticated) {
      await _ref
          .read(activityLoggerProvider)
          .log(
            action: 'LOGOUT',
            entityType: 'auth',
            description: '${auth.displayName} signed out',
          );
    }
    await _authService.logout();
    _ref.read(permissionProvider.notifier).clear();
    state = const Unauthenticated();
  }
}
