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
      default:
        return exception.message ??
            'Authentication failed. Please try again.';
    }
  }
}
