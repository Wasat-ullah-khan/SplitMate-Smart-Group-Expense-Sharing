import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents a SplitMate user profile stored in Firestore at `users/{uid}`.
class UserProfile {
  const UserProfile({
    required this.uid,
    required this.displayName,
    required this.email,
    this.createdAt,
    this.updatedAt,
  });

  final String uid;
  final String displayName;
  final String email;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Creates a [UserProfile] from a Firestore document snapshot.
  factory UserProfile.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return UserProfile.fromMap(data, uid: snapshot.id);
  }

  /// Creates a [UserProfile] from a plain map and document [uid].
  factory UserProfile.fromMap(
    Map<String, dynamic> data, {
    required String uid,
  }) {
    return UserProfile(
      uid: (data['uid'] as String?)?.trim().isNotEmpty == true
          ? (data['uid'] as String).trim()
          : uid,
      displayName: (data['displayName'] as String? ?? '').trim(),
      email: (data['email'] as String? ?? '').trim().toLowerCase(),
      createdAt: _parseDateTime(data['createdAt']),
      updatedAt: _parseDateTime(data['updatedAt']),
    );
  }

  /// Converts this profile into a Firestore map suitable for initial creation.
  ///
  /// Uses Firestore server timestamps for `createdAt` and `updatedAt`.
  Map<String, dynamic> toCreateMap() {
    return <String, dynamic>{
      'uid': uid,
      'displayName': displayName.trim(),
      'email': email.trim().toLowerCase(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Returns a copy of this profile with the provided fields updated.
  UserProfile copyWith({
    String? uid,
    String? displayName,
    String? email,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserProfile(
      uid: uid ?? this.uid,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is Timestamp) {
      return value.toDate();
    }
    if (value is DateTime) {
      return value;
    }
    return null;
  }
}
