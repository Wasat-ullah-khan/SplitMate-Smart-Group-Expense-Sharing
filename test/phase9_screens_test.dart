import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/settings_service.dart';
import 'package:splitmate/theme/theme_controller.dart';

class _TestMetadata implements UserMetadata {
  @override
  DateTime? get creationTime => DateTime(2026, 1, 15);

  @override
  DateTime? get lastSignInTime => DateTime(2026, 12, 23);
}

class _TestUser implements User {
  _TestUser({
    required this.uid,
    required this.email,
    required this.displayName,
  });

  @override
  final String uid;

  @override
  String? email;

  @override
  String? displayName;

  @override
  UserMetadata get metadata => _TestMetadata();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({User? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<User?>.broadcast();
  User? _currentUser;

  String? lastResetEmail;
  String? lastUpdatedPassword;
  String? lastRequestedEmail;
  String? reloadedEmailAfterVerify;
  AuthException? errorOnChangePassword;
  AuthException? errorOnSignOut;
  int signOutCalls = 0;

  @override
  Stream<User?> get authStateChanges => _controller.stream;

  @override
  User? get currentUser => _currentUser;

  @override
  Future<User> updateDisplayName(String displayName) async {
    final user = _currentUser! as _TestUser;
    user.displayName = displayName.trim();
    return user;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (errorOnChangePassword != null) throw errorOnChangePassword!;
    if (currentPassword == newPassword) {
      throw const AuthException(
        'New password must be different from your current password.',
      );
    }
    lastUpdatedPassword = newPassword;
  }

  @override
  Future<void> requestEmailChange({
    required String currentPassword,
    required String newEmail,
  }) async {
    lastRequestedEmail = newEmail;
  }

  @override
  Future<User?> reloadCurrentUser() async {
    final user = _currentUser! as _TestUser;
    if (reloadedEmailAfterVerify != null) {
      user.email = reloadedEmailAfterVerify;
    }
    return user;
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    lastResetEmail = email;
  }

  @override
  Future<void> signOut() async {
    if (errorOnSignOut != null) throw errorOnSignOut!;
    signOutCalls++;
    _currentUser = null;
    _controller.add(null);
  }

  void dispose() => _controller.close();
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};
  FirestoreServiceException? errorOnGet;
  FirestoreServiceException? errorOnUpdate;
  int updateCalls = 0;

  @override
  Future<UserProfile?> getUserProfile(String uid) async {
    if (errorOnGet != null) throw errorOnGet!;
    return profiles[uid];
  }

  @override
  Future<void> createUserProfile({
    required String uid,
    required String displayName,
    required String email,
  }) async {
    profiles[uid] = UserProfile(
      uid: uid,
      displayName: displayName,
      email: email,
      createdAt: DateTime(2026, 2, 10),
    );
  }

  @override
  Future<void> updateUserProfile({
    required String uid,
    String? displayName,
    String? email,
  }) async {
    if (errorOnUpdate != null) throw errorOnUpdate!;
    updateCalls++;
    final existing = profiles[uid]!;
    profiles[uid] = existing.copyWith(
      displayName: displayName,
      email: email,
    );
  }
}

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late SettingsService settingsService;
  late ThemeController themeController;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    authService = _FakeAuthService(
      initialUser: _TestUser(
        uid: 'u1',
        email: 'ali@example.com',
        displayName: 'Ali Khan',
      ),
    );
    firestoreService = _FakeFirestoreService()
      ..profiles['u1'] = UserProfile(
        uid: 'u1',
        displayName: 'Ali Khan',
        email: 'ali@example.com',
        createdAt: DateTime(2026, 2, 10),
      );
    settingsService = SettingsService();
    themeController = ThemeController(ThemeMode.light, settingsService);
  });

  tearDown(() {
    authService.dispose();
    themeController.dispose();
  });

  Widget buildApp() {
    return SplitMateApp(
      themeController: themeController,
      settingsService: settingsService,
      authService: authService,
      firestoreService: firestoreService,
    );
  }

  testWidgets('ProfileScreen displays Firestore profile and EditProfile handles partial sync failure + retry', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.profile);
    await tester.pumpAndSettle();

    expect(find.text('Ali Khan'), findsOneWidget);
    expect(find.text('ali@example.com'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('10 Feb 2026'), findsOneWidget);

    await tester.tap(find.text('Edit Profile'));
    await tester.pumpAndSettle();

    // Reject empty name
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Display Name'),
      '   ',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter your full name.'), findsOneWidget);

    // Partial failure: Auth succeeds, Firestore fails
    firestoreService.errorOnUpdate = const FirestoreServiceException(
      'Database offline.',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Display Name'),
      'Ali Raza',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('syncing with Firestore failed'), findsOneWidget);
    expect(find.text('Retry Sync'), findsOneWidget);

    // Retry sync succeeds and refreshes ProfileScreen
    firestoreService.errorOnUpdate = null;
    await tester.tap(find.text('Retry Sync'));
    await tester.pumpAndSettle();
    expect(find.text('Ali Raza'), findsOneWidget);
    expect(firestoreService.profiles['u1']!.displayName, 'Ali Raza');
  });

  testWidgets('ChangePasswordScreen validates mismatch and updates password', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.changePassword);
    await tester.pumpAndSettle();

    const strongPassword = r'M9#kP2!vQ7$xL4@n';
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Current Password'),
      'OldPassword!1',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'New Password'),
      strongPassword,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm New Password'),
      'Different!1',
    );
    final updateBtn = find.text('Update Password');
    await tester.ensureVisible(updateBtn);
    await tester.tap(updateBtn);
    await tester.pumpAndSettle();
    expect(find.text('Passwords do not match.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm New Password'),
      strongPassword,
    );
    await tester.ensureVisible(updateBtn);
    await tester.tap(updateBtn);
    await tester.pumpAndSettle();
    expect(
      find.text('Your password has been updated successfully.'),
      findsOneWidget,
    );
    expect(authService.lastUpdatedPassword, strongPassword);
  });

  testWidgets('ChangeEmailScreen waits for verification before updating Firestore', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.changeEmail);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'New Email Address'),
      'newali@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Current Password'),
      'OldPassword!1',
    );
    await tester.tap(find.text('Send Verification Link'));
    await tester.pumpAndSettle();

    // Pending: Firestore must NOT be updated yet
    expect(firestoreService.updateCalls, 0);
    expect(find.text('Check Verification & Sync'), findsOneWidget);

    // Still unverified
    await tester.tap(find.text('Check Verification & Sync'));
    await tester.pumpAndSettle();
    expect(firestoreService.updateCalls, 0);
    expect(find.textContaining('Verification is still pending'), findsOneWidget);

    // Now verified in Firebase Auth -> sync updates Firestore
    authService.reloadedEmailAfterVerify = 'newali@example.com';
    await tester.tap(find.text('Check Verification & Sync'));
    await tester.pumpAndSettle();
    expect(firestoreService.updateCalls, 1);
    expect(firestoreService.profiles['u1']!.email, 'newali@example.com');
    expect(
      find.textContaining('verified and updated to newali@example.com'),
      findsOneWidget,
    );
  });

  testWidgets('SettingsScreen renders all 5 sections, persists theme/notifications, sends reset, handles logout, and fits 320px dark theme', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.settings);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('About SplitMate'), findsOneWidget);
    expect(find.text('Version 1.0.0 (Build 1)'), findsOneWidget);

    // Switch to Dark Mode
    final darkTile = find.text('Dark Mode');
    await tester.ensureVisible(darkTile);
    await tester.tap(darkTile);
    await tester.pumpAndSettle();
    expect(themeController.value, ThemeMode.dark);
    expect(await settingsService.loadThemeMode(), ThemeMode.dark);

    // Toggle notification switch
    final expenseSwitch = find.text('Expense Activity');
    await tester.ensureVisible(expenseSwitch);
    await tester.tap(expenseSwitch);
    await tester.pumpAndSettle();
    final prefs = await settingsService.loadNotificationPreferences();
    expect(prefs.expenseActivity, isFalse);
    expect(prefs.settlementActivity, isTrue);

    // Password reset
    final resetTile = find.text('Reset Password');
    await tester.ensureVisible(resetTile);
    await tester.tap(resetTile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send Link'));
    await tester.pumpAndSettle();
    expect(authService.lastResetEmail, 'ali@example.com');

    // Logout cancel does not sign out
    final logoutTile = find.text('Logout');
    await tester.ensureVisible(logoutTile);
    await tester.tap(logoutTile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(authService.signOutCalls, 0);

    // Logout confirm signs out and navigates to WelcomeScreen via AuthGate
    await tester.ensureVisible(logoutTile);
    await tester.tap(logoutTile);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Logout'),
      ),
    );
    await tester.pumpAndSettle();
    expect(authService.signOutCalls, 1);
    expect(find.text('SplitMate'), findsOneWidget);
  });
}
