/// Customer addresses CRUD.
library;

import 'package:restora_customer/config.dart';
import 'package:restora_customer/models/catalog_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AddressService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<List<CustomerAddress>> fetchAddresses() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return [];

    final rows = await withTimeout(
      _client
          .from('customer_addresses')
          .select()
          .eq('customer_id', uid)
          .order('is_default', ascending: false),
    );
    return (rows as List)
        .map((r) => CustomerAddress.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<CustomerAddress> addAddress({
    required String label,
    required String addressLine,
    String? city,
    String? instructions,
    double? latitude,
    double? longitude,
    bool isDefault = false,
  }) async {
    final uid = _client.auth.currentUser!.id;

    if (isDefault) {
      await _clearDefault(uid);
    }

    final row = await withTimeout(
      _client
          .from('customer_addresses')
          .insert({
            'customer_id': uid,
            'label': label,
            'address_line': addressLine,
            'city': city,
            'delivery_instructions': instructions,
            if (latitude != null) 'latitude': latitude,
            if (longitude != null) 'longitude': longitude,
            'is_default': isDefault,
          })
          .select()
          .single(),
    );
    return CustomerAddress.fromMap(Map<String, dynamic>.from(row));
  }

  Future<void> updateAddress({
    required String id,
    required String label,
    required String addressLine,
    String? city,
    String? instructions,
    double? latitude,
    double? longitude,
  }) async {
    await withTimeout(
      _client.from('customer_addresses').update({
        'label': label,
        'address_line': addressLine,
        'city': city,
        'delivery_instructions': instructions,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id),
    );
  }

  Future<void> setDefault(String id) async {
    final uid = _client.auth.currentUser!.id;
    await _clearDefault(uid);
    await withTimeout(
      _client
          .from('customer_addresses')
          .update({'is_default': true})
          .eq('id', id),
    );
  }

  Future<void> deleteAddress(String id) async {
    await withTimeout(
      _client.from('customer_addresses').delete().eq('id', id),
    );
  }

  Future<void> _clearDefault(String customerId) async {
    await _client
        .from('customer_addresses')
        .update({'is_default': false})
        .eq('customer_id', customerId);
  }
}
