import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/utils/password_strength.dart';
import 'package:splitmate/utils/validators.dart';

void main() {
  group('Validators.fullName', () {
    test('rejects empty and single-character values', () {
      expect(Validators.fullName(''), isNotNull);
      expect(Validators.fullName('   '), isNotNull);
      expect(Validators.fullName('A'), isNotNull);
      expect(Validators.fullName('Ali Khan'), isNull);
    });
  });

  group('Validators.email', () {
    test('rejects empty email', () {
      expect(Validators.email(''), isNotNull);
      expect(Validators.email('   '), isNotNull);
    });

    test('rejects invalid formats and internal spaces', () {
      expect(Validators.email('not-an-email'), isNotNull);
      expect(Validators.email('user@@example.com'), isNotNull);
      expect(Validators.email('user name@example.com'), isNotNull);
      expect(Validators.email('user@ex ample.com'), isNotNull);
      expect(Validators.email('@example.com'), isNotNull);
      expect(Validators.email('user@'), isNotNull);
    });

    test('rejects consecutive dots and invalid domains', () {
      expect(Validators.email('user..name@example.com'), isNotNull);
      expect(Validators.email('user@example..com'), isNotNull);
      expect(Validators.email('.user@example.com'), isNotNull);
      expect(Validators.email('user.@example.com'), isNotNull);
      expect(Validators.email('user@domain'), isNotNull);
      expect(Validators.email('user@-example.com'), isNotNull);
      expect(Validators.email('user@example-.com'), isNotNull);
      expect(Validators.email('user@example.c'), isNotNull);
      expect(Validators.email('user@example.123'), isNotNull);
    });

    test('accepts valid email including leading/trailing spaces', () {
      expect(Validators.email('user@example.com'), isNull);
      expect(Validators.email('  User.Name+tag@sub.example.co.uk  '), isNull);
      expect(
        Validators.normalizeEmail('  User.Name@Example.COM  '),
        'user.name@example.com',
      );
    });
  });

  group('Validators.password & PasswordStrength', () {
    test('rejects empty and short passwords', () {
      expect(Validators.password(''), isNotNull);
      expect(Validators.password('Ab1!xyz'), isNotNull);
      expect(
        PasswordStrength.evaluate('Ab1!xyz').level,
        PasswordStrengthLevel.veryWeak,
      );
    });

    test('login mode only requires non-empty password', () {
      expect(Validators.password('', requireMinLength: false), isNotNull);
      expect(Validators.password('any', requireMinLength: false), isNull);
    });

    test('enforces uppercase, lowercase, number, special char, and no spaces',
        () {
      expect(Validators.password('lowercase1!'), isNotNull);
      expect(Validators.password('UPPERCASE1!'), isNotNull);
      expect(Validators.password('NoNumbers!'), isNotNull);
      expect(Validators.password('NoSpecial123'), isNotNull);
      expect(Validators.password('Has Space1!'), isNotNull);
    });

    test('rejects common passwords and simple variations', () {
      for (final pwd in [
        'password',
        'admin',
        'qwerty',
        'welcome',
        'Password123!',
        'Welcome@123',
        'P@ssw0rd!2027',
      ]) {
        final result = PasswordStrength.evaluate(pwd);
        expect(
          result.level.index <= PasswordStrengthLevel.weak.index,
          isTrue,
          reason: '$pwd should be Very Weak or Weak, got ${result.level}',
        );
        expect(result.isAcceptableForRegistration, isFalse);
      }
    });

    test('rates long predictable passwords as Weak or Very Weak', () {
      for (final pwd in [
        'Password123456789!',
        'Qwerty123456789!',
        'Aaaaaaaaaaaa1!',
        'Welcome@2027',
      ]) {
        final result = PasswordStrength.evaluate(pwd);
        expect(
          result.level.index <= PasswordStrengthLevel.weak.index,
          isTrue,
          reason: '$pwd should not be Strong, got ${result.level}',
        );
        expect(result.isPredictable, isTrue);
        expect(result.isAcceptableForRegistration, isFalse);
        expect(Validators.password(pwd), isNotNull);
      }
    });

    test('detects numeric sequences, alpha sequences, repeats, and keyboard patterns',
        () {
      expect(PasswordStrength.evaluate('Zx!9k123456').isPredictable, isTrue);
      expect(PasswordStrength.evaluate('M9!abcdefQ').isPredictable, isTrue);
      expect(PasswordStrength.evaluate('aaaaaaaa').isPredictable, isTrue);
      expect(PasswordStrength.evaluate('abababab').isPredictable, isTrue);
      expect(PasswordStrength.evaluate('M9!asdfghQ').isPredictable, isTrue);
    });

    test('rejects passwords containing full name or email username', () {
      final byName = PasswordStrength.evaluate(
        'V9#SaraK2!mQ',
        fullName: 'Sara Khan',
        email: 'member@example.com',
      );
      expect(byName.containsPersonalInfo, isTrue);
      expect(byName.isAcceptableForRegistration, isFalse);

      final byEmail = PasswordStrength.evaluate(
        'V9#Finance2!mQ',
        fullName: 'Sara Khan',
        email: 'finance.lead@example.com',
      );
      expect(byEmail.containsPersonalInfo, isTrue);
      expect(byEmail.isAcceptableForRegistration, isFalse);
    });

    test('accepts strong unique unpredictable passwords', () {
      const strongPwd = r'M9#kP2!vQ7$xL4@n';
      final result = PasswordStrength.evaluate(
        strongPwd,
        fullName: 'Sara Khan',
        email: 'sara@example.com',
      );
      expect(result.meetsAllRequirements, isTrue);
      expect(result.isPredictable, isFalse);
      expect(result.containsPersonalInfo, isFalse);
      expect(
        result.level.index >= PasswordStrengthLevel.strong.index,
        isTrue,
      );
      expect(result.isAcceptableForRegistration, isTrue);
      expect(
        Validators.password(
          strongPwd,
          fullName: 'Sara Khan',
          email: 'sara@example.com',
        ),
        isNull,
      );
    });

    test('confirmPassword checks exact match without trimming', () {
      expect(Validators.confirmPassword('', 'M9#kP2!v'), isNotNull);
      expect(Validators.confirmPassword('M9#kP2!v ', 'M9#kP2!v'), isNotNull);
      expect(Validators.confirmPassword('M9#kP2!v', 'M9#kP2!v'), isNull);
    });
  });

  group('AuthService.mapFirebaseAuthError', () {
    test('maps common FirebaseAuthException codes to readable messages', () {
      expect(
        AuthService.mapFirebaseAuthError(
          FirebaseAuthException(code: 'invalid-email'),
        ),
        'Please enter a valid email address.',
      );
      expect(
        AuthService.mapFirebaseAuthError(
          FirebaseAuthException(code: 'email-already-in-use'),
        ),
        'An account already exists with this email address.',
      );
      expect(
        AuthService.mapFirebaseAuthError(
          FirebaseAuthException(code: 'weak-password'),
        ),
        'Please choose a stronger password (at least 8 characters with uppercase, lowercase, number, and special character).',
      );
      expect(
        AuthService.mapFirebaseAuthError(
          FirebaseAuthException(code: 'invalid-credential'),
        ),
        'Invalid email or password. Please check your credentials and try again.',
      );
      expect(
        AuthService.mapFirebaseAuthError(
          FirebaseAuthException(code: 'network-request-failed'),
        ),
        'Network error. Please check your internet connection and try again.',
      );
    });

    test('falls back gracefully for unknown codes', () {
      expect(
        AuthService.mapFirebaseAuthError(
          FirebaseAuthException(code: 'unknown-code'),
        ),
        'Authentication failed. Please try again.',
      );
    });
  });
}
