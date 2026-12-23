import 'package:cloud_firestore/cloud_firestore.dart';

import 'group_activity.dart';

/// Consistent notification types stored at
/// `users/{uid}/notifications/{notificationId}`.
enum NotificationType {
  expenseAdded('EXPENSE_ADDED'),
  expenseUpdated('EXPENSE_UPDATED'),
  expenseDeleted('EXPENSE_DELETED'),
  settlementRequested('SETTLEMENT_REQUESTED'),
  settlementApproved('SETTLEMENT_APPROVED'),
  settlementRejected('SETTLEMENT_REJECTED'),
  settlementRecorded('SETTLEMENT_RECORDED'),
  memberAdded('MEMBER_ADDED'),
  memberRemoved('MEMBER_REMOVED'),
  joinRequested('JOIN_REQUESTED'),
  joinRequestApproved('JOIN_REQUEST_APPROVED'),
  joinRequestRejected('JOIN_REQUEST_REJECTED');

  const NotificationType(this.code);

  final String code;

  /// Human-readable default title for notification cards.
  String get defaultTitle => switch (this) {
        NotificationType.expenseAdded => 'New Expense',
        NotificationType.expenseUpdated => 'Expense Updated',
        NotificationType.expenseDeleted => 'Expense Deleted',
        NotificationType.settlementRequested => 'Settlement Requested',
        NotificationType.settlementApproved => 'Settlement Approved',
        NotificationType.settlementRejected => 'Settlement Rejected',
        NotificationType.settlementRecorded => 'Settlement Recorded',
        NotificationType.memberAdded => 'Member Added',
        NotificationType.memberRemoved => 'Member Removed',
        NotificationType.joinRequested => 'Join Request',
        NotificationType.joinRequestApproved => 'Join Request Approved',
        NotificationType.joinRequestRejected => 'Join Request Rejected',
      };

  /// Parses a stored wire string safely without throwing on unknown values.
  static NotificationType fromString(String? value) {
    final normalized = value?.trim().toUpperCase() ?? '';
    for (final type in NotificationType.values) {
      if (type.code == normalized || type.name.toUpperCase() == normalized) {
        return type;
      }
    }
    return NotificationType.expenseAdded;
  }
}

/// Per-user in-app notification stored at
/// `users/{recipientUid}/notifications/{notificationId}`.
///
/// Each recipient owns an independent document so marking a notification read
/// or deleting it never affects any other user's notification state.
class AppNotification {
  const AppNotification({
    required this.notificationId,
    required this.recipientUid,
    required this.groupId,
    required this.groupName,
    required this.actorUid,
    required this.actorDisplayName,
    this.activityId,
    required this.notificationType,
    required this.title,
    required this.message,
    this.createdAt,
    this.isRead = false,
    required this.targetType,
    required this.targetId,
  });

  final String notificationId;
  final String recipientUid;
  final String groupId;
  final String groupName;
  final String actorUid;
  final String actorDisplayName;
  final String? activityId;
  final NotificationType notificationType;
  final String title;
  final String message;
  final DateTime? createdAt;
  final bool isRead;
  final ActivityTargetType targetType;
  final String targetId;

  /// Creates an [AppNotification] from a Firestore document snapshot.
  factory AppNotification.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> snapshot, {
    String? recipientUid,
  }) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return AppNotification.fromMap(
      data,
      notificationId: snapshot.id,
      recipientUid: recipientUid,
    );
  }

  /// Creates an [AppNotification] safely from a raw Firestore map.
  factory AppNotification.fromMap(
    Map<String, dynamic> data, {
    required String notificationId,
    String? recipientUid,
  }) {
    final resolvedRecipient =
        _readString(data['recipientUid'], fallback: recipientUid ?? '');
    final resolvedGroupId = _readString(data['groupId']);
    final resolvedGroupName = _readString(data['groupName']);
    final resolvedActorUid = _readString(data['actorUid']);
    final rawActorName = _readString(data['actorDisplayName']);
    final resolvedActorName =
        rawActorName.isNotEmpty ? rawActorName : 'Member';
    final rawActivityId = _readString(data['activityId']);
    final notificationType =
        NotificationType.fromString(_readNullableString(data['notificationType']));
    final rawTitle = _readString(data['title']);
    final rawMessage = _readString(data['message']);
    final targetType =
        ActivityTargetType.fromString(_readNullableString(data['targetType']));
    final resolvedTargetId = _readString(data['targetId']);
    final rawIsRead = data['isRead'];

    return AppNotification(
      notificationId: notificationId.trim(),
      recipientUid: resolvedRecipient,
      groupId: resolvedGroupId,
      groupName: resolvedGroupName,
      actorUid: resolvedActorUid,
      actorDisplayName: resolvedActorName,
      activityId: rawActivityId.isNotEmpty ? rawActivityId : null,
      notificationType: notificationType,
      title: rawTitle.isNotEmpty ? rawTitle : notificationType.defaultTitle,
      message: rawMessage.isNotEmpty
          ? rawMessage
          : (resolvedGroupName.isNotEmpty
              ? '$resolvedActorName made an update in "$resolvedGroupName".'
              : '$resolvedActorName made an update.'),
      createdAt: _parseTimestamp(data['createdAt']),
      isRead: rawIsRead is bool ? rawIsRead : false,
      targetType: targetType,
      targetId: resolvedTargetId,
    );
  }

  /// Serializes this notification for Firestore creation using server time.
  ///
  /// Never stores passwords, auth tokens, or unnecessary personal data.
  Map<String, dynamic> toCreateMap() {
    return <String, dynamic>{
      'notificationId': notificationId,
      'recipientUid': recipientUid,
      'groupId': groupId,
      'groupName': groupName,
      'actorUid': actorUid,
      'actorDisplayName':
          actorDisplayName.trim().isNotEmpty ? actorDisplayName.trim() : 'Member',
      'activityId': activityId,
      'notificationType': notificationType.code,
      'title': title.trim().isNotEmpty ? title.trim() : notificationType.defaultTitle,
      'message': message.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'isRead': isRead,
      'targetType': targetType.code,
      'targetId': targetId,
    };
  }

  AppNotification copyWith({
    bool? isRead,
    String? title,
    String? message,
    DateTime? createdAt,
  }) {
    return AppNotification(
      notificationId: notificationId,
      recipientUid: recipientUid,
      groupId: groupId,
      groupName: groupName,
      actorUid: actorUid,
      actorDisplayName: actorDisplayName,
      activityId: activityId,
      notificationType: notificationType,
      title: title ?? this.title,
      message: message ?? this.message,
      createdAt: createdAt ?? this.createdAt,
      isRead: isRead ?? this.isRead,
      targetType: targetType,
      targetId: targetId,
    );
  }

  static String _readString(dynamic value, {String fallback = ''}) {
    if (value is String) return value.trim();
    return fallback.trim();
  }

  static String? _readNullableString(dynamic value) {
    if (value is String) return value;
    return null;
  }

  static DateTime? _parseTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}
