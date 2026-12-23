import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/app_notification.dart';
import '../models/group.dart';
import '../models/group_activity.dart';
import '../models/user_profile.dart';
import '../utils/validators.dart';
import 'activity_service.dart';
import 'firestore_service.dart';
import 'notification_service.dart';

/// Exception thrown by [GroupService] containing a user-friendly error message.
class GroupServiceException implements Exception {
  const GroupServiceException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Service wrapping Cloud Firestore operations for SplitMate groups.
class GroupService {
  GroupService({
    FirebaseFirestore? firestore,
    FirebaseAuth? firebaseAuth,
    FirestoreService? firestoreService,
    ActivityService? activityService,
    NotificationService? notificationService,
  })  : _firestore = firestore,
        _firebaseAuth = firebaseAuth,
        _firestoreService =
            firestoreService ?? FirestoreService(firestore: firestore),
        _activityService = activityService,
        _notificationService = notificationService;

  /// Top-level Firestore collection storing group documents.
  static const String groupsCollection = 'groups';

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _firebaseAuth;
  final FirestoreService _firestoreService;
  final ActivityService? _activityService;
  final NotificationService? _notificationService;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _groups =>
      _db.collection(groupsCollection);

  /// Returns the currently authenticated user's UID or throws if signed out.
  String _requireCurrentUid() {
    final user = _auth.currentUser;
    if (user == null || user.uid.trim().isEmpty) {
      throw const GroupServiceException(
        'Please sign in to manage groups.',
        code: 'unauthenticated',
      );
    }
    return user.uid.trim();
  }

  /// Creates a new group document under `groups/{groupId}` owned by the
  /// currently authenticated Firebase user.
  Future<Group> createGroup({
    required String name,
    String? description,
    required String currencyCode,
  }) async {
    final uid = _requireCurrentUid();

    final trimmedName = name.trim();
    final nameError = Validators.groupName(trimmedName);
    if (nameError != null) {
      throw GroupServiceException(nameError, code: 'invalid-argument');
    }

    final trimmedDescription = (description ?? '').trim();
    final descriptionError = Validators.groupDescription(trimmedDescription);
    if (descriptionError != null) {
      throw GroupServiceException(descriptionError, code: 'invalid-argument');
    }

    final normalizedCurrency = currencyCode.trim().toUpperCase();
    if (normalizedCurrency.isEmpty) {
      throw const GroupServiceException(
        'Please select a valid currency.',
        code: 'invalid-argument',
      );
    }

    try {
      final docRef = _groups.doc();
      final group = Group(
        id: docRef.id,
        name: trimmedName,
        description: trimmedDescription,
        currencyCode: normalizedCurrency,
        createdBy: uid,
        memberIds: [uid],
      );
      final activityService = _activityService;
      if (activityService != null) {
        final actorName =
            await activityService.resolveActorDisplayName(actorUid: uid);
        final activityRef = activityService.newActivityDoc(group.id);
        final activity = activityService.buildActivity(
          activityId: activityRef.id,
          groupId: group.id,
          actorUid: uid,
          actorDisplayName: actorName,
          actionType: ActivityActionType.groupCreated,
          targetType: ActivityTargetType.group,
          targetId: group.id,
          description: GroupActivity.buildDescription(
            actionType: ActivityActionType.groupCreated,
            actorDisplayName: actorName,
            subjectName: group.name,
          ),
        );
        final batch = _db.batch();
        batch.set(docRef, group.toCreateMap());
        batch.set(activityRef, activity.toCreateMap());
        await batch.commit();
      } else {
        await docRef.set(group.toCreateMap());
      }
      return group;
    } on FirebaseException catch (e) {
      throw GroupServiceException(mapGroupError(e), code: e.code);
    } on GroupServiceException {
      rethrow;
    } catch (_) {
      throw const GroupServiceException(
        'Could not create the group. Please try again.',
      );
    }
  }

  /// Fetches a single group by [groupId], returning `null` if it does not exist.
  Future<Group?> getGroup(String groupId) async {
    final uid = _requireCurrentUid();
    final trimmedId = groupId.trim();
    if (trimmedId.isEmpty) {
      throw const GroupServiceException(
        'Invalid group ID.',
        code: 'invalid-argument',
      );
    }

    try {
      final snapshot = await _groups.doc(trimmedId).get();
      if (!snapshot.exists) {
        return null;
      }
      final group = Group.fromDocument(snapshot);
      if (!group.memberIds.contains(uid)) {
        throw const GroupServiceException(
          'You do not have permission to view this group.',
          code: 'permission-denied',
        );
      }
      return group;
    } on FirebaseException catch (e) {
      throw GroupServiceException(mapGroupError(e), code: e.code);
    } on GroupServiceException {
      rethrow;
    } catch (_) {
      throw const GroupServiceException(
        'Could not load group details. Please try again.',
      );
    }
  }

  /// Retrieves all groups where the currently authenticated user is a member.
  Future<List<Group>> getUserGroups() async {
    final uid = _requireCurrentUid();

    try {
      final querySnapshot =
          await _groups.where('memberIds', arrayContains: uid).get();
      return _sortGroups(
        querySnapshot.docs.map(Group.fromDocument).toList(growable: false),
      );
    } on FirebaseException catch (e) {
      throw GroupServiceException(mapGroupError(e), code: e.code);
    } on GroupServiceException {
      rethrow;
    } catch (_) {
      throw const GroupServiceException(
        'Could not load your groups. Please try again.',
      );
    }
  }

  /// Streams real-time updates for groups where the current user is a member.
  Stream<List<Group>> watchUserGroups() {
    final String uid;
    try {
      uid = _requireCurrentUid();
    } on GroupServiceException catch (e) {
      return Stream.error(e);
    }

    return _groups
        .where('memberIds', arrayContains: uid)
        .snapshots()
        .map(
          (snapshot) => _sortGroups(
            snapshot.docs.map(Group.fromDocument).toList(growable: false),
          ),
        )
        .handleError((Object error) {
      if (error is FirebaseException) {
        throw GroupServiceException(mapGroupError(error), code: error.code);
      }
      if (error is GroupServiceException) {
        throw error;
      }
      throw const GroupServiceException(
        'Could not listen for group updates. Please try again.',
      );
    });
  }

  /// Updates editable group fields. Only the group creator may update a group.
  Future<Group> updateGroup({
    required String groupId,
    required String name,
    String? description,
    required String currencyCode,
  }) async {
    final uid = _requireCurrentUid();
    final trimmedId = groupId.trim();
    if (trimmedId.isEmpty) {
      throw const GroupServiceException(
        'Invalid group ID.',
        code: 'invalid-argument',
      );
    }

    final trimmedName = name.trim();
    final nameError = Validators.groupName(trimmedName);
    if (nameError != null) {
      throw GroupServiceException(nameError, code: 'invalid-argument');
    }

    final trimmedDescription = (description ?? '').trim();
    final descriptionError = Validators.groupDescription(trimmedDescription);
    if (descriptionError != null) {
      throw GroupServiceException(descriptionError, code: 'invalid-argument');
    }

    final normalizedCurrency = currencyCode.trim().toUpperCase();
    if (normalizedCurrency.isEmpty) {
      throw const GroupServiceException(
        'Please select a valid currency.',
        code: 'invalid-argument',
      );
    }

    try {
      final docRef = _groups.doc(trimmedId);
      final snapshot = await docRef.get();
      if (!snapshot.exists) {
        throw const GroupServiceException(
          'This group could not be found.',
          code: 'not-found',
        );
      }

      final existing = Group.fromDocument(snapshot);
      if (existing.createdBy != uid) {
        throw const GroupServiceException(
          'Only the group creator can edit this group.',
          code: 'permission-denied',
        );
      }

      await docRef.update(<String, dynamic>{
        'name': trimmedName,
        'description': trimmedDescription,
        'currencyCode': normalizedCurrency,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      return existing.copyWith(
        name: trimmedName,
        description: trimmedDescription,
        currencyCode: normalizedCurrency,
      );
    } on FirebaseException catch (e) {
      throw GroupServiceException(mapGroupError(e), code: e.code);
    } on GroupServiceException {
      rethrow;
    } catch (_) {
      throw const GroupServiceException(
        'Could not update the group. Please try again.',
      );
    }
  }

  /// Deletes a group document. Only the group creator may delete a group.
  Future<void> deleteGroup(String groupId) async {
    final uid = _requireCurrentUid();
    final trimmedId = groupId.trim();
    if (trimmedId.isEmpty) {
      throw const GroupServiceException(
        'Invalid group ID.',
        code: 'invalid-argument',
      );
    }

    try {
      final docRef = _groups.doc(trimmedId);
      final snapshot = await docRef.get();
      if (!snapshot.exists) {
        throw const GroupServiceException(
          'This group could not be found.',
          code: 'not-found',
        );
      }

      final existing = Group.fromDocument(snapshot);
      if (existing.createdBy != uid) {
        throw const GroupServiceException(
          'Only the group creator can delete this group.',
          code: 'permission-denied',
        );
      }

      await docRef.delete();
    } on FirebaseException catch (e) {
      throw GroupServiceException(mapGroupError(e), code: e.code);
    } on GroupServiceException {
      rethrow;
    } catch (_) {
      throw const GroupServiceException(
        'Could not delete the group. Please try again.',
      );
    }
  }

  /// Adds an existing registered SplitMate user to [groupId] by [email].
  ///
  /// Only the group creator may add members. Returns the added [UserProfile].
  Future<UserProfile> addMemberByEmail({
    required String groupId,
    required String email,
  }) async {
    final uid = _requireCurrentUid();
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupServiceException(
        'Invalid group ID.',
        code: 'invalid-argument',
      );
    }

    final normalizedEmail = Validators.normalizeEmail(email);
    final emailError = Validators.email(normalizedEmail);
    if (emailError != null) {
      throw GroupServiceException(emailError, code: 'invalid-argument');
    }

    try {
      final docRef = _groups.doc(trimmedGroupId);
      final snapshot = await docRef.get();
      if (!snapshot.exists) {
        throw const GroupServiceException(
          'This group could not be found.',
          code: 'not-found',
        );
      }

      final existing = Group.fromDocument(snapshot);
      if (existing.createdBy != uid) {
        throw const GroupServiceException(
          'Only the group creator can add members.',
          code: 'permission-denied',
        );
      }

      final profile = await _firestoreService.findUserByEmail(normalizedEmail);
      if (profile == null) {
        throw const GroupServiceException(
          'No SplitMate account found with this email.',
          code: 'not-found',
        );
      }

      if (profile.uid == existing.createdBy) {
        throw const GroupServiceException(
          'The group creator is already a member of this group.',
          code: 'already-exists',
        );
      }

      if (existing.memberIds.contains(profile.uid)) {
        throw const GroupServiceException(
          'This user is already a member of this group.',
          code: 'already-exists',
        );
      }

      final activityService = _activityService;
      final notificationService = _notificationService;
      final memberLabel = profile.displayName.trim().isNotEmpty
          ? profile.displayName.trim()
          : profile.email;
      String? actorName;
      GroupActivity? activity;
      DocumentReference<Map<String, dynamic>>? activityRef;
      if (activityService != null) {
        actorName =
            await activityService.resolveActorDisplayName(actorUid: uid);
        activityRef = activityService.newActivityDoc(trimmedGroupId);
        activity = activityService.buildActivity(
          activityId: activityRef.id,
          groupId: trimmedGroupId,
          actorUid: uid,
          actorDisplayName: actorName,
          actionType: ActivityActionType.memberAdded,
          targetType: ActivityTargetType.member,
          targetId: profile.uid,
          description: GroupActivity.buildDescription(
            actionType: ActivityActionType.memberAdded,
            actorDisplayName: actorName,
            subjectName: memberLabel,
          ),
        );
      }

      if (activityService != null || notificationService != null) {
        final recipients = NotificationService.resolveRecipients(
          candidateUids: <String>[
            profile.uid,
            ...existing.memberIds,
            existing.createdBy,
          ],
          actorUid: uid,
        );
        final resolvedActorName = actorName ??
            await notificationService!.resolveActorDisplayName(actorUid: uid);
        final stageInline = notificationService != null &&
            recipients.length <= NotificationService.maxAtomicRecipients;
        String memberAddedMessage(String recipientUid) {
          if (recipientUid == profile.uid) {
            return '$resolvedActorName added you to "${existing.name}".';
          }
          return '$resolvedActorName added $memberLabel to "${existing.name}".';
        }

        final batch = _db.batch();
        batch.update(docRef, <String, dynamic>{
          'memberIds': FieldValue.arrayUnion(<String>[profile.uid]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        if (activityRef != null && activity != null) {
          batch.set(activityRef, activity.toCreateMap());
        }
        if (stageInline) {
          notificationService.stageNotificationsInBatch(
            batch: batch,
            recipientUids: recipients,
            actorUid: uid,
            actorDisplayName: resolvedActorName,
            groupId: trimmedGroupId,
            groupName: existing.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.memberAdded,
            title: NotificationType.memberAdded.defaultTitle,
            message:
                '$resolvedActorName added $memberLabel to "${existing.name}".',
            messageForRecipient: memberAddedMessage,
            targetType: ActivityTargetType.member,
            targetId: profile.uid,
          );
        }
        await batch.commit();

        if (notificationService != null && !stageInline) {
          await notificationService.createNotificationsChunked(
            recipientUids: recipients,
            actorUid: uid,
            actorDisplayName: resolvedActorName,
            groupId: trimmedGroupId,
            groupName: existing.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.memberAdded,
            title: NotificationType.memberAdded.defaultTitle,
            message:
                '$resolvedActorName added $memberLabel to "${existing.name}".',
            messageForRecipient: memberAddedMessage,
            targetType: ActivityTargetType.member,
            targetId: profile.uid,
          );
        }
      } else {
        await docRef.update(<String, dynamic>{
          'memberIds': FieldValue.arrayUnion(<String>[profile.uid]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      return profile;
    } on FirebaseException catch (e) {
      throw GroupServiceException(mapGroupError(e), code: e.code);
    } on FirestoreServiceException catch (e) {
      throw GroupServiceException(e.message, code: e.code);
    } on GroupServiceException {
      rethrow;
    } catch (_) {
      throw const GroupServiceException(
        'Could not add the member. Please try again.',
      );
    }
  }

  /// Removes [memberUid] from [groupId].
  ///
  /// Only the group creator may remove members, and the creator cannot be removed.
  Future<void> removeMember({
    required String groupId,
    required String memberUid,
  }) async {
    final uid = _requireCurrentUid();
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const GroupServiceException(
        'Invalid group ID.',
        code: 'invalid-argument',
      );
    }

    final trimmedMemberUid = memberUid.trim();
    if (trimmedMemberUid.isEmpty) {
      throw const GroupServiceException(
        'Invalid member ID.',
        code: 'invalid-argument',
      );
    }

    try {
      final docRef = _groups.doc(trimmedGroupId);
      final snapshot = await docRef.get();
      if (!snapshot.exists) {
        throw const GroupServiceException(
          'This group could not be found.',
          code: 'not-found',
        );
      }

      final existing = Group.fromDocument(snapshot);
      if (existing.createdBy != uid) {
        throw const GroupServiceException(
          'Only the group creator can remove members.',
          code: 'permission-denied',
        );
      }

      if (trimmedMemberUid == existing.createdBy) {
        throw const GroupServiceException(
          'The group creator cannot be removed from the group.',
          code: 'invalid-argument',
        );
      }

      if (!existing.memberIds.contains(trimmedMemberUid)) {
        throw const GroupServiceException(
          'This user is not a member of this group.',
          code: 'not-found',
        );
      }

      final activityService = _activityService;
      final notificationService = _notificationService;
      if (activityService != null || notificationService != null) {
        String? actorName;
        String removedName = 'Member';
        GroupActivity? activity;
        DocumentReference<Map<String, dynamic>>? activityRef;
        if (activityService != null) {
          actorName =
              await activityService.resolveActorDisplayName(actorUid: uid);
          removedName =
              await activityService.resolveMemberDisplayName(trimmedMemberUid);
          activityRef = activityService.newActivityDoc(trimmedGroupId);
          activity = activityService.buildActivity(
            activityId: activityRef.id,
            groupId: trimmedGroupId,
            actorUid: uid,
            actorDisplayName: actorName,
            actionType: ActivityActionType.memberRemoved,
            targetType: ActivityTargetType.member,
            targetId: trimmedMemberUid,
            description: GroupActivity.buildDescription(
              actionType: ActivityActionType.memberRemoved,
              actorDisplayName: actorName,
              subjectName: removedName,
            ),
          );
        } else if (notificationService != null) {
          actorName =
              await notificationService.resolveActorDisplayName(actorUid: uid);
          try {
            final removedProfile =
                await _firestoreService.getUserProfile(trimmedMemberUid);
            final display = removedProfile?.displayName.trim() ?? '';
            final email = removedProfile?.email.trim() ?? '';
            if (display.isNotEmpty) {
              removedName = display;
            } else if (email.isNotEmpty) {
              removedName = email;
            }
          } catch (_) {
            removedName = 'Member';
          }
        }

        final resolvedActorName = actorName ?? 'Member';
        final recipients = NotificationService.resolveRecipients(
          candidateUids: <String>[
            ...existing.memberIds,
            existing.createdBy,
            trimmedMemberUid,
          ],
          actorUid: uid,
        );
        final stageInline = notificationService != null &&
            recipients.length <= NotificationService.maxAtomicRecipients;
        String memberRemovedMessage(String recipientUid) {
          if (recipientUid == trimmedMemberUid) {
            return '$resolvedActorName removed you from "${existing.name}".';
          }
          return '$resolvedActorName removed $removedName from "${existing.name}".';
        }

        final batch = _db.batch();
        batch.update(docRef, <String, dynamic>{
          'memberIds': FieldValue.arrayRemove(<String>[trimmedMemberUid]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        if (activityRef != null && activity != null) {
          batch.set(activityRef, activity.toCreateMap());
        }
        if (stageInline) {
          notificationService.stageNotificationsInBatch(
            batch: batch,
            recipientUids: recipients,
            actorUid: uid,
            actorDisplayName: resolvedActorName,
            groupId: trimmedGroupId,
            groupName: existing.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.memberRemoved,
            title: NotificationType.memberRemoved.defaultTitle,
            message:
                '$resolvedActorName removed $removedName from "${existing.name}".',
            messageForRecipient: memberRemovedMessage,
            targetType: ActivityTargetType.member,
            targetId: trimmedMemberUid,
          );
        }
        await batch.commit();

        if (notificationService != null && !stageInline) {
          await notificationService.createNotificationsChunked(
            recipientUids: recipients,
            actorUid: uid,
            actorDisplayName: resolvedActorName,
            groupId: trimmedGroupId,
            groupName: existing.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.memberRemoved,
            title: NotificationType.memberRemoved.defaultTitle,
            message:
                '$resolvedActorName removed $removedName from "${existing.name}".',
            messageForRecipient: memberRemovedMessage,
            targetType: ActivityTargetType.member,
            targetId: trimmedMemberUid,
          );
        }
      } else {
        await docRef.update(<String, dynamic>{
          'memberIds': FieldValue.arrayRemove(<String>[trimmedMemberUid]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } on FirebaseException catch (e) {
      throw GroupServiceException(mapGroupError(e), code: e.code);
    } on GroupServiceException {
      rethrow;
    } catch (_) {
      throw const GroupServiceException(
        'Could not remove the member. Please try again.',
      );
    }
  }

  List<Group> _sortGroups(List<Group> groups) {
    final sorted = List<Group>.from(groups);
    sorted.sort((a, b) {
      final aDate = a.updatedAt ?? a.createdAt;
      final bDate = b.updatedAt ?? b.createdAt;
      if (aDate != null && bDate != null) {
        return bDate.compareTo(aDate);
      }
      if (aDate != null) return -1;
      if (bDate != null) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return sorted;
  }

  /// Converts a [FirebaseException] from Firestore into a readable message.
  static String mapGroupError(FirebaseException exception) {
    switch (exception.code) {
      case 'permission-denied':
        return 'You do not have permission to perform this action on the group.';
      case 'not-found':
        return 'This group could not be found.';
      case 'unavailable':
        return 'The database service is temporarily unavailable. Please try again.';
      case 'deadline-exceeded':
        return 'The request timed out. Please check your connection and try again.';
      case 'unauthenticated':
        return 'Please sign in again to manage your groups.';
      case 'invalid-argument':
        return 'Invalid group information provided.';
      default:
        return exception.message ??
            'A database error occurred. Please try again.';
    }
  }
}
