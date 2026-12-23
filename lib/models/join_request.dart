import 'package:cloud_firestore/cloud_firestore.dart';

/// Review status of a [JoinRequest].
enum JoinRequestStatus {
  pending('PENDING'),
  approved('APPROVED'),
  rejected('REJECTED');

  const JoinRequestStatus(this.code);

  final String code;

  /// Human-readable status label for UI display.
  String get label => switch (this) {
        JoinRequestStatus.pending => 'Pending',
        JoinRequestStatus.approved => 'Approved',
        JoinRequestStatus.rejected => 'Rejected',
      };

  /// Parses a stored status string safely without throwing on unknown values.
  static JoinRequestStatus fromString(String? value) {
    final normalized = value?.trim().toUpperCase() ?? '';
    for (final status in JoinRequestStatus.values) {
      if (status.code == normalized || status.name.toUpperCase() == normalized) {
        return status;
      }
    }
    return JoinRequestStatus.pending;
  }
}

/// Auditable request to join a group stored at
/// `groups/{groupId}/joinRequests/{requestId}`.
///
/// Rejected and approved requests are preserved for history rather than deleted.
class JoinRequest {
  const JoinRequest({
    required this.requestId,
    required this.groupId,
    required this.groupName,
    required this.requesterUid,
    required this.requesterName,
    required this.requesterEmail,
    this.requestedAt,
    this.status = JoinRequestStatus.pending,
    this.reviewedAt,
    this.reviewedBy,
    this.rejectionReason,
  });

  final String requestId;
  final String groupId;
  final String groupName;
  final String requesterUid;
  final String requesterName;
  final String requesterEmail;
  final DateTime? requestedAt;
  final JoinRequestStatus status;
  final DateTime? reviewedAt;
  final String? reviewedBy;
  final String? rejectionReason;

  /// Creates a [JoinRequest] from a Firestore document snapshot.
  factory JoinRequest.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> snapshot, {
    String? groupId,
  }) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return JoinRequest.fromMap(
      data,
      requestId: snapshot.id,
      groupId: groupId,
    );
  }

  /// Safely parses a [JoinRequest] from a raw Firestore map.
  factory JoinRequest.fromMap(
    Map<String, dynamic> data, {
    required String requestId,
    String? groupId,
  }) {
    final rawName = _readString(data['requesterName']);
    final rawEmail = _readString(data['requesterEmail']);
    final rawReviewedBy = _readString(data['reviewedBy']);
    final rawReason = _readString(data['rejectionReason']);

    return JoinRequest(
      requestId: requestId.trim(),
      groupId: _readString(data['groupId'], fallback: groupId ?? ''),
      groupName: _readString(data['groupName']),
      requesterUid: _readString(data['requesterUid']),
      requesterName: rawName.isNotEmpty
          ? rawName
          : (rawEmail.isNotEmpty ? rawEmail : 'Member'),
      requesterEmail: rawEmail,
      requestedAt: _parseTimestamp(data['requestedAt']),
      status: JoinRequestStatus.fromString(
        data['status'] is String ? data['status'] as String : null,
      ),
      reviewedAt: _parseTimestamp(data['reviewedAt']),
      reviewedBy: rawReviewedBy.isNotEmpty ? rawReviewedBy : null,
      rejectionReason: rawReason.isNotEmpty ? rawReason : null,
    );
  }

  /// Serializes this join request for initial creation with server timestamp.
  Map<String, dynamic> toCreateMap() {
    return <String, dynamic>{
      'requestId': requestId,
      'groupId': groupId.trim(),
      'groupName': groupName.trim(),
      'requesterUid': requesterUid.trim(),
      'requesterName':
          requesterName.trim().isNotEmpty ? requesterName.trim() : 'Member',
      'requesterEmail': requesterEmail.trim().toLowerCase(),
      'requestedAt': FieldValue.serverTimestamp(),
      'status': JoinRequestStatus.pending.code,
      'reviewedAt': null,
      'reviewedBy': null,
      'rejectionReason': null,
    };
  }

  JoinRequest copyWith({
    JoinRequestStatus? status,
    DateTime? reviewedAt,
    String? reviewedBy,
    String? rejectionReason,
  }) {
    return JoinRequest(
      requestId: requestId,
      groupId: groupId,
      groupName: groupName,
      requesterUid: requesterUid,
      requesterName: requesterName,
      requesterEmail: requesterEmail,
      requestedAt: requestedAt,
      status: status ?? this.status,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      reviewedBy: reviewedBy ?? this.reviewedBy,
      rejectionReason: rejectionReason ?? this.rejectionReason,
    );
  }

  static String _readString(dynamic value, {String fallback = ''}) {
    if (value is String) return value.trim();
    return fallback.trim();
  }

  static DateTime? _parseTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}
