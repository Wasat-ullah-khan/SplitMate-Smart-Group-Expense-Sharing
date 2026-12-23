import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/group.dart';
import '../models/group_activity.dart';
import 'firestore_service.dart';

/// Exception thrown by [ActivityService] containing a readable message.
class ActivityServiceException implements Exception {
  const ActivityServiceException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Service wrapping Cloud Firestore activity timeline operations stored at
/// `groups/{groupId}/activities/{activityId}`.
class ActivityService {
  ActivityService({
    FirebaseFirestore? firestore,
    FirebaseAuth? firebaseAuth,
    FirestoreService? firestoreService,
  })  : _firestore = firestore,
        _firebaseAuth = firebaseAuth,
        _firestoreService =
            firestoreService ?? FirestoreService(firestore: firestore);

  /// Subcollection name under each group document.
  static const String activitiesSubcollection = 'activities';

  /// Default page size loaded initially and per "Load Older" request.
  static const int defaultPageSize = 30;

  static const String _groupsCollection = 'groups';

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _firebaseAuth;
  final FirestoreService _firestoreService;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;

  DocumentReference<Map<String, dynamic>> _groupDoc(String groupId) {
    return _db.collection(_groupsCollection).doc(groupId.trim());
  }

  CollectionReference<Map<String, dynamic>> _activitiesCollection(
    String groupId,
  ) {
    return _groupDoc(groupId).collection(activitiesSubcollection);
  }

  /// Allocates a new unique Firestore document reference for a group activity.
  DocumentReference<Map<String, dynamic>> newActivityDoc(String groupId) {
    return _activitiesCollection(groupId).doc();
  }

  String _requireCurrentUid() {
    final user = _auth.currentUser;
    if (user == null || user.uid.trim().isEmpty) {
      throw const ActivityServiceException(
        'Please sign in to access group activity.',
        code: 'unauthenticated',
      );
    }
    return user.uid.trim();
  }

  Future<void> _requireMemberAccess(String groupId, String uid) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const ActivityServiceException(
        'Invalid group ID.',
        code: 'invalid-argument',
      );
    }
    final groupSnap = await _groupDoc(trimmedGroupId).get();
    if (!groupSnap.exists) {
      throw const ActivityServiceException(
        'This group could not be found.',
        code: 'not-found',
      );
    }
    final group = Group.fromDocument(groupSnap);
    if (!group.memberIds.contains(uid)) {
      throw const ActivityServiceException(
        'You do not have permission to view activity for this group.',
        code: 'permission-denied',
      );
    }
  }

  /// Resolves the best display name for the acting user without inventing one.
  Future<String> resolveActorDisplayName({
    required String actorUid,
    String? fallbackName,
  }) async {
    final trimmedUid = actorUid.trim();
    if (trimmedUid.isNotEmpty) {
      try {
        final profile = await _firestoreService.getUserProfile(trimmedUid);
        final profileName = profile?.displayName.trim() ?? '';
        if (profileName.isNotEmpty) return profileName;
        final profileEmail = profile?.email.trim() ?? '';
        if (profileEmail.isNotEmpty) return profileEmail;
      } catch (_) {
        // Fall back to Firebase Auth metadata below.
      }
    }

    final currentUser = _auth.currentUser;
    if (currentUser != null && currentUser.uid.trim() == trimmedUid) {
      final authName = currentUser.displayName?.trim() ?? '';
      if (authName.isNotEmpty) return authName;
      final authEmail = currentUser.email?.trim() ?? '';
      if (authEmail.isNotEmpty) return authEmail;
    }

    final fallback = (fallbackName ?? '').trim();
    return fallback.isNotEmpty ? fallback : 'Member';
  }

  /// Resolves a readable display name for any referenced member UID.
  Future<String> resolveMemberDisplayName(String uid) async {
    final trimmedUid = uid.trim();
    if (trimmedUid.isEmpty) return 'Member';
    try {
      final profile = await _firestoreService.getUserProfile(trimmedUid);
      final profileName = profile?.displayName.trim() ?? '';
      if (profileName.isNotEmpty) return profileName;
      final profileEmail = profile?.email.trim() ?? '';
      if (profileEmail.isNotEmpty) return profileEmail;
    } catch (_) {
      // Safe fallback below.
    }
    return 'Member';
  }

  /// Builds a [GroupActivity] instance ready for batch/transaction writing.
  GroupActivity buildActivity({
    required String activityId,
    required String groupId,
    required String actorUid,
    required String actorDisplayName,
    required ActivityActionType actionType,
    required ActivityTargetType targetType,
    required String targetId,
    required String description,
  }) {
    return GroupActivity(
      activityId: activityId,
      groupId: groupId.trim(),
      actorUid: actorUid.trim(),
      actorDisplayName:
          actorDisplayName.trim().isNotEmpty ? actorDisplayName.trim() : 'Member',
      actionType: actionType,
      targetType: targetType,
      targetId: targetId.trim(),
      description: description.trim(),
    );
  }

  /// Standalone activity creation for cases outside an existing batch/transaction.
  Future<GroupActivity> createActivity({
    required String groupId,
    required ActivityActionType actionType,
    required ActivityTargetType targetType,
    required String targetId,
    required String description,
    String? actorDisplayName,
  }) async {
    final uid = _requireCurrentUid();
    final trimmedGroupId = groupId.trim();
    try {
      await _requireMemberAccess(trimmedGroupId, uid);
      final resolvedActor = await resolveActorDisplayName(
        actorUid: uid,
        fallbackName: actorDisplayName,
      );
      final docRef = newActivityDoc(trimmedGroupId);
      final activity = buildActivity(
        activityId: docRef.id,
        groupId: trimmedGroupId,
        actorUid: uid,
        actorDisplayName: resolvedActor,
        actionType: actionType,
        targetType: targetType,
        targetId: targetId,
        description: description,
      );
      await docRef.set(activity.toCreateMap());
      return activity;
    } on FirebaseException catch (e) {
      throw ActivityServiceException(mapActivityError(e), code: e.code);
    } on ActivityServiceException {
      rethrow;
    } catch (_) {
      throw const ActivityServiceException(
        'Could not record group activity. Please try again.',
      );
    }
  }

  /// Fetches a page of activities for [groupId], newest first.
  ///
  /// Pass [startAfterCreatedAt] from the oldest currently loaded activity to
  /// load the next older page.
  Future<List<GroupActivity>> getGroupActivities(
    String groupId, {
    int limit = defaultPageSize,
    DateTime? startAfterCreatedAt,
  }) async {
    final uid = _requireCurrentUid();
    final trimmedGroupId = groupId.trim();
    final effectiveLimit = limit > 0 ? limit : defaultPageSize;

    try {
      await _requireMemberAccess(trimmedGroupId, uid);
      Query<Map<String, dynamic>> query = _activitiesCollection(trimmedGroupId)
          .orderBy('createdAt', descending: true);
      if (startAfterCreatedAt != null) {
        query = query.startAfter([Timestamp.fromDate(startAfterCreatedAt)]);
      }
      final snapshot = await query.limit(effectiveLimit).get();
      return _sortActivities(
        snapshot.docs
            .map((doc) => GroupActivity.fromDocument(doc, groupId: trimmedGroupId))
            .toList(growable: false),
      );
    } on FirebaseException catch (e) {
      throw ActivityServiceException(mapActivityError(e), code: e.code);
    } on ActivityServiceException {
      rethrow;
    } catch (_) {
      throw const ActivityServiceException(
        'Could not load group activity. Please try again.',
      );
    }
  }

  /// Streams real-time activity updates for [groupId], ordered newest first,
  /// limited to the latest [limit] entries.
  Stream<List<GroupActivity>> watchGroupActivities(
    String groupId, {
    int limit = defaultPageSize,
  }) {
    final String uid;
    try {
      uid = _requireCurrentUid();
    } on ActivityServiceException catch (e) {
      return Stream.error(e);
    }

    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      return Stream.error(
        const ActivityServiceException(
          'Invalid group ID.',
          code: 'invalid-argument',
        ),
      );
    }
    final effectiveLimit = limit > 0 ? limit : defaultPageSize;

    return Stream.fromFuture(_requireMemberAccess(trimmedGroupId, uid))
        .asyncExpand((_) {
      return _activitiesCollection(trimmedGroupId)
          .orderBy('createdAt', descending: true)
          .limit(effectiveLimit)
          .snapshots()
          .map(
            (snapshot) => _sortActivities(
              snapshot.docs
                  .map(
                    (doc) =>
                        GroupActivity.fromDocument(doc, groupId: trimmedGroupId),
                  )
                  .toList(growable: false),
            ),
          )
          .handleError((Object error) {
        if (error is FirebaseException) {
          throw ActivityServiceException(
            mapActivityError(error),
            code: error.code,
          );
        }
        if (error is ActivityServiceException) {
          throw error;
        }
        throw const ActivityServiceException(
          'Could not listen for group activity updates. Please try again.',
        );
      });
    });
  }

  List<GroupActivity> _sortActivities(List<GroupActivity> items) {
    final sorted = List<GroupActivity>.from(items);
    sorted.sort((a, b) {
      final aDate = a.createdAt;
      final bDate = b.createdAt;
      if (aDate != null && bDate != null) {
        final cmp = bDate.compareTo(aDate);
        if (cmp != 0) return cmp;
      } else if (aDate == null && bDate != null) {
        // Pending server timestamp items stay at the top until synced.
        return -1;
      } else if (aDate != null && bDate == null) {
        return 1;
      }
      return b.activityId.compareTo(a.activityId);
    });
    return sorted;
  }

  /// Converts a Firestore [FirebaseException] into a readable message.
  static String mapActivityError(FirebaseException exception) {
    switch (exception.code) {
      case 'permission-denied':
        return 'You do not have permission to access activity for this group.';
      case 'not-found':
        return 'This group activity could not be found.';
      case 'unavailable':
        return 'Service temporarily unavailable. Please check your connection.';
      default:
        return exception.message ??
            'Activity operation failed. Please try again.';
    }
  }
}
