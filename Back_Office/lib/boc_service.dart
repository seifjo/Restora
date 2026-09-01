import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'models.dart';

/// Every read goes through a `boc_*` SECURITY DEFINER function which checks
/// back-office access first, so the console never queries base tables.
class BocService {
  BocService._();
  static final instance = BocService._();

  SupabaseClient get _db => Supabase.instance.client;

  Session? get session => _db.auth.currentSession;
  bool get isSignedIn => session != null;

  BocIdentity? identity;

  Future<void> signIn(String email, String password) async {
    await withTimeout(
      _db.auth.signInWithPassword(email: email.trim(), password: password),
    );
  }

  Future<void> signOut() async {
    identity = null;
    await _db.auth.signOut();
  }

  /// Confirms the signed-in user may use the console and caches who they are.
  /// Throws if they may not, which is how the login screen rejects outsiders.
  Future<BocIdentity> bootstrap() async {
    final data = await withTimeout(_db.rpc('boc_bootstrap'));
    final map = Map<String, dynamic>.from(data as Map);
    final result = BocIdentity.fromMap(map);
    identity = result;
    return result;
  }

  Future<Map<String, dynamic>> overview() async {
    final data = await withTimeout(_db.rpc('boc_overview'));
    if (data == null) return {};
    return Map<String, dynamic>.from(data as Map);
  }

  // -------------------------------------------------------------------------
  // Browsers
  // -------------------------------------------------------------------------

  Future<RecordPage> customers({
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    final data = await withTimeout(_db.rpc('boc_list_customers', params: {
      'p_search': search,
      'p_status': status,
      'p_limit': limit,
      'p_offset': offset,
    }));
    return RecordPage.fromRpc(data as List<dynamic>);
  }

  Future<RecordPage> orders({
    String? search,
    String? status,
    String? restaurantId,
    DateTime? from,
    DateTime? to,
    int limit = 50,
    int offset = 0,
  }) async {
    final data = await withTimeout(_db.rpc('boc_list_orders', params: {
      'p_search': search,
      'p_status': status,
      'p_restaurant_id': restaurantId,
      'p_from': from?.toUtc().toIso8601String(),
      'p_to': to?.toUtc().toIso8601String(),
      'p_limit': limit,
      'p_offset': offset,
    }));
    return RecordPage.fromRpc(data as List<dynamic>);
  }

  Future<RecordPage> riders({
    String? search,
    String? status,
    String? documentStatus,
    int limit = 50,
    int offset = 0,
  }) async {
    final data = await withTimeout(_db.rpc('boc_list_riders', params: {
      'p_search': search,
      'p_status': status,
      'p_document_status': documentStatus,
      'p_limit': limit,
      'p_offset': offset,
    }));
    return RecordPage.fromRpc(data as List<dynamic>);
  }

  Future<RecordPage> merchants({
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    final data = await withTimeout(_db.rpc('boc_list_merchants', params: {
      'p_search': search,
      'p_status': status,
      'p_limit': limit,
      'p_offset': offset,
    }));
    return RecordPage.fromRpc(data as List<dynamic>);
  }

  Future<RecordPage> riderDocuments({
    String? status,
    String? kind,
    String? search,
    bool currentOnly = true,
    int limit = 50,
    int offset = 0,
  }) async {
    final data = await withTimeout(_db.rpc('boc_list_rider_documents', params: {
      'p_status': status,
      'p_kind': kind,
      'p_search': search,
      'p_current_only': currentOnly,
      'p_limit': limit,
      'p_offset': offset,
    }));
    return RecordPage.fromRpc(data as List<dynamic>);
  }

  // -------------------------------------------------------------------------
  // Details
  // -------------------------------------------------------------------------

  Future<Map<String, dynamic>?> _detail(String fn, String id) async {
    final data = await withTimeout(_db.rpc(fn, params: {'p_id': id}));
    if (data == null) return null;
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>?> customer(String id) =>
      _detail('boc_get_customer', id);
  Future<Map<String, dynamic>?> order(String id) =>
      _detail('boc_get_order', id);
  Future<Map<String, dynamic>?> rider(String id) =>
      _detail('boc_get_rider', id);
  Future<Map<String, dynamic>?> merchant(String id) =>
      _detail('boc_get_merchant', id);

  // -------------------------------------------------------------------------
  // Document review
  // -------------------------------------------------------------------------

  Future<void> reviewDocument(String id, String status, {String? notes}) async {
    await withTimeout(_db.rpc('review_rider_document', params: {
      'p_document_id': id,
      'p_status': status,
      'p_notes': notes,
    }));
  }

  /// Documents live in a private bucket, so viewing one needs a signed URL.
  /// Ten minutes is long enough to review and short enough not to be shared.
  Future<String> documentUrl(String storagePath) {
    return withTimeout(
      _db.storage.from('rider-documents').createSignedUrl(storagePath, 600),
    );
  }
}
