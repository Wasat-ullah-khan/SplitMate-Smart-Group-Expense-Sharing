import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/settlement_request.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/exchange_rate_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/settings_service.dart';
import 'package:splitmate/services/settlement_service.dart';
import 'package:splitmate/theme/theme_controller.dart';

class _TestMetadata implements UserMetadata {
  @override
  DateTime? get creationTime => DateTime(2026, 1, 10);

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
  String? reloadedEmail;

  void setUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  @override
  Stream<User?> get authStateChanges {
    late final StreamController<User?> out;
    StreamSubscription<User?>? sub;
    out = StreamController<User?>(
      onListen: () {
        out.add(_currentUser);
        sub = _controller.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  User? get currentUser => _currentUser;

  @override
  Future<User> updateDisplayName(String displayName) async {
    final user = _currentUser! as _TestUser;
    user.displayName = displayName.trim();
    return user;
  }

  @override
  Future<void> requestEmailChange({
    required String currentPassword,
    required String newEmail,
  }) async {}

  @override
  Future<User?> reloadCurrentUser() async {
    final user = _currentUser! as _TestUser;
    if (reloadedEmail != null) {
      user.email = reloadedEmail;
    }
    return user;
  }

  void dispose() => _controller.close();
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};

  @override
  Future<UserProfile?> getUserProfile(String uid) async => profiles[uid];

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
      createdAt: DateTime(2026, 1, 10),
    );
  }

  @override
  Future<void> updateUserProfile({
    required String uid,
    String? displayName,
    String? email,
  }) async {
    final existing = profiles[uid]!;
    profiles[uid] = existing.copyWith(
      displayName: displayName,
      email: email,
    );
  }
}

class _FakeGroupService extends GroupService {
  final List<Group> groups = [];

  @override
  Future<List<Group>> getUserGroups() async => List<Group>.from(groups);

  @override
  Future<Group?> getGroup(String groupId) async {
    for (final g in groups) {
      if (g.id == groupId) return g;
    }
    return null;
  }

  @override
  Stream<List<Group>> watchUserGroups() =>
      Stream.value(List<Group>.from(groups));
}

class _FakeExpenseService extends ExpenseService {
  final Map<String, List<Expense>> byGroup = {};

  @override
  Future<List<Expense>> getGroupExpenses(String groupId) async =>
      List<Expense>.from(byGroup[groupId] ?? const []);

  @override
  Future<Expense?> getExpense({
    required String groupId,
    required String expenseId,
  }) async {
    for (final e in byGroup[groupId] ?? const <Expense>[]) {
      if (e.id == expenseId) return e;
    }
    return null;
  }

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) =>
      Stream.value(List<Expense>.from(byGroup[groupId] ?? const []));
}

class _FakeSettlementService extends SettlementService {
  final Map<String, List<Settlement>> byGroup = {};
  final Map<String, List<SettlementRequest>> requestsByGroup = {};

  @override
  Stream<List<Settlement>> watchGroupSettlements(String groupId) =>
      Stream.value(List<Settlement>.from(byGroup[groupId] ?? const []));

  @override
  Stream<List<SettlementRequest>> watchGroupSettlementRequests(String groupId) =>
      Stream.value(
        List<SettlementRequest>.from(requestsByGroup[groupId] ?? const []),
      );
}

class _TrackingHttpClient extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    throw UnimplementedError();
  }

  @override
  void close() {
    closed = true;
  }
}

ExchangeRateService _mockExchangeRateService() {
  final client = MockClient((request) async {
    if (request.url.path == '/v2/currencies') {
      return http.Response(
        jsonEncode([
          {'iso_code': 'PKR', 'name': 'Pakistani Rupee', 'symbol': 'Rs'},
          {'iso_code': 'USD', 'name': 'US Dollar', 'symbol': r'$'},
          {'iso_code': 'EUR', 'name': 'Euro', 'symbol': '€'},
        ]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (request.url.path.startsWith('/v2/rate/')) {
      final parts = request.url.pathSegments;
      return http.Response(
        jsonEncode({
          'base': parts[2].toUpperCase(),
          'quote': parts[3].toUpperCase(),
          'rate': 278.5,
          'date': '2026-12-23',
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    return http.Response('{}', 404);
  });
  return ExchangeRateService(httpClient: client);
}

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late _FakeGroupService groupService;
  late _FakeExpenseService expenseService;
  late _FakeSettlementService settlementService;
  late SettingsService settingsService;
  late ExchangeRateService exchangeRateService;

  late Group pkrGroup;
  late Group usdGroup;
  late Expense dinnerExpense;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    authService = _FakeAuthService(
      initialUser: _TestUser(
        uid: 'ali',
        email: 'ali@example.com',
        displayName: 'Ali Khan',
      ),
    );
    firestoreService = _FakeFirestoreService()
      ..profiles['ali'] = UserProfile(
        uid: 'ali',
        displayName: 'Ali Khan',
        email: 'ali@example.com',
        createdAt: DateTime(2026, 1, 10),
      )
      ..profiles['ahmed'] = UserProfile(
        uid: 'ahmed',
        displayName: 'Ahmed Raza',
        email: 'ahmed@example.com',
        createdAt: DateTime(2026, 1, 12),
      );

    pkrGroup = Group(
      id: 'g1',
      name: 'Northern Areas Winter Adventure Trip 2026',
      description: 'Shared transport, hotel stays, and dining expenses.',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 1),
    );
    usdGroup = Group(
      id: 'g2',
      name: 'Remote SaaS Tools',
      description: 'Monthly shared subscriptions.',
      currencyCode: 'USD',
      createdBy: 'ahmed',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 5),
    );
    groupService = _FakeGroupService()..groups.addAll([pkrGroup, usdGroup]);

    dinnerExpense = Expense(
      id: 'e1',
      groupId: 'g1',
      title: 'Team Welcome Dinner at Monal',
      amount: 5000,
      currencyCode: 'PKR',
      category: 'Food',
      paidBy: 'ali',
      participantIds: const ['ali', 'ahmed'],
      splits: const {'ali': 2500, 'ahmed': 2500},
      splitType: ExpenseSplitType.equal,
      createdBy: 'ali',
      createdAt: DateTime(2026, 12, 20),
    );
    expenseService = _FakeExpenseService()
      ..byGroup['g1'] = [dinnerExpense]
      ..byGroup['g2'] = [
        Expense(
          id: 'e2',
          groupId: 'g2',
          title: 'Cloud Hosting',
          amount: 40,
          currencyCode: 'USD',
          category: 'Bills',
          paidBy: 'ahmed',
          participantIds: const ['ali', 'ahmed'],
          splits: const {'ali': 20, 'ahmed': 20},
          splitType: ExpenseSplitType.equal,
          createdBy: 'ahmed',
          createdAt: DateTime(2026, 12, 21),
        ),
      ];

    settlementService = _FakeSettlementService()
      ..byGroup['g1'] = [
        Settlement(
          id: 's1',
          groupId: 'g1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 1000,
          currencyCode: 'PKR',
          note: 'Partial cash repayment',
          status: SettlementStatus.approved,
          source: SettlementSource.adminDirect,
          createdBy: 'ali',
          createdAt: DateTime(2026, 12, 22),
        ),
      ]
      ..requestsByGroup['g1'] = [
        SettlementRequest(
          id: 'r1',
          groupId: 'g1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 500,
          currencyCode: 'PKR',
          note: 'Bank transfer sent',
          status: SettlementRequestStatus.pending,
          requestedBy: 'ahmed',
          requestedAt: DateTime(2026, 12, 23),
        ),
      ];

    settingsService = SettingsService();
    exchangeRateService = _mockExchangeRateService();
  });

  tearDown(() {
    authService.dispose();
    exchangeRateService.dispose();
  });

  Widget buildApp(ThemeController themeController) {
    return SplitMateApp(
      themeController: themeController,
      settingsService: settingsService,
      authService: authService,
      firestoreService: firestoreService,
      groupService: groupService,
      expenseService: expenseService,
      settlementService: settlementService,
      exchangeRateService: exchangeRateService,
    );
  }

  Future<void> pumpViewport(
    WidgetTester tester,
    Size size,
    ThemeMode mode,
    List<({String route, Object? args})> routes,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final themeController = ThemeController(mode, settingsService);
    addTearDown(themeController.dispose);

    await tester.pumpWidget(buildApp(themeController));
    await tester.pumpAndSettle();
    expect(
      tester.takeException(),
      isNull,
      reason: 'Initial route failed at $size in $mode',
    );

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    for (final entry in routes) {
      navigator.pushNamed(entry.route, arguments: entry.args);
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'Route ${entry.route} overflowed or threw at $size in $mode',
      );
      navigator.pop();
      await tester.pumpAndSettle();
    }
  }

  final viewports = <Size>[
    const Size(320, 640),
    const Size(360, 800),
    const Size(390, 844),
    const Size(412, 915),
  ];

  group('Responsive & theme matrix (20 screens x 4 sizes x light/dark)', () {
    for (final size in viewports) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        testWidgets(
          'all authenticated screens render cleanly at ${size.width.toInt()}x${size.height.toInt()} (${mode.name})',
          (tester) async {
            final authenticatedRoutes = <({String route, Object? args})>[
              (route: AppRoutes.groups, args: null),
              (route: AppRoutes.createGroup, args: null),
              (route: AppRoutes.groupDetails, args: pkrGroup),
              (route: AppRoutes.editGroup, args: pkrGroup),
              (route: AppRoutes.expenseHistory, args: pkrGroup),
              (route: AppRoutes.addExpense, args: AddExpenseArgs(group: pkrGroup)),
              (
                route: AppRoutes.expenseDetails,
                args: ExpenseDetailsArgs(
                  group: pkrGroup,
                  expenseId: dinnerExpense.id,
                  initialExpense: dinnerExpense,
                ),
              ),
              (route: AppRoutes.groupBalances, args: pkrGroup),
              (route: AppRoutes.settlementHistory, args: pkrGroup),
              (route: AppRoutes.recordSettlement, args: pkrGroup),
              (route: AppRoutes.reports, args: null),
              (route: AppRoutes.currencyConverter, args: null),
              (route: AppRoutes.profile, args: null),
              (route: AppRoutes.editProfile, args: 'Ali Khan'),
              (route: AppRoutes.changePassword, args: null),
              (route: AppRoutes.changeEmail, args: null),
              (route: AppRoutes.settings, args: null),
            ];

            await pumpViewport(tester, size, mode, authenticatedRoutes);
          },
        );
      }
    }

    testWidgets(
      'unauthenticated screens render cleanly at 320x640 and 412x915 in light and dark mode',
      (tester) async {
        authService.setUser(null);
        for (final size in [const Size(320, 640), const Size(412, 915)]) {
          for (final mode in [ThemeMode.light, ThemeMode.dark]) {
            await pumpViewport(tester, size, mode, const [
              (route: AppRoutes.login, args: null),
              (route: AppRoutes.register, args: null),
              (route: AppRoutes.forgotPassword, args: null),
            ]);
          }
        }
      },
    );
  });

  group('Phase 10 bug fix regressions', () {
    testWidgets('CurrencyConverterScreen Swap visibly updates both dropdowns', (
      tester,
    ) async {
      final themeController = ThemeController(ThemeMode.light, settingsService);
      addTearDown(themeController.dispose);

      await tester.pumpWidget(buildApp(themeController));
      await tester.pumpAndSettle();

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed(AppRoutes.currencyConverter);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('from_USD')),
          matching: find.textContaining('USD'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('to_PKR')),
          matching: find.textContaining('PKR'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Swap'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('from_PKR')), findsOneWidget);
      expect(find.byKey(const ValueKey('to_USD')), findsOneWidget);
    });

    testWidgets('Dashboard refreshes display name after Profile -> Edit Profile save', (
      tester,
    ) async {
      final themeController = ThemeController(ThemeMode.light, settingsService);
      addTearDown(themeController.dispose);

      await tester.pumpWidget(buildApp(themeController));
      await tester.pumpAndSettle();
      expect(find.text('Welcome, Ali Khan'), findsOneWidget);

      final profileAction = find.text('Profile');
      await tester.ensureVisible(profileAction);
      await tester.tap(profileAction);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Display Name'),
        'Ali Updated',
      );
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(find.text('Ali Updated'), findsOneWidget);

      // Navigate back to Dashboard -> header must refresh automatically
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pop();
      await tester.pumpAndSettle();

      expect(find.text('Welcome, Ali Updated'), findsOneWidget);
    });

    testWidgets('SettingsScreen refreshes currentEmail after returning from ChangeEmailScreen', (
      tester,
    ) async {
      final themeController = ThemeController(ThemeMode.light, settingsService);
      addTearDown(themeController.dispose);

      await tester.pumpWidget(buildApp(themeController));
      await tester.pumpAndSettle();

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed(AppRoutes.settings);
      await tester.pumpAndSettle();

      expect(find.text('ali@example.com'), findsOneWidget);

      await tester.tap(find.text('Change Email'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'New Email Address'),
        'updated@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Current Password'),
        'OldPassword!1',
      );
      await tester.tap(find.text('Send Verification Link'));
      await tester.pumpAndSettle();

      authService.reloadedEmail = 'updated@example.com';
      await tester.tap(find.text('Check Verification & Sync'));
      await tester.pumpAndSettle();

      navigator.pop();
      await tester.pumpAndSettle();

      expect(find.text('updated@example.com'), findsOneWidget);
    });

    test('ExchangeRateService.dispose only closes internally created http.Client', () {
      final externalClient = _TrackingHttpClient();
      final injectedService = ExchangeRateService(httpClient: externalClient);
      injectedService.dispose();
      expect(externalClient.closed, isFalse);

      final ownedService = ExchangeRateService();
      expect(() => ownedService.dispose(), returnsNormally);
    });
  });

  group('End-to-end navigation & back navigation', () {
    testWidgets('navigates between major routes and handles unknown route fallback', (
      tester,
    ) async {
      final themeController = ThemeController(ThemeMode.light, settingsService);
      addTearDown(themeController.dispose);

      await tester.pumpWidget(buildApp(themeController));
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));

      for (final route in [
        AppRoutes.groups,
        AppRoutes.reports,
        AppRoutes.currencyConverter,
      ]) {
        navigator.pushNamed(route);
        await tester.pumpAndSettle();
        navigator.pop();
        await tester.pumpAndSettle();
        expect(find.text('Dashboard'), findsOneWidget);
      }

      // Dashboard -> Profile -> Edit Profile -> Back -> Back
      navigator.pushNamed(AppRoutes.profile);
      await tester.pumpAndSettle();
      navigator.pushNamed(AppRoutes.editProfile, arguments: 'Ali Khan');
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Profile'), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Dashboard'), findsOneWidget);

      // Dashboard -> Settings -> Change Password -> Back -> Back
      navigator.pushNamed(AppRoutes.settings);
      await tester.pumpAndSettle();
      navigator.pushNamed(AppRoutes.changePassword);
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Dashboard'), findsOneWidget);

      // Unknown route fallback
      navigator.pushNamed('/non-existent-route');
      await tester.pumpAndSettle();
      expect(find.text('Page Not Found'), findsWidgets);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Dashboard'), findsOneWidget);
    });
  });
}
