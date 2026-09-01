// The back office is a data browser: rows arrive as maps straight from the
// `boc_*` functions and are rendered by column definitions, so only the
// session and paging shapes need real models.

class BocIdentity {
  BocIdentity({
    required this.userId,
    required this.email,
    required this.displayName,
    required this.isPlatformAdmin,
    required this.supportRole,
    required this.canReviewDocuments,
  });

  final String userId;
  final String email;
  final String displayName;
  final bool isPlatformAdmin;
  final String? supportRole;
  final bool canReviewDocuments;

  String get roleLabel {
    if (isPlatformAdmin) return 'Platform admin';
    if (supportRole != null) return 'Support ${supportRole!}';
    return 'Back office';
  }

  factory BocIdentity.fromMap(Map<String, dynamic> map) => BocIdentity(
        userId: map['user_id'] as String? ?? '',
        email: map['email'] as String? ?? '',
        displayName: map['display_name'] as String? ?? 'Back office',
        isPlatformAdmin: map['is_platform_admin'] == true,
        supportRole: map['support_role'] as String?,
        canReviewDocuments: map['can_review_documents'] == true,
      );
}

/// One page of rows plus the size of the whole result set.
class RecordPage {
  const RecordPage({required this.rows, required this.total});

  final List<Map<String, dynamic>> rows;
  final int total;

  static const empty = RecordPage(rows: [], total: 0);

  /// Every browser function repeats `total_count` on each row.
  factory RecordPage.fromRpc(List<dynamic> data) {
    final rows = data
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList(growable: false);
    final total = rows.isEmpty ? 0 : (rows.first['total_count'] as num).toInt();
    return RecordPage(rows: rows, total: total);
  }
}

/// Document kinds a rider can submit, in checklist order.
enum DocumentKind {
  drivingLicence('driving_licence', 'Driving licence'),
  nationalIdFront('national_id_front', 'ID card (front)'),
  nationalIdBack('national_id_back', 'ID card (back)'),
  vehicleRegistration('vehicle_registration', 'Vehicle registration'),
  personalPhoto('personal_photo', 'Personal photo');

  const DocumentKind(this.value, this.label);
  final String value;
  final String label;

  static String labelFor(String? value) {
    for (final kind in DocumentKind.values) {
      if (kind.value == value) return kind.label;
    }
    return value ?? '—';
  }
}
