import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/theme/theme_controller.dart';

class _TestUser implements User {
  _TestUser({
    required this.uid,
    required this.email,
    required this.displayName,
  });

  @override
  final String uid;

  @override
  final String? email;

  @override
  final String? displayName;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({User? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<User?>.broadcast();
  User? _currentUser;

  String? lastLoginEmail;
  String? lastRegisteredName;
  String? lastRegisteredEmail;
  String? lastResetEmail;
  AuthException? errorToThrow;

  @override
  Stream<User?> get authStateChanges => _controller.stream;

  @override
  User? get currentUser => _currentUser;

  void emitUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  @override
  Future<User?> registerWithEmailAndPassword({
    required String fullName,
    required String email,
    required String password,
  }) async {
    if (errorToThrow != null) throw errorToThrow!;
    lastRegisteredName = fullName.trim();
    lastRegisteredEmail = email;
    final user = _TestUser(
      uid: 'uid-1',
      email: email,
      displayName: fullName.trim(),
    );
    emitUser(user);
    return user;
  }

  @override
  Future<User?> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    if (errorToThrow != null) throw errorToThrow!;
    lastLoginEmail = email;
    final user = _TestUser(
      uid: 'uid-1',
      email: email,
      displayName: 'Test User',
    );
    emitUser(user);
    return user;
  }

  @override
  Future<void> signOut() async {
    if (errorToThrow != null) throw errorToThrow!;
    emitUser(null);
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    if (errorToThrow != null) throw errorToThrow!;
    lastResetEmail = email;
  }

  void dispose() {
    _controller.close();
  }
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};

  FirestoreServiceException? errorOnCreate;
  FirestoreServiceException? errorOnGet;
  Completer<UserProfile?>? getCompleter;

  String? lastCreatedUid;
  String? lastCreatedDisplayName;
  String? lastCreatedEmail;

  @override
  Future<void> createUserProfile({
    required String uid,
    required String displayName,
    required String email,
  }) async {
    if (errorOnCreate != null) throw errorOnCreate!;
    lastCreatedUid = uid;
    lastCreatedDisplayName = displayName.trim();
    lastCreatedEmail = email.trim().toLowerCase();
    profiles.putIfAbsent(
      uid,
      () => UserProfile(
        uid: uid,
        displayName: displayName.trim(),
        email: email.trim().toLowerCase(),
      ),
    );
  }

  @override
  Future<UserProfile?> getUserProfile(String uid) async {
    if (getCompleter != null) {
      return getCompleter!.future;
    }
    if (errorOnGet != null) throw errorOnGet!;
    return profiles[uid];
  }
}

void main() {
  late _FakeAuthService fakeAuth;
  late _FakeFirestoreService fakeFirestore;

  setUp(() {
    fakeAuth = _FakeAuthService();
    fakeFirestore = _FakeFirestoreService();
  });

  tearDown(() {
    fakeAuth.dispose();
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    ThemeController? themeController,
  }) async {
    await tester.pumpWidget(
      SplitMateApp(
        authService: fakeAuth,
        firestoreService: fakeFirestore,
        themeController: themeController,
      ),
    );
    fakeAuth.emitUser(fakeAuth.currentUser);
    await tester.pumpAndSettle();
  }

  testWidgets('Welcome screen displays app branding and action buttons',
      (WidgetTester tester) async {
    await pumpApp(tester);

    expect(find.text('SplitMate'), findsOneWidget);
    expect(find.text('Smart Group Expense Sharing'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
  });

  testWidgets('Welcome screen buttons navigate to auth screens',
      (WidgetTester tester) async {
    await pumpApp(tester);

    final loginButton = find.text('Login');
    await tester.ensureVisible(loginButton);
    await tester.tap(loginButton);
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    final createAccountButton = find.text('Create Account');
    await tester.ensureVisible(createAccountButton);
    await tester.tap(createAccountButton);
    await tester.pumpAndSettle();
    expect(find.text('Join SplitMate'), findsOneWidget);
  });

  testWidgets('Theme toggle switches between light and dark modes',
      (WidgetTester tester) async {
    final controller = ThemeController(ThemeMode.light);
    addTearDown(controller.dispose);

    await pumpApp(tester, themeController: controller);
    expect(controller.value, ThemeMode.light);

    await tester.tap(find.byIcon(Icons.dark_mode_outlined));
    await tester.pumpAndSettle();
    expect(controller.value, ThemeMode.dark);

    await tester.tap(find.byIcon(Icons.light_mode_outlined));
    await tester.pumpAndSettle();
    expect(controller.value, ThemeMode.light);
  });

  testWidgets('Login validates inputs, shows errors, and signs in',
      (WidgetTester tester) async {
    await pumpApp(tester);

    final loginButton = find.text('Login');
    await tester.ensureVisible(loginButton);
    await tester.tap(loginButton);
    await tester.pumpAndSettle();

    // Submit empty form
    final loginSubmit = find.widgetWithText(ElevatedButton, 'Login');
    await tester.ensureVisible(loginSubmit);
    await tester.tap(loginSubmit);
    await tester.pumpAndSettle();
    expect(find.text('Please enter your email address.'), findsOneWidget);
    expect(find.text('Please enter your password.'), findsOneWidget);

    // Toggle password visibility
    final visibilityIcon = find.byIcon(Icons.visibility_outlined);
    await tester.ensureVisible(visibilityIcon);
    await tester.tap(visibilityIcon);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

    // Fill valid inputs (with outer spaces & mixed case) and simulate auth error
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email Address'),
      '  Ali@Example.com  ',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'password123',
    );
    fakeAuth.errorToThrow = const AuthException('Incorrect password.');
    await tester.ensureVisible(loginSubmit);
    await tester.tap(loginSubmit);
    await tester.pumpAndSettle();
    expect(find.text('Incorrect password.'), findsOneWidget);

    // Clear error and sign in successfully
    fakeAuth.errorToThrow = null;
    await tester.ensureVisible(loginSubmit);
    await tester.tap(loginSubmit);
    await tester.pumpAndSettle();

    expect(fakeAuth.lastLoginEmail, 'ali@example.com');
    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('Welcome, Test User'), findsOneWidget);
    expect(find.text('Logout'), findsOneWidget);

    // Sign out returns to Welcome screen
    final logoutButton = find.text('Logout');
    await tester.ensureVisible(logoutButton);
    await tester.tap(logoutButton);
    await tester.pumpAndSettle();
    expect(find.text('SplitMate'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
  });

  testWidgets(
      'Registration updates strength live, blocks weak passwords, and creates strong account',
      (WidgetTester tester) async {
    await pumpApp(tester);

    final createBtn = find.text('Create Account');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    final submitCreateBtn =
        find.widgetWithText(ElevatedButton, 'Create Account');
    expect(tester.widget<ElevatedButton>(submitCreateBtn).onPressed, isNull);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Full Name'),
      'Sara Ahmed',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email Address'),
      '  Sara@Example.COM  ',
    );

    // Predictable long password must stay Weak and keep button disabled
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'Password123456789!',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm Password'),
      'Password123456789!',
    );
    await tester.pumpAndSettle();
    expect(find.text('Weak'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(submitCreateBtn).onPressed, isNull);

    // Enter strong unique password
    const strongPassword = r'M9#kP2!vQ7$xL4@n';
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      strongPassword,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm Password'),
      strongPassword,
    );
    await tester.pumpAndSettle();

    expect(find.text('Very Strong'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(submitCreateBtn).onPressed,
      isNotNull,
    );

    await tester.ensureVisible(submitCreateBtn);
    await tester.tap(submitCreateBtn);
    await tester.pumpAndSettle();

    expect(fakeAuth.lastRegisteredName, 'Sara Ahmed');
    expect(fakeAuth.lastRegisteredEmail, 'sara@example.com');
    expect(fakeFirestore.lastCreatedUid, 'uid-1');
    expect(fakeFirestore.lastCreatedDisplayName, 'Sara Ahmed');
    expect(fakeFirestore.lastCreatedEmail, 'sara@example.com');
    expect(find.text('Welcome, Sara Ahmed'), findsOneWidget);
  });

  testWidgets('Registration shows error when Firestore profile creation fails',
      (WidgetTester tester) async {
    fakeFirestore.errorOnCreate = const FirestoreServiceException(
      'Database unavailable.',
      code: 'unavailable',
    );
    await pumpApp(tester);

    final createBtn = find.text('Create Account');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    const strongPassword = r'M9#kP2!vQ7$xL4@n';
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Full Name'),
      'Sara Ahmed',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email Address'),
      'sara@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      strongPassword,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm Password'),
      strongPassword,
    );
    await tester.pumpAndSettle();

    final submitCreateBtn =
        find.widgetWithText(ElevatedButton, 'Create Account');
    await tester.ensureVisible(submitCreateBtn);
    await tester.tap(submitCreateBtn);
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        'Your account was created, but we could not save your profile: Database unavailable.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Dashboard shows loading state then displays Firestore profile',
      (WidgetTester tester) async {
    final user = _TestUser(
      uid: 'uid-1',
      email: 'auth@example.com',
      displayName: 'Auth Fallback',
    );
    fakeAuth = _FakeAuthService(initialUser: user);
    fakeFirestore.getCompleter = Completer<UserProfile?>();

    await tester.pumpWidget(
      SplitMateApp(
        authService: fakeAuth,
        firestoreService: fakeFirestore,
      ),
    );
    fakeAuth.emitUser(user);
    await tester.pump();

    expect(find.text('Loading your profile...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    fakeFirestore.getCompleter!.complete(
      const UserProfile(
        uid: 'uid-1',
        displayName: 'Firestore Name',
        email: 'firestore@example.com',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome, Firestore Name'), findsOneWidget);
    expect(find.text('firestore@example.com'), findsOneWidget);
  });

  testWidgets(
      'Dashboard shows error message and falls back to Auth user info on failure',
      (WidgetTester tester) async {
    final user = _TestUser(
      uid: 'uid-1',
      email: 'fallback@example.com',
      displayName: 'Fallback User',
    );
    fakeAuth = _FakeAuthService(initialUser: user);
    fakeFirestore.errorOnGet = const FirestoreServiceException(
      'The database service is temporarily unavailable. Please try again.',
      code: 'unavailable',
    );

    await pumpApp(tester);

    expect(find.text('Welcome, Fallback User'), findsOneWidget);
    expect(find.text('fallback@example.com'), findsOneWidget);
    expect(
      find.text(
        'The database service is temporarily unavailable. Please try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry Loading Profile'), findsOneWidget);
  });

  testWidgets('Forgot Password sends reset email and shows confirmation',
      (WidgetTester tester) async {
    await pumpApp(tester);

    final loginButton = find.text('Login');
    await tester.ensureVisible(loginButton);
    await tester.tap(loginButton);
    await tester.pumpAndSettle();

    final forgotLink = find.text('Forgot Password?');
    await tester.ensureVisible(forgotLink);
    await tester.tap(forgotLink);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email Address'),
      '  User@Example.COM  ',
    );
    final sendResetBtn = find.text('Send Reset Link');
    await tester.ensureVisible(sendResetBtn);
    await tester.tap(sendResetBtn);
    await tester.pumpAndSettle();

    expect(fakeAuth.lastResetEmail, 'user@example.com');
    expect(
      find.textContaining('A password reset link has been sent to user@example.com'),
      findsOneWidget,
    );
  });

  testWidgets('Logged-out users are blocked from protected dashboard route',
      (WidgetTester tester) async {
    await pumpApp(tester);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.dashboard);
    // Pump one frame so the new AuthGate mounts and subscribes to the stream.
    await tester.pump();
    fakeAuth.emitUser(null);
    await tester.pumpAndSettle();

    expect(find.text('SplitMate'), findsOneWidget);
    expect(find.text('Dashboard'), findsNothing);
  });
}
