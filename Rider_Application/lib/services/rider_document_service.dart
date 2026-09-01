import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:restora_rider/config.dart';

/// The documents a rider must hand in before they can be verified.
enum RiderDocumentKind {
  drivingLicence(
    'driving_licence',
    'Driving licence',
    'Photo of your licence, all four corners visible',
  ),
  nationalIdFront(
    'national_id_front',
    'ID card — front',
    'The side with your photo and name',
  ),
  nationalIdBack(
    'national_id_back',
    'ID card — back',
    'The reverse side of the same card',
  ),
  vehicleRegistration(
    'vehicle_registration',
    'Vehicle registration',
    'Only if you deliver on a motorbike or in a car',
  ),
  personalPhoto(
    'personal_photo',
    'Personal photo',
    'A clear selfie, plain background, no sunglasses',
  );

  const RiderDocumentKind(this.value, this.label, this.hint);
  final String value;
  final String label;
  final String hint;
}

/// What the back office has decided about one uploaded document.
class RiderDocument {
  RiderDocument({
    required this.id,
    required this.kind,
    required this.status,
    required this.documentNumber,
    required this.expiresOn,
    required this.reviewNotes,
    required this.createdAt,
    required this.reviewedAt,
  });

  final String id;
  final String kind;
  final String status;
  final String? documentNumber;
  final DateTime? expiresOn;
  final String? reviewNotes;
  final DateTime? createdAt;
  final DateTime? reviewedAt;

  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';
  bool get isPending => status == 'pending';

  factory RiderDocument.fromMap(Map<String, dynamic> map) => RiderDocument(
        id: map['id'] as String,
        kind: map['kind'] as String,
        status: map['status'] as String? ?? 'pending',
        documentNumber: map['document_number'] as String?,
        expiresOn: _date(map['expires_on']),
        reviewNotes: map['review_notes'] as String?,
        createdAt: _date(map['created_at']),
        reviewedAt: _date(map['reviewed_at']),
      );

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.tryParse('$value');
}

class RiderDocumentService {
  final _picker = ImagePicker();

  SupabaseClient get _db => Supabase.instance.client;

  static const _bucket = 'rider-documents';

  /// Current documents keyed by kind, so the checklist can show one row per
  /// document type whether or not it has been uploaded.
  Future<Map<String, RiderDocument>> current(String riderId) async {
    final rows = await withTimeout(
      _db.rpc('get_rider_documents', params: {'p_rider_id': riderId}),
    );
    final result = <String, RiderDocument>{};
    for (final row in (rows as List<dynamic>)) {
      final doc = RiderDocument.fromMap(Map<String, dynamic>.from(row as Map));
      result[doc.kind] = doc;
    }
    return result;
  }

  /// Camera for a fresh photo, gallery for one already taken. Images are
  /// downscaled before upload because a rider is usually on mobile data.
  Future<XFile?> pick({required bool fromCamera}) {
    return _picker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1800,
      maxHeight: 1800,
      imageQuality: 85,
    );
  }

  Future<void> upload({
    required String riderId,
    required RiderDocumentKind kind,
    required XFile file,
    String? documentNumber,
    DateTime? expiresOn,
  }) async {
    final bytes = await file.readAsBytes();
    if (bytes.length > 10 * 1024 * 1024) {
      throw Exception('That file is larger than 10 MB. Try a smaller photo.');
    }

    final extension = _extensionOf(file.name);
    final contentType = _contentTypeFor(extension);
    // Storage policy only lets a rider write inside their own folder, and a
    // timestamp keeps every submission instead of overwriting the last one.
    final stamp = DateTime.now().toUtc().millisecondsSinceEpoch;
    final path = '$riderId/${kind.value}_$stamp.$extension';

    await withTimeout(
      _db.storage.from(_bucket).uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType, upsert: false),
          ),
      seconds: 60,
    );

    await withTimeout(
      _db.rpc('submit_rider_document', params: {
        'p_rider_id': riderId,
        'p_kind': kind.value,
        'p_storage_path': path,
        'p_document_number': documentNumber,
        'p_expires_on': expiresOn?.toIso8601String().split('T').first,
        'p_content_type': contentType,
        'p_file_size_bytes': bytes.length,
      }),
    );
  }

  String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return 'jpg';
    final ext = name.substring(dot + 1).toLowerCase();
    return const {'jpg', 'jpeg', 'png', 'webp', 'pdf'}.contains(ext)
        ? ext
        : 'jpg';
  }

  String _contentTypeFor(String extension) {
    switch (extension) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'pdf':
        return 'application/pdf';
      default:
        return 'image/jpeg';
    }
  }
}
