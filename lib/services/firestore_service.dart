import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/user_profile.dart';
import '../utils/validators.dart';

/// Exception thrown by [FirestoreService] containing a user-friendly message.
class FirestoreServiceException implements Exception {
  const FirestoreServiceException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Service wrapping Cloud Firestore operations for SplitMate user profiles.
class FirestoreService {
  FirestoreService({FirebaseFirestore? firestore}) : _firestore = firestore;

  /// Top-level Firestore collection storing user profile documents.
  static const String usersCollection = 'users';

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) {
    return _db.collection(usersCollection).doc(uid.trim());
  }

  /// Creates a user profile document at `users/{uid}` if it does not exist.
  ///
  /// Uses Firestore server timestamps for `createdAt` and `updatedAt` and
  /// never stores sensitive fields such as passwords.
  Future<void> createUserProfile({
    required String uid,
    required String displayName,
    required String email,
  }) async {
    final trimmedUid = uid.trim();
    if (trimmedUid.isEmpty) {
      throw const FirestoreServiceException(
        'Cannot create a profile without a valid user ID.',
        code: 'invalid-argument',
      );
    }

    try {
      final docRef = _userDoc(trimmedUid);
      final existing = await docRef.get();
      if (existing.exists) {
        return;
      }

      final profile = UserProfile(
        uid: trimmedUid,
        displayName: displayName.trim(),
        email: Validators.normalizeEmail(email),
      );
      await docRef.set(profile.toCreateMap());
    } on FirebaseException catch (e) {
      throw FirestoreServiceException(mapFirestoreError(e), code: e.code);
    } catch (e) {
      if (e is FirestoreServiceException) rethrow;
      throw const FirestoreServiceException(
        'Could not create your user profile. Please try again.',
      );
    }
  }

  /// Ensures a Firestore user profile exists at `users/{uid}` for the given
  /// authenticated Firebase [user].
  ///
  /// - If `users/{uid}` already exists, returns it without overwriting any field.
  /// - If it does not exist, creates it using available Firebase Auth fields
  ///   with server timestamps (never storing passwords).
  /// - Missing display names are stored safely as an empty string instead of
  ///   inventing a fake name.
  Future<UserProfile> ensureUserProfileExists({
    required dynamic user,
    String? fallbackDisplayName,
    String? fallbackEmail,
  }) async {
    final trimmedUid = (user.uid as String).trim();
    if (trimmedUid.isEmpty) {
      throw const FirestoreServiceException(
        'Cannot synchronize a profile without a valid user ID.',
        code: 'invalid-argument',
      );
    }

    final existing = await getUserProfile(trimmedUid);
    if (existing != null) {
      return existing;
    }

    final authDisplayName = ((user.displayName as String?) ?? '').trim();
    final resolvedDisplayName = authDisplayName.isNotEmpty
        ? authDisplayName
        : (fallbackDisplayName ?? '').trim();

    final authEmail = ((user.email as String?) ?? '').trim();
    final rawEmail = authEmail.isNotEmpty
        ? authEmail
        : (fallbackEmail ?? '').trim();
    final normalizedEmail = Validators.normalizeEmail(rawEmail);

    await createUserProfile(
      uid: trimmedUid,
      displayName: resolvedDisplayName,
      email: normalizedEmail,
    );

    final created = await getUserProfile(trimmedUid);
    return created ??
        UserProfile(
          uid: trimmedUid,
          displayName: resolvedDisplayName,
          email: normalizedEmail,
        );
  }

  /// Fetches a user profile from `users/{uid}`, returning `null` if not found.
  Future<UserProfile?> getUserProfile(String uid) async {
    final trimmedUid = uid.trim();
    if (trimmedUid.isEmpty) {
      throw const FirestoreServiceException(
        'Cannot load a profile without a valid user ID.',
        code: 'invalid-argument',
      );
    }

    try {
      final snapshot = await _userDoc(trimmedUid).get();
      if (!snapshot.exists) {
        return null;
      }
      return UserProfile.fromDocument(snapshot);
    } on FirebaseException catch (e) {
      throw FirestoreServiceException(mapFirestoreError(e), code: e.code);
    } catch (e) {
      if (e is FirestoreServiceException) rethrow;
      throw const FirestoreServiceException(
        'Could not load your user profile. Please try again.',
      );
    }
  }

  /// Searches the `users` collection for an exact normalized [email] match.
  ///
  /// Returns the matching [UserProfile], or `null` if no account is found.
  Future<UserProfile?> findUserByEmail(String email) async {
    final normalizedEmail = Validators.normalizeEmail(email);
    if (normalizedEmail.isEmpty) {
      throw const FirestoreServiceException(
        'Please enter a valid email address.',
        code: 'invalid-argument',
      );
    }

    try {
      final querySnapshot = await _db
          .collection(usersCollection)
          .where('email', isEqualTo: normalizedEmail)
          .limit(1)
          .get();
      if (querySnapshot.docs.isEmpty) {
        return null;
      }
      return UserProfile.fromDocument(querySnapshot.docs.first);
    } on FirebaseException catch (e) {
      throw FirestoreServiceException(mapFirestoreError(e), code: e.code);
    } catch (e) {
      if (e is FirestoreServiceException) rethrow;
      throw const FirestoreServiceException(
        'Could not search for user account. Please try again.',
      );
    }
  }

  /// Updates editable profile fields for `users/{uid}` and refreshes `updatedAt`.
  Future<void> updateUserProfile({
    required String uid,
    String? displayName,
    String? email,
  }) async {
    final trimmedUid = uid.trim();
    if (trimmedUid.isEmpty) {
      throw const FirestoreServiceException(
        'Cannot update a profile without a valid user ID.',
        code: 'invalid-argument',
      );
    }

    final updates = <String, dynamic>{};
    if (displayName != null) {
      updates['displayName'] = displayName.trim();
    }
    if (email != null) {
      updates['email'] = Validators.normalizeEmail(email);
    }

    if (updates.isEmpty) {
      return;
    }

    updates['updatedAt'] = FieldValue.serverTimestamp();

    try {
      await _userDoc(trimmedUid).update(updates);
    } on FirebaseException catch (e) {
      throw FirestoreServiceException(mapFirestoreError(e), code: e.code);
    } catch (e) {
      if (e is FirestoreServiceException) rethrow;
      throw const FirestoreServiceException(
        'Could not update your user profile. Please try again.',
      );
    }
  }

  /// Streams real-time updates for `users/{uid}`, emitting `null` if missing.
  Stream<UserProfile?> watchUserProfile(String uid) {
    final trimmedUid = uid.trim();
    if (trimmedUid.isEmpty) {
      return Stream.error(
        const FirestoreServiceException(
          'Cannot listen to a profile without a valid user ID.',
          code: 'invalid-argument',
        ),
      );
    }

    return _userDoc(trimmedUid).snapshots().map((snapshot) {
      if (!snapshot.exists) {
        return null;
      }
      return UserProfile.fromDocument(snapshot);
    }).handleError((Object error) {
      if (error is FirebaseException) {
        throw FirestoreServiceException(
          mapFirestoreError(error),
          code: error.code,
        );
      }
      if (error is FirestoreServiceException) {
        throw error;
      }
      throw const FirestoreServiceException(
        'Could not listen for profile updates. Please try again.',
      );
    });
  }

  /// Converts a [FirebaseException] from Firestore into a readable message.
  static String mapFirestoreError(FirebaseException exception) {
    switch (exception.code) {
      case 'permission-denied':
        return 'You do not have permission to access this profile.';
      case 'not-found':
        return 'User profile could not be found.';
      case 'unavailable':
        return 'The database service is temporarily unavailable. Please try again.';
      case 'deadline-exceeded':
        return 'The request timed out. Please check your connection and try again.';
      case 'unauthenticated':
        return 'Please sign in again to access your profile.';
      case 'already-exists':
        return 'A user profile already exists for this account.';
      case 'invalid-argument':
        return 'Invalid profile information provided.';
      default:
        return exception.message ??
            'A database error occurred. Please try again.';
    }
  }
}
