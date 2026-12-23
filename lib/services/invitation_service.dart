import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/app_notification.dart';
import '../models/group.dart';
import '../models/group_activity.dart';
import '../models/group_invitation.dart';
import '../models/join_request.dart';
import 'activity_service.dart';
import 'firestore_service.dart';
import 'group_service.dart';
import 'notification_service.dart';

/// Exception thrown by [InvitationService] with a user-friendly message.
class InvitationServiceException implements Exception {
  const InvitationServiceException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Result returned when validating an invitation code before submitting a join
/// request.
class ValidatedInvitation {
  const ValidatedInvitation({
    required this.invitation,
    required this.group,
  });

  final GroupInvitation invitation;
  final Group group;
}

/// Service managing shareable group invitation codes and join requests.
///
/// Firestore structure:
/// - Invitations: `groupInvitations/{inviteCode}` (top-level so users entering
///   a code can validate it in O(1) without knowing `groupId`, and uniqueness
///   is enforced directly by document ID).
/// - Join requests: `groups/{groupId}/joinRequests/{requestId}` (preserves
///   full pending/approved/rejected request history per group).
/// - Pending lock: `groups/{groupId}/pendingJoinRequests/{uid}` (deterministic
///   document ID used inside Firestore transactions to guarantee at most one
///   pending request per user per group atomically).
///
/// NOTE: While Firestore security rules remain open (`allow read, write: if true;`)
/// for course requirements, database-level enforcement is unavailable. Every
/// sensitive method enforces authentication and authorization checks here.
class InvitationService {
  InvitationService({
    FirebaseFirestore? firestore,
    FirebaseAuth? firebaseAuth,
    FirestoreService? firestoreService,
    ActivityService? activityService,
    NotificationService? notificationService,
    this.defaultExpiry = const Duration(days: 7),
    DateTime Function()? now,
  })  : _firestore = firestore,
        _firebaseAuth = firebaseAuth,
        _firestoreService =
            firestoreService ?? FirestoreService(firestore: firestore),
        _activityService = activityService,
        _notificationService = notificationService,
        _now = now;

  /// Top-level collection mapping normalized invitation codes to group info.
  static const String invitationsCollection = 'groupInvitations';

  /// Subcollection under each group document storing join request history.
  static const String joinRequestsSubcollection = 'joinRequests';

  /// Subcollection holding one deterministic lock document per `(groupId, uid)`
  /// while a join request is `PENDING`, guaranteeing atomic uniqueness inside
  /// Firestore transactions without deleting request history.
  static const String pendingJoinRequestsSubcollection = 'pendingJoinRequests';

  /// Unambiguous alphabet excluding visually similar chars (0/O, 1/I/L).
  static const String _codeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _firebaseAuth;
  final FirestoreService _firestoreService;
  final ActivityService? _activityService;
  final NotificationService? _notificationService;
  final Duration defaultExpiry;
  final DateTime Function()? _now;

  static final Random _secureRandom = Random.secure();

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;
  DateTime _currentTime() => (_now ?? DateTime.now)();

  CollectionReference<Map<String, dynamic>> get _invitations =>
      _db.collection(invitationsCollection);

  DocumentReference<Map<String, dynamic>> _groupDoc(String groupId) {
    return _db.collection(GroupService.groupsCollection).doc(groupId.trim());
  }

  CollectionReference<Map<String, dynamic>> _joinRequestsCollection(
    String groupId,
  ) {
    return _groupDoc(groupId).collection(joinRequestsSubcollection);
  }

  DocumentReference<Map<String, dynamic>> _pendingJoinRequestDoc(
    String groupId,
    String uid,
  ) {
    return _groupDoc(groupId)
        .collection(pendingJoinRequestsSubcollection)
        .doc(uid.trim());
  }

  String _requireCurrentUid() {
    final user = _auth.currentUser;
    if (user == null || user.uid.trim().isEmpty) {
      throw const InvitationServiceException(
        'Please sign in to continue.',
        code: 'unauthenticated',
      );
    }
    return user.uid.trim();
  }

  /// Generates a cryptographically secure, easy-to-share 8-character code
  /// formatted as `XXXX-XXXX` using [Random.secure].
  static String generateSecureCode() {
    final buffer = StringBuffer();
    for (var i = 0; i < 8; i++) {
      if (i == 4) buffer.write('-');
      final index = _secureRandom.nextInt(_codeAlphabet.length);
      buffer.write(_codeAlphabet[index]);
    }
    return buffer.toString();
  }

  /// Normalizes user-entered invitation codes (uppercase, trims whitespace,
  /// strips dashes/spaces, and inserts the standard hyphen for 8-char codes).
  static String normalizeCode(String raw) {
    final cleaned = raw.trim().toUpperCase().replaceAll(RegExp(r'[\s\-]+'), '');
    if (cleaned.length == 8) {
      return '${cleaned.substring(0, 4)}-${cleaned.substring(4)}';
    }
    return cleaned;
  }

  Future<Group> _requireAdminGroup(String groupId, String uid) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const InvitationServiceException(
        'Invalid group ID.',
        code: 'invalid-argument',
      );
    }

    final snap = await _groupDoc(trimmedGroupId).get();
    if (!snap.exists) {
      throw const InvitationServiceException(
        'This group could not be found.',
        code: 'not-found',
      );
    }
    final group = Group.fromDocument(snap);
    if (group.createdBy.trim() != uid) {
      throw const InvitationServiceException(
        'Only the group admin can perform this action.',
        code: 'permission-denied',
      );
    }
    return group;
  }

  Future<String> _allocateUniqueCode() async {
    for (var attempt = 0; attempt < 6; attempt++) {
      final candidate = generateSecureCode();
      final existing = await _invitations.doc(candidate).get();
      if (!existing.exists) {
        return candidate;
      }
    }
    throw const InvitationServiceException(
      'Could not generate a unique invitation code. Please try again.',
      code: 'resource-exhausted',
    );
  }

  /// Generates an active invitation code for [groupId].
  ///
  /// If a valid active code already exists, returns it without replacing it.
  /// Use [regenerateInvitation] to revoke the old code and issue a new one.
  Future<GroupInvitation> generateInvitation({
    required String groupId,
    Duration? expiry,
  }) async {
    final uid = _requireCurrentUid();
    try {
      final group = await _requireAdminGroup(groupId, uid);
      final now = _currentTime();
      final existing = await _findLatestInvitationForGroup(group.id, now);
      if (existing != null && existing.isValidAt(now)) {
        return existing;
      }

      final code = await _allocateUniqueCode();
      final invitation = GroupInvitation(
        invitationId: code,
        groupId: group.id,
        groupName: group.name,
        inviteCode: code,
        createdBy: uid,
        createdAt: now,
        expiresAt: now.add(expiry ?? defaultExpiry),
        isActive: true,
      );
      await _invitations.doc(code).set(invitation.toCreateMap());
      return invitation;
    } on FirebaseException catch (e) {
      throw InvitationServiceException(mapInvitationError(e), code: e.code);
    } on InvitationServiceException {
      rethrow;
    } catch (_) {
      throw const InvitationServiceException(
        'Could not generate an invitation code. Please try again.',
      );
    }
  }

  /// Atomically revokes any active codes for [groupId] and creates a brand-new
  /// secure invitation code.
  Future<GroupInvitation> regenerateInvitation({
    required String groupId,
    Duration? expiry,
  }) async {
    final uid = _requireCurrentUid();
    try {
      final group = await _requireAdminGroup(groupId, uid);
      final now = _currentTime();
      final existingSnap =
          await _invitations.where('groupId', isEqualTo: group.id).get();
      final code = await _allocateUniqueCode();

      final invitation = GroupInvitation(
        invitationId: code,
        groupId: group.id,
        groupName: group.name,
        inviteCode: code,
        createdBy: uid,
        createdAt: now,
        expiresAt: now.add(expiry ?? defaultExpiry),
        isActive: true,
      );

      final batch = _db.batch();
      for (final doc in existingSnap.docs) {
        final data = doc.data();
        if (data['isActive'] == true) {
          batch.update(doc.reference, <String, dynamic>{'isActive': false});
        }
      }
      batch.set(_invitations.doc(code), invitation.toCreateMap());
      await batch.commit();
      return invitation;
    } on FirebaseException catch (e) {
      throw InvitationServiceException(mapInvitationError(e), code: e.code);
    } on InvitationServiceException {
      rethrow;
    } catch (_) {
      throw const InvitationServiceException(
        'Could not regenerate the invitation code. Please try again.',
      );
    }
  }

  /// Revokes all active invitation codes for [groupId].
  Future<void> revokeInvitation({required String groupId}) async {
    final uid = _requireCurrentUid();
    try {
      final group = await _requireAdminGroup(groupId, uid);
      final existingSnap =
          await _invitations.where('groupId', isEqualTo: group.id).get();

      final activeDocs =
          existingSnap.docs.where((d) => d.data()['isActive'] == true).toList();
      if (activeDocs.isEmpty) return;

      final batch = _db.batch();
      for (final doc in activeDocs) {
        batch.update(doc.reference, <String, dynamic>{'isActive': false});
      }
      await batch.commit();
    } on FirebaseException catch (e) {
      throw InvitationServiceException(mapInvitationError(e), code: e.code);
    } on InvitationServiceException {
      rethrow;
    } catch (_) {
      throw const InvitationServiceException(
        'Could not revoke the invitation code. Please try again.',
      );
    }
  }

  GroupInvitation? _pickLatestInvitation(
    List<GroupInvitation> list,
    DateTime now,
  ) {
    if (list.isEmpty) return null;
    final active = list.where((i) => i.isValidAt(now)).toList();
    final pool = active.isNotEmpty ? active : list;
    pool.sort((a, b) {
      final aDate = a.createdAt;
      final bDate = b.createdAt;
      if (aDate != null && bDate != null) {
        final cmp = bDate.compareTo(aDate);
        if (cmp != 0) return cmp;
      } else if (aDate != null) {
        return -1;
      } else if (bDate != null) {
        return 1;
      }
      return b.invitationId.compareTo(a.invitationId);
    });
    return pool.first;
  }

  Future<GroupInvitation?> _findLatestInvitationForGroup(
    String groupId,
    DateTime now,
  ) async {
    final snap = await _invitations.where('groupId', isEqualTo: groupId).get();
    final items = snap.docs
        .map((doc) => GroupInvitation.fromDocument(doc))
        .toList(growable: false);
    return _pickLatestInvitation(items, now);
  }

  /// Returns the latest invitation (preferring an active valid one) for
  /// [groupId]. Admin only.
  Future<GroupInvitation?> getLatestGroupInvitation(String groupId) async {
    final uid = _requireCurrentUid();
    try {
      final group = await _requireAdminGroup(groupId, uid);
      return await _findLatestInvitationForGroup(group.id, _currentTime());
    } on FirebaseException catch (e) {
      throw InvitationServiceException(mapInvitationError(e), code: e.code);
    } on InvitationServiceException {
      rethrow;
    } catch (_) {
      throw const InvitationServiceException(
        'Could not load the invitation code. Please try again.',
      );
    }
  }

  /// Streams the latest invitation for [groupId]. Admin only.
  Stream<GroupInvitation?> watchLatestGroupInvitation(String groupId) {
    final String uid;
    try {
      uid = _requireCurrentUid();
    } on InvitationServiceException catch (e) {
      return Stream.error(e);
    }

    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      return Stream.error(
        const InvitationServiceException(
          'Invalid group ID.',
          code: 'invalid-argument',
        ),
      );
    }

    return Stream.fromFuture(_requireAdminGroup(trimmedGroupId, uid))
        .asyncExpand((group) {
      return _invitations
          .where('groupId', isEqualTo: group.id)
          .snapshots()
          .map((snap) {
        final items = snap.docs
            .map((doc) => GroupInvitation.fromDocument(doc))
            .toList(growable: false);
        return _pickLatestInvitation(items, _currentTime());
      }).handleError((Object error) {
        if (error is FirebaseException) {
          throw InvitationServiceException(
            mapInvitationError(error),
            code: error.code,
          );
        }
        if (error is InvitationServiceException) {
          throw error;
        }
        throw const InvitationServiceException(
          'Could not listen for invitation updates.',
        );
      });
    });
  }

  /// Validates [rawCode] for the currently authenticated user without adding
  /// them to the group.
  Future<ValidatedInvitation> validateInvitationCode(String rawCode) async {
    final uid = _requireCurrentUid();
    final normalized = normalizeCode(rawCode);
    if (normalized.isEmpty) {
      throw const InvitationServiceException(
        'Please enter an invitation code.',
        code: 'invalid-argument',
      );
    }

    try {
      final inviteSnap = await _invitations.doc(normalized).get();
      if (!inviteSnap.exists) {
        throw const InvitationServiceException(
          'Invalid invitation code. Please double-check and try again.',
          code: 'not-found',
        );
      }

      final invitation = GroupInvitation.fromDocument(inviteSnap);
      final status = invitation.statusAt(_currentTime());
      if (status == InvitationStatus.revoked) {
        throw const InvitationServiceException(
          'This invitation code has been revoked by the group admin.',
          code: 'failed-precondition',
        );
      }
      if (status == InvitationStatus.expired) {
        throw const InvitationServiceException(
          'This invitation code has expired. Ask the group admin for a new code.',
          code: 'failed-precondition',
        );
      }

      final groupSnap = await _groupDoc(invitation.groupId).get();
      if (!groupSnap.exists) {
        throw const InvitationServiceException(
          'This group no longer exists.',
          code: 'not-found',
        );
      }
      final group = Group.fromDocument(groupSnap);

      if (group.memberIds.contains(uid) || group.createdBy.trim() == uid) {
        throw const InvitationServiceException(
          'You are already a member of this group.',
          code: 'already-exists',
        );
      }

      final pendingMarkerSnap =
          await _pendingJoinRequestDoc(group.id, uid).get();
      if (pendingMarkerSnap.exists) {
        throw const InvitationServiceException(
          'You already have a pending join request for this group.',
          code: 'already-exists',
        );
      }

      final pendingSnap = await _joinRequestsCollection(group.id)
          .where('requesterUid', isEqualTo: uid)
          .get();
      final hasPending = pendingSnap.docs.any((doc) {
        final req = JoinRequest.fromDocument(doc, groupId: group.id);
        return req.status == JoinRequestStatus.pending;
      });
      if (hasPending) {
        throw const InvitationServiceException(
          'You already have a pending join request for this group.',
          code: 'already-exists',
        );
      }

      return ValidatedInvitation(invitation: invitation, group: group);
    } on FirebaseException catch (e) {
      throw InvitationServiceException(mapInvitationError(e), code: e.code);
    } on InvitationServiceException {
      rethrow;
    } catch (_) {
      throw const InvitationServiceException(
        'Could not validate the invitation code. Please try again.',
      );
    }
  }

  Future<({String name, String email})> _resolveRequesterIdentity(
    String uid,
  ) async {
    String name = '';
    String email = '';
    try {
      final profile = await _firestoreService.getUserProfile(uid);
      name = profile?.displayName.trim() ?? '';
      email = profile?.email.trim().toLowerCase() ?? '';
    } catch (_) {
      // Fallback to Firebase Auth metadata below.
    }
    final user = _auth.currentUser;
    if (user != null && user.uid.trim() == uid) {
      if (name.isEmpty) name = user.displayName?.trim() ?? '';
      if (email.isEmpty) email = user.email?.trim().toLowerCase() ?? '';
    }
    if (name.isEmpty) name = email.isNotEmpty ? email : 'Member';
    return (name: name, email: email);
  }

  /// Submits a `PENDING` join request for the group associated with [rawCode].
  ///
  /// Atomically re-validates authentication, invitation existence/active/expiry,
  /// group existence, existing membership, and pending-request uniqueness inside
  /// a single Firestore transaction. Uses `groups/{groupId}/pendingJoinRequests/{uid}`
  /// so concurrent submissions by the same user cannot create duplicate pending
  /// requests, while keeping all historical `joinRequests` documents intact.
  ///
  /// Never adds the user directly to `group.memberIds`. Allows resubmission if
  /// a previous request was `REJECTED` and the code is still valid.
  Future<JoinRequest> submitJoinRequest(String rawCode) async {
    final uid = _requireCurrentUid();
    final normalized = normalizeCode(rawCode);
    if (normalized.isEmpty) {
      throw const InvitationServiceException(
        'Please enter an invitation code.',
        code: 'invalid-argument',
      );
    }

    try {
      final identity = await _resolveRequesterIdentity(uid);
      final inviteRef = _invitations.doc(normalized);
      final activityService = _activityService;
      final notificationService = _notificationService;

      return await _db.runTransaction<JoinRequest>((transaction) async {
        // Re-verify the authenticated user is still present and unchanged.
        final activeUid = _requireCurrentUid();
        if (activeUid != uid) {
          throw const InvitationServiceException(
            'Your session changed. Please try again.',
            code: 'unauthenticated',
          );
        }

        // 1. Verify invitation exists, is active, and has not expired.
        final inviteSnap = await transaction.get(inviteRef);
        if (!inviteSnap.exists) {
          throw const InvitationServiceException(
            'Invalid invitation code. Please double-check and try again.',
            code: 'not-found',
          );
        }

        final now = _currentTime();
        final invitation = GroupInvitation.fromDocument(inviteSnap);
        final status = invitation.statusAt(now);
        if (status == InvitationStatus.revoked) {
          throw const InvitationServiceException(
            'This invitation code has been revoked by the group admin.',
            code: 'failed-precondition',
          );
        }
        if (status == InvitationStatus.expired) {
          throw const InvitationServiceException(
            'This invitation code has expired. Ask the group admin for a new code.',
            code: 'failed-precondition',
          );
        }

        // 2. Verify group still exists and requester is not already a member.
        final groupRef = _groupDoc(invitation.groupId);
        final groupSnap = await transaction.get(groupRef);
        if (!groupSnap.exists) {
          throw const InvitationServiceException(
            'This group no longer exists.',
            code: 'not-found',
          );
        }
        final group = Group.fromDocument(groupSnap);
        if (group.memberIds.contains(uid) || group.createdBy.trim() == uid) {
          throw const InvitationServiceException(
            'You are already a member of this group.',
            code: 'already-exists',
          );
        }

        // 3. Verify no active pending request exists for (groupId, uid).
        final pendingRef = _pendingJoinRequestDoc(group.id, uid);
        final pendingSnap = await transaction.get(pendingRef);
        if (pendingSnap.exists) {
          throw const InvitationServiceException(
            'You already have a pending join request for this group.',
            code: 'already-exists',
          );
        }

        // 4. Atomically write request history doc, pending lock, activity, and
        //    admin notification.
        final reqRef = _joinRequestsCollection(group.id).doc();
        final request = JoinRequest(
          requestId: reqRef.id,
          groupId: group.id,
          groupName: group.name,
          requesterUid: uid,
          requesterName: identity.name,
          requesterEmail: identity.email,
          requestedAt: now,
          status: JoinRequestStatus.pending,
        );

        transaction.set(reqRef, request.toCreateMap());
        transaction.set(pendingRef, <String, dynamic>{
          'requestId': reqRef.id,
          'requesterUid': uid,
          'groupId': group.id,
          'createdAt': FieldValue.serverTimestamp(),
        });

        GroupActivity? activity;
        if (activityService != null) {
          final activityRef = activityService.newActivityDoc(group.id);
          activity = activityService.buildActivity(
            activityId: activityRef.id,
            groupId: group.id,
            actorUid: uid,
            actorDisplayName: identity.name,
            actionType: ActivityActionType.joinRequested,
            targetType: ActivityTargetType.member,
            targetId: uid,
            description: GroupActivity.buildDescription(
              actionType: ActivityActionType.joinRequested,
              actorDisplayName: identity.name,
              subjectName: group.name,
            ),
          );
          transaction.set(activityRef, activity.toCreateMap());
        }

        if (notificationService != null) {
          notificationService.stageNotificationsInTransaction(
            transaction: transaction,
            recipientUids: <String>[group.createdBy],
            actorUid: uid,
            actorDisplayName: identity.name,
            groupId: group.id,
            groupName: group.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.joinRequested,
            title: NotificationType.joinRequested.defaultTitle,
            message:
                '${identity.name} requested to join "${group.name}".',
            targetType: ActivityTargetType.member,
            targetId: request.requestId,
          );
        }

        return request;
      });
    } on FirebaseException catch (e) {
      throw InvitationServiceException(mapInvitationError(e), code: e.code);
    } on InvitationServiceException {
      rethrow;
    } catch (_) {
      throw const InvitationServiceException(
        'Could not submit your join request. Please try again.',
      );
    }
  }

  List<JoinRequest> _sortRequests(List<JoinRequest> items) {
    final sorted = List<JoinRequest>.from(items);
    sorted.sort((a, b) {
      final aDate = a.requestedAt;
      final bDate = b.requestedAt;
      if (aDate == null && bDate != null) return -1;
      if (aDate != null && bDate == null) return 1;
      if (aDate != null && bDate != null) {
        final cmp = bDate.compareTo(aDate);
        if (cmp != 0) return cmp;
      }
      return b.requestId.compareTo(a.requestId);
    });
    return sorted;
  }

  /// Fetches all join requests (pending and historical) for [groupId]. Admin only.
  Future<List<JoinRequest>> getGroupJoinRequests(String groupId) async {
    final uid = _requireCurrentUid();
    try {
      final group = await _requireAdminGroup(groupId, uid);
      final snap = await _joinRequestsCollection(group.id).get();
      return _sortRequests(
        snap.docs
            .map((doc) => JoinRequest.fromDocument(doc, groupId: group.id))
            .toList(growable: false),
      );
    } on FirebaseException catch (e) {
      throw InvitationServiceException(mapInvitationError(e), code: e.code);
    } on InvitationServiceException {
      rethrow;
    } catch (_) {
      throw const InvitationServiceException(
        'Could not load join requests. Please try again.',
      );
    }
  }

  /// Streams all join requests (pending and historical) for [groupId]. Admin only.
  Stream<List<JoinRequest>> watchGroupJoinRequests(String groupId) {
    final String uid;
    try {
      uid = _requireCurrentUid();
    } on InvitationServiceException catch (e) {
      return Stream.error(e);
    }

    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      return Stream.error(
        const InvitationServiceException(
          'Invalid group ID.',
          code: 'invalid-argument',
        ),
      );
    }

    return Stream.fromFuture(_requireAdminGroup(trimmedGroupId, uid))
        .asyncExpand((group) {
      return _joinRequestsCollection(group.id).snapshots().map((snap) {
        return _sortRequests(
          snap.docs
              .map((doc) => JoinRequest.fromDocument(doc, groupId: group.id))
              .toList(growable: false),
        );
      }).handleError((Object error) {
        if (error is FirebaseException) {
          throw InvitationServiceException(
            mapInvitationError(error),
            code: error.code,
          );
        }
        if (error is InvitationServiceException) {
          throw error;
        }
        throw const InvitationServiceException(
          'Could not listen for join request updates.',
        );
      });
    });
  }

  /// Atomically approves a `PENDING` join request: adds the requester to
  /// `groups/{groupId}.memberIds` (exactly once), updates the request to
  /// `APPROVED`, records activity, and notifies the requester.
  Future<void> approveJoinRequest({
    required String groupId,
    required String requestId,
  }) async {
    final uid = _requireCurrentUid();
    final trimmedGroupId = groupId.trim();
    final trimmedRequestId = requestId.trim();
    if (trimmedGroupId.isEmpty || trimmedRequestId.isEmpty) {
      throw const InvitationServiceException(
        'Invalid group or request ID.',
        code: 'invalid-argument',
      );
    }

    try {
      await _requireAdminGroup(trimmedGroupId, uid);
      final activityService = _activityService;
      final notificationService = _notificationService;

      String? adminName;
      if (activityService != null) {
        adminName =
            await activityService.resolveActorDisplayName(actorUid: uid);
      } else if (notificationService != null) {
        adminName =
            await notificationService.resolveActorDisplayName(actorUid: uid);
      }
      final resolvedAdmin = adminName ?? 'Admin';

      final groupRef = _groupDoc(trimmedGroupId);
      final requestRef =
          _joinRequestsCollection(trimmedGroupId).doc(trimmedRequestId);
      final activityRef = activityService?.newActivityDoc(trimmedGroupId);

      await _db.runTransaction<void>((transaction) async {
        final freshGroupSnap = await transaction.get(groupRef);
        if (!freshGroupSnap.exists) {
          throw const InvitationServiceException(
            'This group could not be found.',
            code: 'not-found',
          );
        }
        final freshGroup = Group.fromDocument(freshGroupSnap);
        if (freshGroup.createdBy.trim() != uid) {
          throw const InvitationServiceException(
            'Only the group admin can approve join requests.',
            code: 'permission-denied',
          );
        }

        final freshReqSnap = await transaction.get(requestRef);
        if (!freshReqSnap.exists) {
          throw const InvitationServiceException(
            'This join request could not be found.',
            code: 'not-found',
          );
        }
        final freshReq = JoinRequest.fromDocument(
          freshReqSnap,
          groupId: freshGroup.id,
        );
        if (freshReq.status != JoinRequestStatus.pending) {
          throw InvitationServiceException(
            'This join request has already been ${freshReq.status.label.toLowerCase()}.',
            code: 'failed-precondition',
          );
        }

        final pendingRef =
            _pendingJoinRequestDoc(freshGroup.id, freshReq.requesterUid);
        final pendingSnap = await transaction.get(pendingRef);

        if (!freshGroup.memberIds.contains(freshReq.requesterUid)) {
          transaction.update(groupRef, <String, dynamic>{
            'memberIds': FieldValue.arrayUnion(<String>[freshReq.requesterUid]),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }

        transaction.update(requestRef, <String, dynamic>{
          'status': JoinRequestStatus.approved.code,
          'reviewedBy': uid,
          'reviewedAt': FieldValue.serverTimestamp(),
        });

        if (pendingSnap.exists) {
          final lockRequestId = pendingSnap.data()?['requestId'] as String?;
          if (lockRequestId == null ||
              lockRequestId.isEmpty ||
              lockRequestId == trimmedRequestId) {
            transaction.delete(pendingRef);
          }
        }

        GroupActivity? activity;
        if (activityService != null && activityRef != null) {
          activity = activityService.buildActivity(
            activityId: activityRef.id,
            groupId: freshGroup.id,
            actorUid: uid,
            actorDisplayName: resolvedAdmin,
            actionType: ActivityActionType.joinRequestApproved,
            targetType: ActivityTargetType.member,
            targetId: freshReq.requesterUid,
            description: GroupActivity.buildDescription(
              actionType: ActivityActionType.joinRequestApproved,
              actorDisplayName: resolvedAdmin,
              subjectName: freshReq.requesterName,
            ),
          );
          transaction.set(activityRef, activity.toCreateMap());
        }

        if (notificationService != null) {
          notificationService.stageNotificationsInTransaction(
            transaction: transaction,
            recipientUids: <String>[freshReq.requesterUid],
            actorUid: uid,
            actorDisplayName: resolvedAdmin,
            groupId: freshGroup.id,
            groupName: freshGroup.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.joinRequestApproved,
            title: NotificationType.joinRequestApproved.defaultTitle,
            message:
                '$resolvedAdmin approved your request to join "${freshGroup.name}".',
            targetType: ActivityTargetType.group,
            targetId: freshGroup.id,
          );
        }
      });
    } on FirebaseException catch (e) {
      throw InvitationServiceException(mapInvitationError(e), code: e.code);
    } on InvitationServiceException {
      rethrow;
    } catch (_) {
      throw const InvitationServiceException(
        'Could not approve the join request. Please try again.',
      );
    }
  }

  /// Atomically rejects a `PENDING` join request without adding the requester
  /// to the group. Preserves the rejected record in request history.
  Future<void> rejectJoinRequest({
    required String groupId,
    required String requestId,
    String? reason,
  }) async {
    final uid = _requireCurrentUid();
    final trimmedGroupId = groupId.trim();
    final trimmedRequestId = requestId.trim();
    if (trimmedGroupId.isEmpty || trimmedRequestId.isEmpty) {
      throw const InvitationServiceException(
        'Invalid group or request ID.',
        code: 'invalid-argument',
      );
    }
    final trimmedReason = (reason ?? '').trim();

    try {
      await _requireAdminGroup(trimmedGroupId, uid);
      final activityService = _activityService;
      final notificationService = _notificationService;

      String? adminName;
      if (activityService != null) {
        adminName =
            await activityService.resolveActorDisplayName(actorUid: uid);
      } else if (notificationService != null) {
        adminName =
            await notificationService.resolveActorDisplayName(actorUid: uid);
      }
      final resolvedAdmin = adminName ?? 'Admin';

      final groupRef = _groupDoc(trimmedGroupId);
      final requestRef =
          _joinRequestsCollection(trimmedGroupId).doc(trimmedRequestId);
      final activityRef = activityService?.newActivityDoc(trimmedGroupId);

      await _db.runTransaction<void>((transaction) async {
        final freshGroupSnap = await transaction.get(groupRef);
        if (!freshGroupSnap.exists) {
          throw const InvitationServiceException(
            'This group could not be found.',
            code: 'not-found',
          );
        }
        final freshGroup = Group.fromDocument(freshGroupSnap);
        if (freshGroup.createdBy.trim() != uid) {
          throw const InvitationServiceException(
            'Only the group admin can reject join requests.',
            code: 'permission-denied',
          );
        }

        final freshReqSnap = await transaction.get(requestRef);
        if (!freshReqSnap.exists) {
          throw const InvitationServiceException(
            'This join request could not be found.',
            code: 'not-found',
          );
        }
        final freshReq = JoinRequest.fromDocument(
          freshReqSnap,
          groupId: freshGroup.id,
        );
        if (freshReq.status != JoinRequestStatus.pending) {
          throw InvitationServiceException(
            'This join request has already been ${freshReq.status.label.toLowerCase()}.',
            code: 'failed-precondition',
          );
        }

        final pendingRef =
            _pendingJoinRequestDoc(freshGroup.id, freshReq.requesterUid);
        final pendingSnap = await transaction.get(pendingRef);

        transaction.update(requestRef, <String, dynamic>{
          'status': JoinRequestStatus.rejected.code,
          'reviewedBy': uid,
          'reviewedAt': FieldValue.serverTimestamp(),
          'rejectionReason': trimmedReason.isEmpty ? null : trimmedReason,
        });

        if (pendingSnap.exists) {
          final lockRequestId = pendingSnap.data()?['requestId'] as String?;
          if (lockRequestId == null ||
              lockRequestId.isEmpty ||
              lockRequestId == trimmedRequestId) {
            transaction.delete(pendingRef);
          }
        }

        GroupActivity? activity;
        if (activityService != null && activityRef != null) {
          activity = activityService.buildActivity(
            activityId: activityRef.id,
            groupId: freshGroup.id,
            actorUid: uid,
            actorDisplayName: resolvedAdmin,
            actionType: ActivityActionType.joinRequestRejected,
            targetType: ActivityTargetType.member,
            targetId: freshReq.requesterUid,
            description: GroupActivity.buildDescription(
              actionType: ActivityActionType.joinRequestRejected,
              actorDisplayName: resolvedAdmin,
              subjectName: freshReq.requesterName,
            ),
          );
          transaction.set(activityRef, activity.toCreateMap());
        }

        if (notificationService != null) {
          notificationService.stageNotificationsInTransaction(
            transaction: transaction,
            recipientUids: <String>[freshReq.requesterUid],
            actorUid: uid,
            actorDisplayName: resolvedAdmin,
            groupId: freshGroup.id,
            groupName: freshGroup.name,
            activityId: activity?.activityId,
            notificationType: NotificationType.joinRequestRejected,
            title: NotificationType.joinRequestRejected.defaultTitle,
            message: trimmedReason.isNotEmpty
                ? '$resolvedAdmin declined your request to join "${freshGroup.name}": $trimmedReason'
                : '$resolvedAdmin declined your request to join "${freshGroup.name}".',
            targetType: ActivityTargetType.group,
            targetId: freshGroup.id,
          );
        }
      });
    } on FirebaseException catch (e) {
      throw InvitationServiceException(mapInvitationError(e), code: e.code);
    } on InvitationServiceException {
      rethrow;
    } catch (_) {
      throw const InvitationServiceException(
        'Could not reject the join request. Please try again.',
      );
    }
  }

  /// Maps a [FirebaseException] into a clear user-facing error message.
  static String mapInvitationError(FirebaseException e) {
    return switch (e.code) {
      'permission-denied' =>
        'You do not have permission to manage invitations for this group.',
      'not-found' => 'This invitation or join request could not be found.',
      'unavailable' =>
        'Service temporarily unavailable. Please check your connection.',
      'unauthenticated' => 'Please sign in to continue.',
      _ => e.message?.trim().isNotEmpty == true
          ? e.message!.trim()
          : 'Could not complete the request. Please try again.',
    };
  }
}
