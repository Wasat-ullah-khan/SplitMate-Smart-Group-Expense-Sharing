import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/app_notification.dart';
import '../models/expense.dart';
import '../models/group.dart';
import '../models/group_activity.dart';
import '../utils/validators.dart';
import 'activity_service.dart';
import 'group_service.dart';
import 'notification_service.dart';

/// Exception thrown by [ExpenseService] containing a user-friendly message.
class ExpenseServiceException implements Exception {
  const ExpenseServiceException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Service wrapping Cloud Firestore operations for group expenses stored at
/// `groups/{groupId}/expenses/{expenseId}`.
class ExpenseService {
  ExpenseService({
    FirebaseFirestore? firestore,
    FirebaseAuth? firebaseAuth,
    GroupService? groupService,
    ActivityService? activityService,
    NotificationService? notificationService,
  })  : _firestore = firestore,
        _firebaseAuth = firebaseAuth,
        _groupService = groupService ??
            GroupService(firestore: firestore, firebaseAuth: firebaseAuth),
        _activityService = activityService,
        _notificationService = notificationService;

  /// Subcollection name under each group document.
  static const String expensesSubcollection = 'expenses';

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _firebaseAuth;
  final GroupService _groupService;
  final ActivityService? _activityService;
  final NotificationService? _notificationService;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;

  DocumentReference<Map<String, dynamic>> _groupDoc(String groupId) {
    return _db.collection(GroupService.groupsCollection).doc(groupId.trim());
  }

  CollectionReference<Map<String, dynamic>> _expensesCollection(String groupId) {
    return _groupDoc(groupId).collection(expensesSubcollection);
  }

  Map<String, dynamic> _revisionBumpFields() => <String, dynamic>{
        'accountingRevision': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      };

  String _requireCurrentUid() {
    final user = _auth.currentUser;
    if (user == null || user.uid.trim().isEmpty) {
      throw const ExpenseServiceException(
        'Please sign in to manage expenses.',
        code: 'unauthenticated',
      );
    }
    return user.uid.trim();
  }

  Future<Group> _requireMemberGroup(String groupId) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const ExpenseServiceException(
        'Invalid group ID.',
        code: 'invalid-argument',
      );
    }

    try {
      final group = await _groupService.getGroup(trimmedGroupId);
      if (group == null) {
        throw const ExpenseServiceException(
          'This group could not be found.',
          code: 'not-found',
        );
      }
      final uid = _requireCurrentUid();
      if (!group.memberIds.contains(uid)) {
        throw const ExpenseServiceException(
          'You do not have permission to access expenses for this group.',
          code: 'permission-denied',
        );
      }
      return group;
    } on GroupServiceException catch (e) {
      throw ExpenseServiceException(e.message, code: e.code);
    }
  }

  ({
    String title,
    String description,
    double amount,
    String category,
    String paidBy,
    List<String> participantIds,
    Map<String, double> splits,
  }) _validateAndBuildPayload({
    required Group group,
    required String title,
    String? description,
    required double amount,
    required String category,
    required String paidBy,
    required List<String> participantIds,
    required ExpenseSplitType splitType,
    Map<String, double>? customSplits,
  }) {
    final trimmedTitle = title.trim();
    final titleError = Validators.expenseTitle(trimmedTitle);
    if (titleError != null) {
      throw ExpenseServiceException(titleError, code: 'invalid-argument');
    }

    final trimmedDescription = (description ?? '').trim();
    final descError = Validators.expenseDescription(trimmedDescription);
    if (descError != null) {
      throw ExpenseServiceException(descError, code: 'invalid-argument');
    }

    if (!amount.isFinite || amount <= 0) {
      throw const ExpenseServiceException(
        'Amount must be greater than zero.',
        code: 'invalid-argument',
      );
    }
    final normalizedAmount = roundAmount(amount);
    if (amountToMinorUnits(normalizedAmount) <= 0) {
      throw const ExpenseServiceException(
        'Amount must be greater than zero.',
        code: 'invalid-argument',
      );
    }

    final trimmedCategory = category.trim();
    if (!kExpenseCategories.contains(trimmedCategory)) {
      throw const ExpenseServiceException(
        'Please select a valid category.',
        code: 'invalid-argument',
      );
    }

    final trimmedPaidBy = paidBy.trim();
    if (trimmedPaidBy.isEmpty || !group.memberIds.contains(trimmedPaidBy)) {
      throw const ExpenseServiceException(
        'Please select a valid group member who paid.',
        code: 'invalid-argument',
      );
    }

    final uniqueParticipants = <String>[];
    for (final raw in participantIds) {
      final uid = raw.trim();
      if (uid.isNotEmpty && !uniqueParticipants.contains(uid)) {
        uniqueParticipants.add(uid);
      }
    }
    if (uniqueParticipants.isEmpty) {
      throw const ExpenseServiceException(
        'Please select at least one participant.',
        code: 'invalid-argument',
      );
    }
    for (final uid in uniqueParticipants) {
      if (!group.memberIds.contains(uid)) {
        throw const ExpenseServiceException(
          'All participants must belong to this group.',
          code: 'invalid-argument',
        );
      }
    }

    final Map<String, double> resolvedSplits;
    if (splitType == ExpenseSplitType.equal) {
      resolvedSplits = calculateEqualSplits(
        totalAmount: normalizedAmount,
        participantIds: uniqueParticipants,
      );
    } else {
      final input = customSplits ?? const <String, double>{};
      final validated = <String, double>{};
      var sumCents = 0;

      for (final uid in uniqueParticipants) {
        final share = input[uid];
        if (share == null || !share.isFinite) {
          throw const ExpenseServiceException(
            'Please enter a valid share for every selected participant.',
            code: 'invalid-argument',
          );
        }
        if (share < 0) {
          throw const ExpenseServiceException(
            'Participant shares cannot be negative.',
            code: 'invalid-argument',
          );
        }
        final cents = amountToMinorUnits(share);
        validated[uid] = minorUnitsToAmount(cents);
        sumCents += cents;
      }

      final totalCents = amountToMinorUnits(normalizedAmount);
      if (sumCents != totalCents) {
        final remaining = minorUnitsToAmount(totalCents - sumCents);
        final absRemaining = remaining.abs().toStringAsFixed(2);
        final detail = remaining > 0
            ? '${group.currencyCode} $absRemaining remaining to assign.'
            : '${group.currencyCode} $absRemaining over the total amount.';
        throw ExpenseServiceException(
          'Custom split shares must equal the total expense. $detail',
          code: 'invalid-argument',
        );
      }

      resolvedSplits = validated;
    }

    return (
      title: trimmedTitle,
      description: trimmedDescription,
      amount: normalizedAmount,
      category: trimmedCategory,
      paidBy: trimmedPaidBy,
      participantIds: List<String>.unmodifiable(uniqueParticipants),
      splits: Map<String, double>.unmodifiable(resolvedSplits),
    );
  }

  /// Adds a new expense under `groups/{groupId}/expenses/{expenseId}`.
  Future<Expense> addExpense({
    required String groupId,
    required String title,
    String? description,
    required double amount,
    required String category,
    required String paidBy,
    required List<String> participantIds,
    required ExpenseSplitType splitType,
    Map<String, double>? customSplits,
  }) async {
    final uid = _requireCurrentUid();
    final group = await _requireMemberGroup(groupId);
    final payload = _validateAndBuildPayload(
      group: group,
      title: title,
      description: description,
      amount: amount,
      category: category,
      paidBy: paidBy,
      participantIds: participantIds,
      splitType: splitType,
      customSplits: customSplits,
    );

    try {
      final docRef = _expensesCollection(group.id).doc();
      final expense = Expense(
        id: docRef.id,
        groupId: group.id,
        title: payload.title,
        description: payload.description,
        amount: payload.amount,
        currencyCode: group.currencyCode,
        category: payload.category,
        paidBy: payload.paidBy,
        participantIds: payload.participantIds,
        splitType: splitType,
        splits: payload.splits,
        createdBy: uid,
      );
      final batch = _db.batch();
      batch.set(docRef, expense.toCreateMap());
      batch.update(_groupDoc(group.id), _revisionBumpFields());
      final activityService = _activityService;
      final notificationService = _notificationService;
      String? actorName;
      GroupActivity? activity;
      if (activityService != null) {
        actorName =
            await activityService.resolveActorDisplayName(actorUid: uid);
        final activityRef = activityService.newActivityDoc(group.id);
        activity = activityService.buildActivity(
          activityId: activityRef.id,
          groupId: group.id,
          actorUid: uid,
          actorDisplayName: actorName,
          actionType: ActivityActionType.expenseAdded,
          targetType: ActivityTargetType.expense,
          targetId: expense.id,
          description: GroupActivity.buildDescription(
            actionType: ActivityActionType.expenseAdded,
            actorDisplayName: actorName,
            subjectName: expense.title,
            formattedAmount: formatAmount(expense.amount, expense.currencyCode),
          ),
        );
        batch.set(activityRef, activity.toCreateMap());
      }
      final recipients = NotificationService.resolveRecipients(
        candidateUids: <String>[...group.memberIds, group.createdBy],
        actorUid: uid,
      );
      final stageInline = notificationService != null &&
          recipients.length <= NotificationService.maxAtomicRecipients;
      String? resolvedActorName = actorName;
      if (notificationService != null) {
        resolvedActorName ??=
            await notificationService.resolveActorDisplayName(actorUid: uid);
        if (stageInline) {
          notificationService.stageNotificationsInBatch(
            batch: batch,
            recipientUids: recipients,
            actorUid: uid,
            actorDisplayName: resolvedActorName,
            groupId: group.id,
            groupName: group.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.expenseAdded,
            title: NotificationType.expenseAdded.defaultTitle,
            message:
                '$resolvedActorName added "${expense.title}" (${formatAmount(expense.amount, expense.currencyCode)}) in "${group.name}".',
            targetType: ActivityTargetType.expense,
            targetId: expense.id,
          );
        }
      }
      await batch.commit();
      if (notificationService != null && !stageInline) {
        await notificationService.createNotificationsChunked(
          recipientUids: recipients,
          actorUid: uid,
          actorDisplayName: resolvedActorName ?? 'Member',
          groupId: group.id,
          groupName: group.name,
          activityId: activity?.activityId,
          notificationType: NotificationType.expenseAdded,
          title: NotificationType.expenseAdded.defaultTitle,
          message:
              '${resolvedActorName ?? 'Member'} added "${expense.title}" (${formatAmount(expense.amount, expense.currencyCode)}) in "${group.name}".',
          targetType: ActivityTargetType.expense,
          targetId: expense.id,
        );
      }
      return expense;
    } on FirebaseException catch (e) {
      throw ExpenseServiceException(mapExpenseError(e), code: e.code);
    } on ExpenseServiceException {
      rethrow;
    } catch (_) {
      throw const ExpenseServiceException(
        'Could not save the expense. Please try again.',
      );
    }
  }

  /// Fetches a single expense by [groupId] and [expenseId].
  Future<Expense?> getExpense({
    required String groupId,
    required String expenseId,
  }) async {
    _requireCurrentUid();
    final group = await _requireMemberGroup(groupId);
    final trimmedExpenseId = expenseId.trim();
    if (trimmedExpenseId.isEmpty) {
      throw const ExpenseServiceException(
        'Invalid expense ID.',
        code: 'invalid-argument',
      );
    }

    try {
      final snapshot =
          await _expensesCollection(group.id).doc(trimmedExpenseId).get();
      if (!snapshot.exists) {
        return null;
      }
      final expense = Expense.fromDocument(snapshot, groupId: group.id);
      if (expense.groupId != group.id) {
        throw const ExpenseServiceException(
          'This expense does not belong to the selected group.',
          code: 'permission-denied',
        );
      }
      return expense;
    } on FirebaseException catch (e) {
      throw ExpenseServiceException(mapExpenseError(e), code: e.code);
    } on ExpenseServiceException {
      rethrow;
    } catch (_) {
      throw const ExpenseServiceException(
        'Could not load expense details. Please try again.',
      );
    }
  }

  /// Retrieves all expenses for [groupId], sorted newest first.
  Future<List<Expense>> getGroupExpenses(String groupId) async {
    _requireCurrentUid();
    final group = await _requireMemberGroup(groupId);

    try {
      final snapshot = await _expensesCollection(group.id).get();
      return _sortExpenses(
        snapshot.docs
            .map((doc) => Expense.fromDocument(doc, groupId: group.id))
            .toList(growable: false),
      );
    } on FirebaseException catch (e) {
      throw ExpenseServiceException(mapExpenseError(e), code: e.code);
    } on ExpenseServiceException {
      rethrow;
    } catch (_) {
      throw const ExpenseServiceException(
        'Could not load expenses. Please try again.',
      );
    }
  }

  /// Streams real-time expense updates for [groupId], sorted newest first.
  Stream<List<Expense>> watchGroupExpenses(String groupId) {
    final String uid;
    try {
      uid = _requireCurrentUid();
    } on ExpenseServiceException catch (e) {
      return Stream.error(e);
    }

    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      return Stream.error(
        const ExpenseServiceException(
          'Invalid group ID.',
          code: 'invalid-argument',
        ),
      );
    }

    return Stream.fromFuture(_requireMemberGroup(trimmedGroupId)).asyncExpand(
      (group) {
        if (!group.memberIds.contains(uid)) {
          return Stream.error(
            const ExpenseServiceException(
              'You do not have permission to view expenses for this group.',
              code: 'permission-denied',
            ),
          );
        }

        return _expensesCollection(group.id)
            .snapshots()
            .map(
              (snapshot) => _sortExpenses(
                snapshot.docs
                    .map((doc) => Expense.fromDocument(doc, groupId: group.id))
                    .toList(growable: false),
              ),
            )
            .handleError((Object error) {
          if (error is FirebaseException) {
            throw ExpenseServiceException(
              mapExpenseError(error),
              code: error.code,
            );
          }
          if (error is ExpenseServiceException) {
            throw error;
          }
          throw const ExpenseServiceException(
            'Could not listen for expense updates. Please try again.',
          );
        });
      },
    );
  }

  /// Updates an existing expense. Only the expense creator may update it.
  Future<Expense> updateExpense({
    required String groupId,
    required String expenseId,
    required String title,
    String? description,
    required double amount,
    required String category,
    required String paidBy,
    required List<String> participantIds,
    required ExpenseSplitType splitType,
    Map<String, double>? customSplits,
  }) async {
    final uid = _requireCurrentUid();
    final group = await _requireMemberGroup(groupId);
    final trimmedExpenseId = expenseId.trim();
    if (trimmedExpenseId.isEmpty) {
      throw const ExpenseServiceException(
        'Invalid expense ID.',
        code: 'invalid-argument',
      );
    }

    final payload = _validateAndBuildPayload(
      group: group,
      title: title,
      description: description,
      amount: amount,
      category: category,
      paidBy: paidBy,
      participantIds: participantIds,
      splitType: splitType,
      customSplits: customSplits,
    );

    try {
      final docRef = _expensesCollection(group.id).doc(trimmedExpenseId);
      final snapshot = await docRef.get();
      if (!snapshot.exists) {
        throw const ExpenseServiceException(
          'This expense could not be found.',
          code: 'not-found',
        );
      }

      final existing = Expense.fromDocument(snapshot, groupId: group.id);
      if (existing.groupId != group.id) {
        throw const ExpenseServiceException(
          'This expense does not belong to the selected group.',
          code: 'permission-denied',
        );
      }
      if (existing.createdBy != uid) {
        throw const ExpenseServiceException(
          'Only the expense creator can edit this expense.',
          code: 'permission-denied',
        );
      }

      final batch = _db.batch();
      batch.update(docRef, <String, dynamic>{
        'title': payload.title,
        'description': payload.description,
        'amount': payload.amount,
        'category': payload.category,
        'paidBy': payload.paidBy,
        'participantIds': payload.participantIds,
        'splitType': splitType.name,
        'splits': payload.splits,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.update(_groupDoc(group.id), _revisionBumpFields());
      final activityService = _activityService;
      final notificationService = _notificationService;
      String? actorName;
      GroupActivity? activity;
      if (activityService != null) {
        actorName =
            await activityService.resolveActorDisplayName(actorUid: uid);
        final activityRef = activityService.newActivityDoc(group.id);
        activity = activityService.buildActivity(
          activityId: activityRef.id,
          groupId: group.id,
          actorUid: uid,
          actorDisplayName: actorName,
          actionType: ActivityActionType.expenseUpdated,
          targetType: ActivityTargetType.expense,
          targetId: existing.id,
          description: GroupActivity.buildDescription(
            actionType: ActivityActionType.expenseUpdated,
            actorDisplayName: actorName,
            subjectName: payload.title,
            formattedAmount: formatAmount(payload.amount, group.currencyCode),
          ),
        );
        batch.set(activityRef, activity.toCreateMap());
      }
      final recipients = NotificationService.resolveRecipients(
        candidateUids: <String>[...group.memberIds, group.createdBy],
        actorUid: uid,
      );
      final stageInline = notificationService != null &&
          recipients.length <= NotificationService.maxAtomicRecipients;
      String? resolvedActorName = actorName;
      if (notificationService != null) {
        resolvedActorName ??=
            await notificationService.resolveActorDisplayName(actorUid: uid);
        if (stageInline) {
          notificationService.stageNotificationsInBatch(
            batch: batch,
            recipientUids: recipients,
            actorUid: uid,
            actorDisplayName: resolvedActorName,
            groupId: group.id,
            groupName: group.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.expenseUpdated,
            title: NotificationType.expenseUpdated.defaultTitle,
            message:
                '$resolvedActorName updated "${payload.title}" (${formatAmount(payload.amount, group.currencyCode)}) in "${group.name}".',
            targetType: ActivityTargetType.expense,
            targetId: existing.id,
          );
        }
      }
      await batch.commit();
      if (notificationService != null && !stageInline) {
        await notificationService.createNotificationsChunked(
          recipientUids: recipients,
          actorUid: uid,
          actorDisplayName: resolvedActorName ?? 'Member',
          groupId: group.id,
          groupName: group.name,
          activityId: activity?.activityId,
          notificationType: NotificationType.expenseUpdated,
          title: NotificationType.expenseUpdated.defaultTitle,
          message:
              '${resolvedActorName ?? 'Member'} updated "${payload.title}" (${formatAmount(payload.amount, group.currencyCode)}) in "${group.name}".',
          targetType: ActivityTargetType.expense,
          targetId: existing.id,
        );
      }

      return existing.copyWith(
        title: payload.title,
        description: payload.description,
        amount: payload.amount,
        category: payload.category,
        paidBy: payload.paidBy,
        participantIds: payload.participantIds,
        splitType: splitType,
        splits: payload.splits,
      );
    } on FirebaseException catch (e) {
      throw ExpenseServiceException(mapExpenseError(e), code: e.code);
    } on ExpenseServiceException {
      rethrow;
    } catch (_) {
      throw const ExpenseServiceException(
        'Could not update the expense. Please try again.',
      );
    }
  }

  /// Deletes an expense document. Only the expense creator may delete it.
  Future<void> deleteExpense({
    required String groupId,
    required String expenseId,
  }) async {
    final uid = _requireCurrentUid();
    final group = await _requireMemberGroup(groupId);
    final trimmedExpenseId = expenseId.trim();
    if (trimmedExpenseId.isEmpty) {
      throw const ExpenseServiceException(
        'Invalid expense ID.',
        code: 'invalid-argument',
      );
    }

    try {
      final docRef = _expensesCollection(group.id).doc(trimmedExpenseId);
      final snapshot = await docRef.get();
      if (!snapshot.exists) {
        throw const ExpenseServiceException(
          'This expense could not be found.',
          code: 'not-found',
        );
      }

      final existing = Expense.fromDocument(snapshot, groupId: group.id);
      if (existing.groupId != group.id) {
        throw const ExpenseServiceException(
          'This expense does not belong to the selected group.',
          code: 'permission-denied',
        );
      }
      if (existing.createdBy != uid) {
        throw const ExpenseServiceException(
          'Only the expense creator can delete this expense.',
          code: 'permission-denied',
        );
      }

      final batch = _db.batch();
      batch.delete(docRef);
      batch.update(_groupDoc(group.id), _revisionBumpFields());
      final activityService = _activityService;
      final notificationService = _notificationService;
      String? actorName;
      GroupActivity? activity;
      if (activityService != null) {
        actorName =
            await activityService.resolveActorDisplayName(actorUid: uid);
        final activityRef = activityService.newActivityDoc(group.id);
        activity = activityService.buildActivity(
          activityId: activityRef.id,
          groupId: group.id,
          actorUid: uid,
          actorDisplayName: actorName,
          actionType: ActivityActionType.expenseDeleted,
          targetType: ActivityTargetType.expense,
          targetId: existing.id,
          description: GroupActivity.buildDescription(
            actionType: ActivityActionType.expenseDeleted,
            actorDisplayName: actorName,
            subjectName: existing.title,
          ),
        );
        batch.set(activityRef, activity.toCreateMap());
      }
      final recipients = NotificationService.resolveRecipients(
        candidateUids: <String>[...group.memberIds, group.createdBy],
        actorUid: uid,
      );
      final stageInline = notificationService != null &&
          recipients.length <= NotificationService.maxAtomicRecipients;
      String? resolvedActorName = actorName;
      if (notificationService != null) {
        resolvedActorName ??=
            await notificationService.resolveActorDisplayName(actorUid: uid);
        if (stageInline) {
          notificationService.stageNotificationsInBatch(
            batch: batch,
            recipientUids: recipients,
            actorUid: uid,
            actorDisplayName: resolvedActorName,
            groupId: group.id,
            groupName: group.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.expenseDeleted,
            title: NotificationType.expenseDeleted.defaultTitle,
            message:
                '$resolvedActorName deleted "${existing.title}" in "${group.name}".',
            targetType: ActivityTargetType.expense,
            targetId: existing.id,
          );
        }
      }
      await batch.commit();
      if (notificationService != null && !stageInline) {
        await notificationService.createNotificationsChunked(
          recipientUids: recipients,
          actorUid: uid,
          actorDisplayName: resolvedActorName ?? 'Member',
          groupId: group.id,
          groupName: group.name,
          activityId: activity?.activityId,
          notificationType: NotificationType.expenseDeleted,
          title: NotificationType.expenseDeleted.defaultTitle,
          message:
              '${resolvedActorName ?? 'Member'} deleted "${existing.title}" in "${group.name}".',
          targetType: ActivityTargetType.expense,
          targetId: existing.id,
        );
      }
    } on FirebaseException catch (e) {
      throw ExpenseServiceException(mapExpenseError(e), code: e.code);
    } on ExpenseServiceException {
      rethrow;
    } catch (_) {
      throw const ExpenseServiceException(
        'Could not delete the expense. Please try again.',
      );
    }
  }

  List<Expense> _sortExpenses(List<Expense> expenses) {
    final sorted = List<Expense>.from(expenses);
    sorted.sort((a, b) {
      final aDate = a.createdAt ?? a.updatedAt;
      final bDate = b.createdAt ?? b.updatedAt;
      if (aDate != null && bDate != null) {
        return bDate.compareTo(aDate);
      }
      if (aDate != null) return -1;
      if (bDate != null) return 1;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return sorted;
  }

  /// Converts a [FirebaseException] from Firestore into a readable message.
  static String mapExpenseError(FirebaseException exception) {
    switch (exception.code) {
      case 'permission-denied':
        return 'You do not have permission to perform this action on the expense.';
      case 'not-found':
        return 'This expense could not be found.';
      case 'unavailable':
        return 'The database service is temporarily unavailable. Please try again.';
      case 'deadline-exceeded':
        return 'The request timed out. Please check your connection and try again.';
      case 'unauthenticated':
        return 'Please sign in again to manage expenses.';
      case 'invalid-argument':
        return 'Invalid expense information provided.';
      default:
        return exception.message ??
            'A database error occurred. Please try again.';
    }
  }
}
