import 'package:cloud_firestore/cloud_firestore.dart';

/// Effective lifecycle state of a [GroupInvitation].
enum InvitationStatus {
  active,
  expired,
  revoked;

  /// Human-readable status label for UI display.
  String get label => switch (this) {
        InvitationStatus.active => 'Active',
        InvitationStatus.expired => 'Expired',
        InvitationStatus.revoked => 'Revoked',
      };
}

/// Shareable invitation code document stored at
/// `groupInvitations/{inviteCode}` so users can validate codes in O(1) without
/// knowing the `groupId` in advance.
///
/// Never stores passwords or authentication tokens.
class GroupInvitation {
  const GroupInvitation({
    required this.invitationId,
    required this.groupId,
    required this.groupName,
    required this.inviteCode,
    required this.createdBy,
    this.createdAt,
    this.expiresAt,
    this.isActive = true,
  });

  final String invitationId;
  final String groupId;
  final String groupName;
  final String inviteCode;
  final String createdBy;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final bool isActive;

  /// Evaluates whether this invitation is [InvitationStatus.active],
  /// [InvitationStatus.expired], or [InvitationStatus.revoked] at [now].
  InvitationStatus statusAt([DateTime? now]) {
    if (!isActive) return InvitationStatus.revoked;
    final expiry = expiresAt;
    if (expiry != null && !expiry.isAfter(now ?? DateTime.now())) {
      return InvitationStatus.expired;
    }
    return InvitationStatus.active;
  }

  /// True only when active and not expired at [now].
  bool isValidAt([DateTime? now]) => statusAt(now) == InvitationStatus.active;

  /// Creates a [GroupInvitation] from a Firestore document snapshot.
  factory GroupInvitation.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return GroupInvitation.fromMap(data, invitationId: snapshot.id);
  }

  /// Safely parses a [GroupInvitation] from a raw Firestore map.
  factory GroupInvitation.fromMap(
    Map<String, dynamic> data, {
    required String invitationId,
  }) {
    final rawCode = _readString(data['inviteCode'], fallback: invitationId);
    final rawIsActive = data['isActive'];

    return GroupInvitation(
      invitationId: invitationId.trim(),
      groupId: _readString(data['groupId']),
      groupName: _readString(data['groupName']),
      inviteCode: rawCode.toUpperCase(),
      createdBy: _readString(data['createdBy']),
      createdAt: _parseTimestamp(data['createdAt']),
      expiresAt: _parseTimestamp(data['expiresAt']),
      isActive: rawIsActive is bool ? rawIsActive : false,
    );
  }

  /// Serializes this invitation for initial Firestore creation using server time
  /// for `createdAt`.
  Map<String, dynamic> toCreateMap() {
    return <String, dynamic>{
      'invitationId': invitationId,
      'groupId': groupId.trim(),
      'groupName': groupName.trim(),
      'inviteCode': inviteCode.trim().toUpperCase(),
      'createdBy': createdBy.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': expiresAt != null ? Timestamp.fromDate(expiresAt!) : null,
      'isActive': isActive,
    };
  }

  GroupInvitation copyWith({
    bool? isActive,
    DateTime? expiresAt,
    DateTime? createdAt,
    String? groupName,
  }) {
    return GroupInvitation(
      invitationId: invitationId,
      groupId: groupId,
      groupName: groupName ?? this.groupName,
      inviteCode: inviteCode,
      createdBy: createdBy,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      isActive: isActive ?? this.isActive,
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
