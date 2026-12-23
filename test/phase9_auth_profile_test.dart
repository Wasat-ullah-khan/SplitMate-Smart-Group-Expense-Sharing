import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/utils/validators.dart';

class _MockUser implements User {
  _MockUser({
    required this.uid,
    this.email,
    this.displayName,
  });

  @override
  final String uid;

  @override
  String? email;

  @override
  String? displayName;

  String? lastUpdatedPassword;
  String? lastVerifyEmail;
  FirebaseAuthException? errorOnReauth;
  FirebaseAuthException? errorOnUpdatePassword;
  FirebaseAuthException? errorOnVerifyEmail;
  int reloadCount = 0;

  @override
  Future<void> updateDisplayName(String? name) async {
    displayName = name;
  }

  @override
  Future<void> reload() async {
    reloadCount++;
  }

  @override
  Future<UserCredential> reauthenticateWithCredential(
    AuthCredential credential,
  ) async {
    if (errorOnReauth != null) throw errorOnReauth!;
    return _MockUserCredential(this);
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    if (errorOnUpdatePassword != null) throw errorOnUpdatePassword!;
    lastUpdatedPassword = newPassword;
  }

  @override
  Future<void> verifyBeforeUpdateEmail(
    String newEmail, [
    ActionCodeSettings? actionCodeSettings,
  ]) async {
    if (errorOnVerifyEmail != null) throw errorOnVerifyEmail!;
    lastVerifyEmail = newEmail;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockUserCredential implements UserCredential {
  _MockUserCredential(this.user);

  @override
  final User? user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockFirebaseAuth implements FirebaseAuth {
  _MockFirebaseAuth({this.user});

  _MockUser? user;

  @override
  User? get currentUser => user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Display name validation', () {
    test('rejects empty, whitespace, single-char, and overly long names', () {
      expect(Validators.fullName(''), isNotNull);
      expect(Validators.fullName('   '), isNotNull);
      expect(Validators.fullName('A'), isNotNull);
      expect(Validators.fullName('A' * 61), isNotNull);
      expect(Validators.fullName('Ali Khan'), isNull);
    });
  });

  group('AuthService Phase 9 methods', () {
    late _MockUser user;
    late _MockFirebaseAuth firebaseAuth;
    late AuthService authService;

    setUp(() {
      user = _MockUser(
        uid: 'u1',
        email: 'ali@example.com',
        displayName: 'Ali Khan',
      );
      firebaseAuth = _MockFirebaseAuth(user: user);
      authService = AuthService(firebaseAuth: firebaseAuth);
    });

    test('updateDisplayName trims, updates, and reloads user', () async {
      final updated = await authService.updateDisplayName('  Ali Raza  ');
      expect(updated.displayName, 'Ali Raza');
      expect(user.reloadCount, 1);
    });

    test('updateDisplayName rejects empty name', () async {
      await expectLater(
        () => authService.updateDisplayName('   '),
        throwsA(isA<AuthException>()),
      );
    });

    test('changePassword rejects empty fields and same password', () async {
      await expectLater(
        () => authService.changePassword(
          currentPassword: '',
          newPassword: 'NewStrong!1Password',
        ),
        throwsA(isA<AuthException>()),
      );
      await expectLater(
        () => authService.changePassword(
          currentPassword: 'Same!1Password',
          newPassword: 'Same!1Password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('different'),
          ),
        ),
      );
    });

    test('changePassword handles wrong password, weak password, recent-login, network error, and success', () async {
      user.errorOnReauth = FirebaseAuthException(code: 'wrong-password');
      await expectLater(
        () => authService.changePassword(
          currentPassword: 'Wrong',
          newPassword: r'M9#kP2!vQ7$xL4@n',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Incorrect password'),
          ),
        ),
      );

      user.errorOnReauth = FirebaseAuthException(code: 'requires-recent-login');
      await expectLater(
        () => authService.changePassword(
          currentPassword: 'Old',
          newPassword: r'M9#kP2!vQ7$xL4@n',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('sign in again'),
          ),
        ),
      );

      user.errorOnReauth = FirebaseAuthException(code: 'network-request-failed');
      await expectLater(
        () => authService.changePassword(
          currentPassword: 'Old',
          newPassword: r'M9#kP2!vQ7$xL4@n',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Network error'),
          ),
        ),
      );

      user.errorOnReauth = null;
      user.errorOnUpdatePassword = FirebaseAuthException(code: 'weak-password');
      await expectLater(
        () => authService.changePassword(
          currentPassword: 'Old',
          newPassword: 'weak',
        ),
        throwsA(isA<AuthException>()),
      );

      user.errorOnUpdatePassword = null;
      await authService.changePassword(
        currentPassword: 'OldPassword!1',
        newPassword: r'M9#kP2!vQ7$xL4@n',
      );
      expect(user.lastUpdatedPassword, r'M9#kP2!vQ7$xL4@n');
    });

    test('requestEmailChange validates, maps errors, and calls verifyBeforeUpdateEmail', () async {
      await expectLater(
        () => authService.requestEmailChange(
          currentPassword: 'pw',
          newEmail: 'not-an-email',
        ),
        throwsA(isA<AuthException>()),
      );

      await expectLater(
        () => authService.requestEmailChange(
          currentPassword: 'pw',
          newEmail: 'ALI@EXAMPLE.COM',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('different'),
          ),
        ),
      );

      user.errorOnVerifyEmail = FirebaseAuthException(code: 'email-already-in-use');
      await expectLater(
        () => authService.requestEmailChange(
          currentPassword: 'pw',
          newEmail: 'taken@example.com',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('already exists'),
          ),
        ),
      );

      user.errorOnVerifyEmail = null;
      await authService.requestEmailChange(
        currentPassword: 'pw',
        newEmail: '  NewMail@Example.COM  ',
      );
      expect(user.lastVerifyEmail, 'newmail@example.com');
    });
  });
}
