import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/group.dart';
import '../utils/validators.dart';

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
  })  : _firestore = firestore,
        _firebaseAuth = firebaseAuth;

  /// Top-level Firestore collection storing group documents.
  static const String groupsCollection = 'groups';

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _firebaseAuth;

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
      await docRef.set(group.toCreateMap());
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
