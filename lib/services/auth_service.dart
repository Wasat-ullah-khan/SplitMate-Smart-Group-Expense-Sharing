import 'package:firebase_auth/firebase_auth.dart';

import '../utils/validators.dart';

/// Exception thrown by [AuthService] containing a user-friendly error message.
class AuthException implements Exception {
  const AuthException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Service wrapping Firebase Authentication operations for SplitMate.
class AuthService {
  AuthService({FirebaseAuth? firebaseAuth}) : _firebaseAuth = firebaseAuth;

  final FirebaseAuth? _firebaseAuth;

  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;

  /// Stream emitting authentication state changes (logged-in [User] or `null`).
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// Currently signed-in Firebase [User], or `null` when logged out.
  User? get currentUser => _auth.currentUser;

  /// Creates a new user account and stores [fullName] in `displayName`.
  Future<User?> registerWithEmailAndPassword({
    required String fullName,
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: Validators.normalizeEmail(email),
        password: password,
      );

      final user = credential.user;
      final trimmedName = fullName.trim();
      if (user != null && trimmedName.isNotEmpty) {
        await user.updateDisplayName(trimmedName);
        await user.reload();
      }

      return _auth.currentUser ?? user;
    } on FirebaseAuthException catch (e) {
      throw AuthException(mapFirebaseAuthError(e), code: e.code);
    } catch (_) {
      throw const AuthException(
        'Could not create your account. Please try again.',
      );
    }
  }

  /// Signs in an existing user with [email] and [password].
  Future<User?> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: Validators.normalizeEmail(email),
        password: password,
      );
      return credential.user;
    } on FirebaseAuthException catch (e) {
      throw AuthException(mapFirebaseAuthError(e), code: e.code);
    } catch (_) {
      throw const AuthException(
        'Could not sign in right now. Please try again.',
      );
    }
  }

  /// Signs out the current user from Firebase Authentication.
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } on FirebaseAuthException catch (e) {
      throw AuthException(mapFirebaseAuthError(e), code: e.code);
    } catch (_) {
      throw const AuthException(
        'Could not sign out right now. Please try again.',
      );
    }
  }

  /// Sends a password reset link to [email].
  Future<void> sendPasswordResetEmail({required String email}) async {
    try {
      await _auth.sendPasswordResetEmail(
        email: Validators.normalizeEmail(email),
      );
    } on FirebaseAuthException catch (e) {
      throw AuthException(mapFirebaseAuthError(e), code: e.code);
    } catch (_) {
      throw const AuthException(
        'Could not send password reset email. Please try again.',
      );
    }
  }

  /// Updates the currently signed-in user's Firebase Auth `displayName`.
  Future<User> updateDisplayName(String displayName) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthException(
        'Please sign in to update your profile.',
        code: 'unauthenticated',
      );
    }

    final trimmed = displayName.trim();
    final error = Validators.fullName(trimmed);
    if (error != null) {
      throw AuthException(error, code: 'invalid-argument');
    }

    try {
      await user.updateDisplayName(trimmed);
      await user.reload();
      return _auth.currentUser ?? user;
    } on FirebaseAuthException catch (e) {
      throw AuthException(mapFirebaseAuthError(e), code: e.code);
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Could not update your display name. Please try again.',
      );
    }
  }

  /// Reauthenticates the signed-in user with [currentPassword] and updates
  /// their Firebase Auth password to [newPassword]. Never stores passwords.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthException(
        'Please sign in to change your password.',
        code: 'unauthenticated',
      );
    }

    final email = (user.email ?? '').trim();
    if (email.isEmpty) {
      throw const AuthException(
        'No email address is associated with this account.',
        code: 'invalid-argument',
      );
    }
    if (currentPassword.isEmpty) {
      throw const AuthException(
        'Please enter your current password.',
        code: 'invalid-argument',
      );
    }
    if (newPassword.isEmpty) {
      throw const AuthException(
        'Please enter a new password.',
        code: 'invalid-argument',
      );
    }
    if (currentPassword == newPassword) {
      throw const AuthException(
        'New password must be different from your current password.',
        code: 'same-password',
      );
    }

    try {
      final credential = EmailAuthProvider.credential(
        email: email,
        password: currentPassword,
      );
      await user.reauthenticateWithCredential(credential);
      await user.updatePassword(newPassword);
    } on FirebaseAuthException catch (e) {
      throw AuthException(mapFirebaseAuthError(e), code: e.code);
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Could not change your password. Please try again.',
      );
    }
  }

  /// Reauthenticates the signed-in user and sends a verification email before
  /// updating Firebase Auth email to [newEmail]. Does not update Firestore
  /// until the change is verified and confirmed via [reloadCurrentUser].
  Future<void> requestEmailChange({
    required String currentPassword,
    required String newEmail,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthException(
        'Please sign in to change your email address.',
        code: 'unauthenticated',
      );
    }

    final currentEmail = Validators.normalizeEmail(user.email ?? '');
    if (currentEmail.isEmpty) {
      throw const AuthException(
        'No current email address is associated with this account.',
        code: 'invalid-argument',
      );
    }

    final normalizedNew = Validators.normalizeEmail(newEmail);
    final emailError = Validators.email(normalizedNew);
    if (emailError != null) {
      throw AuthException(emailError, code: 'invalid-email');
    }
    if (normalizedNew == currentEmail) {
      throw const AuthException(
        'New email must be different from your current email.',
        code: 'same-email',
      );
    }
    if (currentPassword.isEmpty) {
      throw const AuthException(
        'Please enter your current password to verify your identity.',
        code: 'invalid-argument',
      );
    }

    try {
      final credential = EmailAuthProvider.credential(
        email: currentEmail,
        password: currentPassword,
      );
      await user.reauthenticateWithCredential(credential);
      await user.verifyBeforeUpdateEmail(normalizedNew);
    } on FirebaseAuthException catch (e) {
      throw AuthException(mapFirebaseAuthError(e), code: e.code);
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Could not send email change verification. Please try again.',
      );
    }
  }

  /// Reloads the currently signed-in Firebase [User] to refresh verified email
  /// and profile fields from Firebase Authentication.
  Future<User?> reloadCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    try {
      await user.reload();
      return _auth.currentUser ?? user;
    } on FirebaseAuthException catch (e) {
      throw AuthException(mapFirebaseAuthError(e), code: e.code);
    } catch (_) {
      throw const AuthException(
        'Could not refresh your account information. Please try again.',
      );
    }
  }

  /// Converts a [FirebaseAuthException] code into a clear, readable message.
  static String mapFirebaseAuthError(FirebaseAuthException exception) {
    switch (exception.code) {
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'user-disabled':
        return 'This account has been disabled. Please contact support.';
      case 'user-not-found':
        return 'No account was found for that email address.';
      case 'wrong-password':
        return 'Incorrect password. Please try again.';
      case 'invalid-credential':
        return 'Invalid email or password. Please check your credentials and try again.';
      case 'email-already-in-use':
        return 'An account already exists with this email address.';
      case 'weak-password':
        return 'Please choose a stronger password (at least 8 characters with uppercase, lowercase, number, and special character).';
      case 'operation-not-allowed':
        return 'Email/password sign-in is currently disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'network-request-failed':
        return 'Network error. Please check your internet connection and try again.';
      case 'requires-recent-login':
        return 'Please sign in again to complete this action.';
      case 'email-change-needs-verification':
        return 'Please verify your new email address using the link sent to your inbox.';
      case 'invalid-new-email':
        return 'Please enter a valid new email address.';
      default:
        return exception.message ??
            'Authentication failed. Please try again.';
    }
  }
}
