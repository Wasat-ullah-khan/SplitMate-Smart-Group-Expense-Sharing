import 'package:cloud_firestore/cloud_firestore.dart';

/// Consistent action types recorded in `groups/{groupId}/activities/{activityId}`.
enum ActivityActionType {
  groupCreated('GROUP_CREATED'),
  memberAdded('MEMBER_ADDED'),
  memberRemoved('MEMBER_REMOVED'),
  expenseAdded('EXPENSE_ADDED'),
  expenseUpdated('EXPENSE_UPDATED'),
  expenseDeleted('EXPENSE_DELETED'),
  settlementRequested('SETTLEMENT_REQUESTED'),
  settlementApproved('SETTLEMENT_APPROVED'),
  settlementRejected('SETTLEMENT_REJECTED'),
  settlementRecorded('SETTLEMENT_RECORDED'),
  joinRequested('JOIN_REQUESTED'),
  joinRequestApproved('JOIN_REQUEST_APPROVED'),
  joinRequestRejected('JOIN_REQUEST_REJECTED');

  const ActivityActionType(this.code);

  final String code;

  /// Human-readable short title for timeline display.
  String get label => switch (this) {
        ActivityActionType.groupCreated => 'Group Created',
        ActivityActionType.memberAdded => 'Member Added',
        ActivityActionType.memberRemoved => 'Member Removed',
        ActivityActionType.expenseAdded => 'Expense Added',
        ActivityActionType.expenseUpdated => 'Expense Updated',
        ActivityActionType.expenseDeleted => 'Expense Deleted',
        ActivityActionType.settlementRequested => 'Settlement Requested',
        ActivityActionType.settlementApproved => 'Settlement Approved',
        ActivityActionType.settlementRejected => 'Settlement Rejected',
        ActivityActionType.settlementRecorded => 'Settlement Recorded',
        ActivityActionType.joinRequested => 'Join Requested',
        ActivityActionType.joinRequestApproved => 'Join Request Approved',
        ActivityActionType.joinRequestRejected => 'Join Request Rejected',
      };

  /// Parses a stored wire string safely without throwing on unknown values.
  static ActivityActionType fromString(String? value) {
    final normalized = value?.trim().toUpperCase() ?? '';
    for (final action in ActivityActionType.values) {
      if (action.code == normalized || action.name.toUpperCase() == normalized) {
        return action;
      }
    }
    return ActivityActionType.groupCreated;
  }
}

/// Target record type referenced by a [GroupActivity].
enum ActivityTargetType {
  group('GROUP'),
  member('MEMBER'),
  expense('EXPENSE'),
  settlement('SETTLEMENT');

  const ActivityTargetType(this.code);

  final String code;

  /// Parses a stored wire string safely without throwing on unknown values.
  static ActivityTargetType fromString(String? value) {
    final normalized = value?.trim().toUpperCase() ?? '';
    for (final target in ActivityTargetType.values) {
      if (target.code == normalized || target.name.toUpperCase() == normalized) {
        return target;
      }
    }
    return ActivityTargetType.group;
  }
}

/// Immutable audit-style record stored at
/// `groups/{groupId}/activities/{activityId}`.
///
/// Never stores passwords, auth tokens, or unnecessary personal data.
class GroupActivity {
  const GroupActivity({
    required this.activityId,
    required this.groupId,
    required this.actorUid,
    required this.actorDisplayName,
    required this.actionType,
    required this.targetType,
    required this.targetId,
    required this.description,
    this.createdAt,
  });

  final String activityId;
  final String groupId;
  final String actorUid;
  final String actorDisplayName;
  final ActivityActionType actionType;
  final ActivityTargetType targetType;
  final String targetId;
  final String description;
  final DateTime? createdAt;

  /// Builds a consistent, readable sentence describing an activity event.
  static String buildDescription({
    required ActivityActionType actionType,
    required String actorDisplayName,
    String? subjectName,
    String? formattedAmount,
    String? targetName,
  }) {
    final actor = actorDisplayName.trim().isNotEmpty
        ? actorDisplayName.trim()
        : 'Member';
    final subject = (subjectName ?? '').trim();
    final target = (targetName ?? '').trim();
    final amount = (formattedAmount ?? '').trim();

    return switch (actionType) {
      ActivityActionType.groupCreated => subject.isNotEmpty
          ? '$actor created group "$subject".'
          : '$actor created this group.',
      ActivityActionType.memberAdded => subject.isNotEmpty
          ? '$actor added $subject to the group.'
          : '$actor added a member to the group.',
      ActivityActionType.memberRemoved => subject.isNotEmpty
          ? '$actor removed $subject from the group.'
          : '$actor removed a member from the group.',
      ActivityActionType.expenseAdded =>
        amount.isNotEmpty && subject.isNotEmpty
            ? '$actor added expense "$subject" ($amount).'
            : (subject.isNotEmpty
                ? '$actor added expense "$subject".'
                : '$actor added an expense.'),
      ActivityActionType.expenseUpdated =>
        amount.isNotEmpty && subject.isNotEmpty
            ? '$actor updated expense "$subject" ($amount).'
            : (subject.isNotEmpty
                ? '$actor updated expense "$subject".'
                : '$actor updated an expense.'),
      ActivityActionType.expenseDeleted => subject.isNotEmpty
          ? '$actor deleted expense "$subject".'
          : '$actor deleted an expense.',
      ActivityActionType.settlementRequested =>
        amount.isNotEmpty && subject.isNotEmpty && target.isNotEmpty
            ? '$actor requested a settlement: $subject pays $target $amount.'
            : (amount.isNotEmpty
                ? '$actor requested a settlement of $amount.'
                : '$actor requested a settlement.'),
      ActivityActionType.settlementApproved =>
        amount.isNotEmpty && subject.isNotEmpty && target.isNotEmpty
            ? '$actor approved settlement: $subject paid $target $amount.'
            : (amount.isNotEmpty
                ? '$actor approved a settlement of $amount.'
                : '$actor approved a settlement.'),
      ActivityActionType.settlementRejected =>
        amount.isNotEmpty && subject.isNotEmpty && target.isNotEmpty
            ? '$actor rejected settlement request: $subject paying $target $amount.'
            : (amount.isNotEmpty
                ? '$actor rejected a settlement request of $amount.'
                : '$actor rejected a settlement request.'),
      ActivityActionType.settlementRecorded =>
        amount.isNotEmpty && subject.isNotEmpty && target.isNotEmpty
            ? '$actor recorded settlement: $subject paid $target $amount.'
            : (amount.isNotEmpty
                ? '$actor recorded a settlement of $amount.'
                : '$actor recorded a settlement.'),
      ActivityActionType.joinRequested => subject.isNotEmpty
          ? '$actor requested to join group "$subject".'
          : '$actor requested to join the group.',
      ActivityActionType.joinRequestApproved => subject.isNotEmpty
          ? '$actor approved $subject\'s request to join the group.'
          : '$actor approved a join request.',
      ActivityActionType.joinRequestRejected => subject.isNotEmpty
          ? '$actor rejected $subject\'s request to join the group.'
          : '$actor rejected a join request.',
    };
  }

  /// Creates a [GroupActivity] from a Firestore document snapshot.
  factory GroupActivity.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> snapshot, {
    String? groupId,
  }) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return GroupActivity.fromMap(
      data,
      activityId: snapshot.id,
      groupId: groupId,
    );
  }

  /// Creates a [GroupActivity] safely from a raw Firestore map.
  factory GroupActivity.fromMap(
    Map<String, dynamic> data, {
    required String activityId,
    String? groupId,
  }) {
    final rawGroupId = (data['groupId'] as String? ?? groupId ?? '').trim();
    final rawActorUid = (data['actorUid'] as String? ?? '').trim();
    final rawActorName = (data['actorDisplayName'] as String? ?? '').trim();
    final resolvedActorName =
        rawActorName.isNotEmpty ? rawActorName : 'Member';
    final actionType =
        ActivityActionType.fromString(data['actionType'] as String?);
    final targetType =
        ActivityTargetType.fromString(data['targetType'] as String?);
    final rawTargetId = (data['targetId'] as String? ?? '').trim();
    final rawDescription = (data['description'] as String? ?? '').trim();

    return GroupActivity(
      activityId: activityId,
      groupId: rawGroupId,
      actorUid: rawActorUid,
      actorDisplayName: resolvedActorName,
      actionType: actionType,
      targetType: targetType,
      targetId: rawTargetId,
      description: rawDescription.isNotEmpty
          ? rawDescription
          : buildDescription(
              actionType: actionType,
              actorDisplayName: resolvedActorName,
            ),
      createdAt: _parseTimestamp(data['createdAt']),
    );
  }

  /// Serializes this activity for initial Firestore creation using server time.
  Map<String, dynamic> toCreateMap() {
    return <String, dynamic>{
      'activityId': activityId,
      'groupId': groupId,
      'actorUid': actorUid,
      'actorDisplayName':
          actorDisplayName.trim().isNotEmpty ? actorDisplayName.trim() : 'Member',
      'actionType': actionType.code,
      'targetType': targetType.code,
      'targetId': targetId,
      'description': description,
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  static DateTime? _parseTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}
