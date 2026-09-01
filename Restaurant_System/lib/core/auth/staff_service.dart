/// Create, update, suspend, and remove staff in Supabase + local SQLite.
library;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isis_market/core/auth/auth_service.dart';
import 'package:isis_market/core/config/app_config.dart';
import 'package:isis_market/core/database/app_database.dart';
import 'package:isis_market/core/errors/app_exception.dart';
import 'package:isis_market/core/logging/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;

class StaffService {
  StaffService(this._db);

  final AppDatabase _db;

  Future<String> createStaff({
    required Authenticated owner,
    required String email,
    required String displayName,
    required String role,
    required String password,
    String? phone,
  }) async {
    if (!AppConfig.isSupabaseConfigured) {
      throw const AuthException(
        message:
            'Supabase is not configured. Staff must be created online so they can sign in.',
      );
    }

    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) {
      throw const AuthException(
        message: 'Sign in online as owner to create staff accounts.',
      );
    }

    final ownerRefresh = client.auth.currentSession!.refreshToken;
    if (ownerRefresh == null || ownerRefresh.isEmpty) {
      throw const AuthException(
        message: 'Session expired. Sign in again, then add staff.',
      );
    }

    AuthResponse signUpResponse;
    try {
      signUpResponse = await client.auth.signUp(
        email: email,
        password: password,
        data: {'display_name': displayName},
      );
    } on AuthApiException catch (e) {
      if (e.message.toLowerCase().contains('already registered')) {
        throw AuthException(
          message: 'This email is already registered. Use another email.',
          technicalMessage: e.message,
        );
      }
      throw AuthException(
        message: 'Could not create login account: ${e.message}',
        technicalMessage: e.message,
      );
    }

    final userId = signUpResponse.user?.id;
    if (userId == null) {
      throw const AuthException(
        message:
            'Account created but user id missing. Check Supabase email confirmation settings.',
      );
    }

    try {
      await client.auth.setSession(ownerRefresh);
    } catch (e) {
      AppLogger.instance.warning(
        'Failed to restore owner session after signUp: $e',
        tag: 'StaffService',
      );
      throw AuthException(
        message:
            'Staff auth user was created but owner session was lost. Sign in again.',
        technicalMessage: e.toString(),
      );
    }

    try {
      await client.from('profiles').upsert({
        'id': userId,
        'restaurant_id': owner.restaurantId,
        'email': email,
        'display_name': displayName,
        'phone': phone,
        'role': role,
        'status': 'active',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (e) {
      throw AuthException(
        message: 'Login account created but profile save failed: $e',
        technicalMessage: e.toString(),
      );
    }

    await _db.into(_db.profiles).insertOnConflictUpdate(
          ProfilesCompanion.insert(
            id: userId,
            restaurantId: owner.restaurantId,
            email: email,
            displayName: displayName,
            role: role,
            phone: Value(phone),
            status: const Value('active'),
            updatedAt: Value(DateTime.now()),
          ),
        );

    return userId;
  }

  Future<void> updateStaff({
    required Authenticated owner,
    required String staffId,
    required String email,
    required String displayName,
    required String role,
    String? phone,
  }) async {
    await ( _db.update(_db.profiles)..where((p) => p.id.equals(staffId)))
        .write(
      ProfilesCompanion(
        displayName: Value(displayName),
        email: Value(email),
        phone: Value(phone),
        role: Value(role),
        updatedAt: Value(DateTime.now()),
      ),
    );

    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;

    await client.from('profiles').update({
      'email': email,
      'display_name': displayName,
      'phone': phone,
      'role': role,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', staffId).eq('restaurant_id', owner.restaurantId);
  }

  Future<void> setStaffStatus({
    required Authenticated owner,
    required String staffId,
    required String status,
  }) async {
    if (staffId == owner.userId) {
      throw const AuthException(message: 'You cannot change your own account status.');
    }

    await (_db.update(_db.profiles)..where((p) => p.id.equals(staffId))).write(
      ProfilesCompanion(
        status: Value(status),
        updatedAt: Value(DateTime.now()),
      ),
    );

    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;

    await client.from('profiles').update({
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', staffId).eq('restaurant_id', owner.restaurantId);
  }

  Future<void> deleteStaff({
    required Authenticated owner,
    required String staffId,
    required String displayName,
  }) async {
    if (staffId == owner.userId) {
      throw const AuthException(message: 'You cannot delete your own account.');
    }

    if (AppConfig.isSupabaseConfigured) {
      final client = Supabase.instance.client;
      if (client.auth.currentSession != null) {
        try {
          await client
              .from('profiles')
              .delete()
              .eq('id', staffId)
              .eq('restaurant_id', owner.restaurantId);
        } catch (e) {
          AppLogger.instance.warning(
            'Cloud profile delete failed, disabling instead: $e',
            tag: 'StaffService',
          );
          await client.from('profiles').update({
            'status': 'disabled',
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }).eq('id', staffId).eq('restaurant_id', owner.restaurantId);
        }
      }
    }

    await (_db.delete(_db.profiles)..where((p) => p.id.equals(staffId))).go();
  }

  /// Pull staff profiles from Supabase into local SQLite.
  Future<void> syncStaffFromCloud(String restaurantId) async {
    if (!AppConfig.isSupabaseConfigured) return;
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;

    final rows = await client
        .from('profiles')
        .select()
        .eq('restaurant_id', restaurantId);

    for (final raw in rows as List) {
      final row = Map<String, dynamic>.from(raw as Map);
      final id = row['id']?.toString();
      if (id == null) continue;
      await _db.into(_db.profiles).insertOnConflictUpdate(
            ProfilesCompanion.insert(
              id: id,
              restaurantId: restaurantId,
              email: row['email']?.toString() ?? '',
              displayName: row['display_name']?.toString() ?? 'Staff',
              role: row['role']?.toString() ?? 'cashier',
              phone: Value(row['phone']?.toString()),
              status: Value(row['status']?.toString() ?? 'active'),
              updatedAt: Value(DateTime.now()),
            ),
          );
    }
  }
}

final staffServiceProvider = Provider<StaffService>((ref) {
  return StaffService(ref.watch(appDatabaseProvider));
});
