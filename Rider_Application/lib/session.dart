import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:restora_rider/config.dart';

/// Local + cloud session for a permanent Rider ID account.
class RiderSession {
  RiderSession._();
  static final instance = RiderSession._();

  static const _kId = 'rider_id';
  static const _kName = 'rider_name';
  static const _kStatus = 'rider_status';
  static const _kRestaurant = 'rider_restaurant_id';
  static const _kOnline = 'rider_is_online';
  static const _kPhone = 'rider_phone';

  String? riderId;
  Map<String, dynamic> rider = {};

  bool get isSignedIn => riderId != null && riderId!.isNotEmpty;

  Future<void> loadLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_kId);
    if (id == null || id.isEmpty) {
      riderId = null;
      rider = {};
      return;
    }
    riderId = id;
    rider = {
      'id': id,
      'name': prefs.getString(_kName) ?? 'Rider',
      'status': prefs.getString(_kStatus) ?? 'UNASSIGNED',
      'restaurant_id': prefs.getString(_kRestaurant),
      'is_online': prefs.getBool(_kOnline) ?? false,
      'phone': prefs.getString(_kPhone),
    };
  }

  Future<void> saveLocal(Map<String, dynamic> row) async {
    final id = row['id'] as String;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kId, id);
    await prefs.setString(_kName, (row['name'] as String?) ?? 'Rider');
    await prefs.setString(_kStatus, (row['status'] as String?) ?? 'UNASSIGNED');
    await prefs.setBool(_kOnline, row['is_online'] == true);
    final phone = row['phone'] as String?;
    if (phone != null && phone.isNotEmpty) {
      await prefs.setString(_kPhone, phone);
    } else {
      await prefs.remove(_kPhone);
    }
    if (row['restaurant_id'] != null) {
      await prefs.setString(_kRestaurant, row['restaurant_id'] as String);
    } else {
      await prefs.remove(_kRestaurant);
    }
    riderId = id;
    rider = Map<String, dynamic>.from(row);
  }

  Future<void> signOut({bool goOffline = true}) async {
    final id = riderId;
    if (goOffline && id != null) {
      try {
        await withTimeout(
          Supabase.instance.client.from('riders').update({
            'is_online': false,
            'online_at': null,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }).eq('id', id),
          seconds: 6,
        );
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kId);
    await prefs.remove(_kName);
    await prefs.remove(_kStatus);
    await prefs.remove(_kRestaurant);
    await prefs.remove(_kOnline);
    await prefs.remove(_kPhone);
    riderId = null;
    rider = {};
  }

  Future<Map<String, dynamic>?> refreshFromCloud() async {
    final id = riderId;
    if (id == null) return null;
    final row = await withTimeout(
      Supabase.instance.client.from('riders').select().eq('id', id).maybeSingle(),
    );
    if (row != null) await saveLocal(Map<String, dynamic>.from(row));
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  Future<Map<String, dynamic>?> fetchById(String id) async {
    final row = await withTimeout(
      Supabase.instance.client
          .from('riders')
          .select()
          .eq('id', id.trim())
          .maybeSingle(),
      seconds: 15,
    );
    if (row == null) return null;
    return Map<String, dynamic>.from(row);
  }

  Future<void> updateProfile({
    required String name,
    String? phone,
  }) async {
    final id = riderId;
    if (id == null) throw Exception('Not signed in');
    final row = await withTimeout(
      Supabase.instance.client.from('riders').update({
        'name': name.trim(),
        'phone': (phone == null || phone.trim().isEmpty) ? null : phone.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id).select().single(),
    );
    await saveLocal(Map<String, dynamic>.from(row));
  }

  Future<void> setOnline(bool online) async {
    final id = riderId;
    if (id == null) throw Exception('Not signed in');
    await withTimeout(
      Supabase.instance.client.from('riders').update({
        'is_online': online,
        'online_at': online ? DateTime.now().toUtc().toIso8601String() : null,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id),
    );
    await refreshFromCloud();
  }
}
