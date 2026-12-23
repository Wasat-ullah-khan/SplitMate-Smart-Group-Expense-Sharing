import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/app_notification.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/group_activity.dart';
import 'package:splitmate/models/group_invitation.dart';
import 'package:splitmate/models/join_request.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/settlement_request.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/activity_service.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/exchange_rate_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/invitation_service.dart';
import 'package:splitmate/services/notification_service.dart';
import 'package:splitmate/services/settings_service.dart';
import 'package:splitmate/services/settlement_service.dart';
import 'package:splitmate/theme/theme_controller.dart';
import 'package:splitmate/widgets/app_navigation_drawer.dart';
import 'package:splitmate/widgets/common_app_bar.dart';

class _NavTestMetadata implements UserMetadata {
  @override
  DateTime? get creationTime => DateTime(2026, 1, 10);

  @override
  DateTime? get lastSignInTime => DateTime(2026, 12, 23);
}

class _NavTestUser implements User {
  _NavTestUser({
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
  UserMetadata get metadata => _NavTestMetadata();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({User? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<User?>.broadcast();
  User? _currentUser;
  int signOutCalls = 0;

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
  Future<void> signOut() async {
    signOutCalls++;
    _currentUser = null;
    _controller.add(null);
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

class _FakeActivityService extends ActivityService {
  @override
  Stream<List<GroupActivity>> watchGroupActivities(
    String groupId, {
    int limit = ActivityService.defaultPageSize,
  }) =>
      Stream.value(const []);

  @override
  Future<List<GroupActivity>> getGroupActivities(
    String groupId, {
    int limit = ActivityService.defaultPageSize,
    DateTime? startAfterCreatedAt,
  }) async =>
      const [];
}

class _FakeNotificationService extends NotificationService {
  @override
  Stream<List<AppNotification>> watchCurrentUserNotifications({
    int limit = NotificationService.defaultLimit,
  }) =>
      Stream.value(const []);

  @override
  Stream<int> watchUnreadCount({int limit = 100}) => Stream.value(0);
}

class _FakeInvitationService extends InvitationService {
  @override
  Stream<GroupInvitation?> watchLatestGroupInvitation(String groupId) =>
      Stream.value(null);

  @override
  Stream<List<JoinRequest>> watchGroupJoinRequests(String groupId) =>
      Stream.value(const []);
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

Future<void> _openDrawer(WidgetTester tester) async {
  final menuBtn = find.byTooltip('Open navigation menu');
  expect(menuBtn, findsOneWidget);
  await tester.tap(menuBtn);
  await tester.pumpAndSettle();
  expect(find.byType(NavigationDrawer), findsOneWidget);
}

Future<void> _selectDrawerItem(WidgetTester tester, String label) async {
  final finder = find.descendant(
    of: find.byType(NavigationDrawer),
    matching: find.text(label),
  );
  final scrollable = find.descendant(
    of: find.byType(NavigationDrawer),
    matching: find.byType(Scrollable),
  );
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      150,
      scrollable: scrollable.first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  final targetCenter = tester.getCenter(finder);
  if (targetCenter.dy > tester.view.physicalSize.height / tester.view.devicePixelRatio - 16) {
    await tester.drag(scrollable.first, const Offset(0, -250));
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late _FakeGroupService groupService;
  late _FakeExpenseService expenseService;
  late _FakeSettlementService settlementService;
  late _FakeActivityService activityService;
  late _FakeNotificationService notificationService;
  late _FakeInvitationService invitationService;
  late SettingsService settingsService;
  late ExchangeRateService exchangeRateService;
  late Group sampleGroup;
  late Expense sampleExpense;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    authService = _FakeAuthService(
      initialUser: _NavTestUser(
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
      );

    sampleGroup = Group(
      id: 'grp-trip-1',
      name: 'Murree Weekend Trip',
      description: 'Hotel and dinner expenses',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali'],
      createdAt: DateTime(2026, 12, 1),
    );
    groupService = _FakeGroupService()..groups.add(sampleGroup);

    sampleExpense = Expense(
      id: 'exp-hotel-99',
      groupId: sampleGroup.id,
      title: 'Hotel Booking',
      amount: 8000,
      currencyCode: 'PKR',
      category: 'Travel',
      paidBy: 'ali',
      participantIds: const ['ali'],
      splits: const {'ali': 8000},
      splitType: ExpenseSplitType.equal,
      createdBy: 'ali',
      createdAt: DateTime(2026, 12, 20),
    );
    expenseService = _FakeExpenseService()
      ..byGroup[sampleGroup.id] = [sampleExpense];
    settlementService = _FakeSettlementService();
    activityService = _FakeActivityService();
    notificationService = _FakeNotificationService();
    invitationService = _FakeInvitationService();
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
      activityService: activityService,
      notificationService: notificationService,
      invitationService: invitationService,
      exchangeRateService: exchangeRateService,
    );
  }

  testWidgets('drawer opens, closes, navigates all top-level destinations, avoids duplicates, and preserves Back to Dashboard', (
    tester,
  ) async {
    final themeController = ThemeController(ThemeMode.light, settingsService);
    addTearDown(themeController.dispose);

    await tester.pumpWidget(buildApp(themeController));
    await tester.pumpAndSettle();

    expect(find.text('Dashboard'), findsOneWidget);

    // Open drawer and verify header + real Activity destination
    await _openDrawer(tester);
    expect(find.text('Ali Khan'), findsWidgets);
    expect(find.text('ali@example.com'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(NavigationDrawer),
        matching: find.text('Activity'),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<NavigationDrawer>(find.byType(NavigationDrawer)).selectedIndex,
      0,
    );

    // Selecting active destination simply closes drawer
    await _selectDrawerItem(tester, 'Dashboard');
    expect(find.byType(NavigationDrawer), findsNothing);
    expect(find.text('Dashboard'), findsOneWidget);

    // Walk directly across all top-level destinations
    final hops = <({String label, String appBarTitle, int index})>[
      (label: 'My Groups', appBarTitle: 'My Groups', index: 1),
      (label: 'Join Group', appBarTitle: 'Join Group', index: 2),
      (label: 'Activity', appBarTitle: 'Activity', index: 3),
      (label: 'Settle Up', appBarTitle: 'Settle Up', index: 4),
      (label: 'Notifications', appBarTitle: 'Notifications', index: 5),
      (label: 'Reports', appBarTitle: 'Reports & Analytics', index: 6),
      (label: 'Converter', appBarTitle: 'Currency Converter', index: 7),
      (label: 'My Profile', appBarTitle: 'Profile', index: 8),
      (label: 'Settings', appBarTitle: 'Settings', index: 9),
      (label: 'About SplitMate', appBarTitle: 'About SplitMate', index: 10),
    ];

    for (final hop in hops) {
      await _openDrawer(tester);
      await _selectDrawerItem(tester, hop.label);
      expect(find.byType(NavigationDrawer), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text(hop.appBarTitle),
        ),
        findsOneWidget,
      );

      // Selected index matches active destination
      await _openDrawer(tester);
      expect(
        tester
            .widget<NavigationDrawer>(find.byType(NavigationDrawer))
            .selectedIndex,
        hop.index,
      );
      Navigator.of(tester.element(find.byType(NavigationDrawer))).pop();
      await tester.pumpAndSettle();
    }

    // Back / maybePop from About SplitMate returns straight to Dashboard (no deep stack)
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Dashboard'),
      ),
      findsOneWidget,
    );
    expect(navigator.canPop(), isFalse);
  });

  testWidgets('Group Details section navigation preserves group context and Back returns cleanly', (
    tester,
  ) async {
    final themeController = ThemeController(ThemeMode.light, settingsService);
    addTearDown(themeController.dispose);

    await tester.pumpWidget(buildApp(themeController));
    await tester.pumpAndSettle();

    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'My Groups');
    await tester.tap(find.text('Murree Weekend Trip'));
    await tester.pumpAndSettle();

    // Real Activity chip is now present in Group Details
    expect(find.widgetWithText(ChoiceChip, 'Activity'), findsOneWidget);
    // Group ID is selectable
    expect(find.widgetWithText(SelectableText, 'grp-trip-1'), findsOneWidget);

    // Expenses chip -> Expense History -> Back
    await tester.tap(find.widgetWithText(ActionChip, 'Expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Expense History'), findsOneWidget);
    expect(find.text('Hotel Booking'), findsOneWidget);

    // Tap into Expense Details to verify SelectableText Expense ID
    await tester.tap(find.text('Hotel Booking'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SelectableText, 'exp-hotel-99'), findsOneWidget);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pop();
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Group Details'), findsOneWidget);

    // Balances chip -> Group Balances -> Back
    await tester.tap(find.widgetWithText(ActionChip, 'Balances'));
    await tester.pumpAndSettle();
    expect(find.text('Balances'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Group Details'), findsOneWidget);

    // Settlements chip -> Settlement History -> Back
    await tester.tap(find.widgetWithText(ActionChip, 'Settlements'));
    await tester.pumpAndSettle();
    expect(find.text('Settlements & Requests'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Group Details'), findsOneWidget);

    // Settle Up chip -> Settlement Assistant (child mode) -> Back
    await tester.tap(find.widgetWithText(ActionChip, 'Settle Up'));
    await tester.pumpAndSettle();
    expect(find.text('Settle Up'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Group Details'), findsOneWidget);

    // Members chip scrolls to Members section safely
    await tester.tap(find.widgetWithText(ActionChip, 'Members'));
    await tester.pumpAndSettle();
    expect(find.text('Members'), findsWidgets);
  });

  testWidgets('drawer Logout asks confirmation, Cancel keeps session, Confirm signs out to AuthGate', (
    tester,
  ) async {
    final themeController = ThemeController(ThemeMode.light, settingsService);
    addTearDown(themeController.dispose);

    await tester.pumpWidget(buildApp(themeController));
    await tester.pumpAndSettle();

    // Navigate to Settings first so we verify logout clears protected stack
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'Settings');
    expect(find.text('Settings'), findsOneWidget);

    // Open drawer and tap Logout -> Cancel
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'Logout');
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(authService.signOutCalls, 0);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Settings'),
      ),
      findsOneWidget,
    );

    // Confirm Logout
    await _selectDrawerItem(tester, 'Logout');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Logout'),
      ),
    );
    await tester.pumpAndSettle();

    expect(authService.signOutCalls, 1);
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(navigator.canPop(), isFalse);
  });

  testWidgets('drawer renders cleanly with zero overflows in light/dark at 320x640 and 360x800', (
    tester,
  ) async {
    for (final size in [const Size(320, 640), const Size(360, 800)]) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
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

        await _openDrawer(tester);
        expect(
          tester.takeException(),
          isNull,
          reason: 'Drawer overflowed at $size in $mode',
        );

        await _selectDrawerItem(tester, 'About SplitMate');
        expect(
          tester.takeException(),
          isNull,
          reason: 'AboutScreen overflowed at $size in $mode',
        );
      }
    }
  });

  testWidgets('Profile and Currency Converter expose SelectableText for copyable info', (
    tester,
  ) async {
    final themeController = ThemeController(ThemeMode.light, settingsService);
    addTearDown(themeController.dispose);

    await tester.pumpWidget(buildApp(themeController));
    await tester.pumpAndSettle();

    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'My Profile');
    expect(
      find.widgetWithText(SelectableText, 'ali@example.com'),
      findsOneWidget,
    );
    expect(find.widgetWithText(SelectableText, 'ali'), findsOneWidget);

    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'Converter');
    final convertBtn = find.text('Convert');
    await tester.ensureVisible(convertBtn);
    await tester.tap(convertBtn);
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
  });

  void expectTopLevelLayout(
    WidgetTester tester,
    String screenLabel,
    String title,
  ) {
    final backBtn = find.byTooltip('Back');
    final menuBtn = find.byTooltip('Open navigation menu');
    final titleFinder = find.descendant(
      of: find.byType(AppBar),
      matching: find.text(title),
    );
    expect(
      backBtn,
      findsNothing,
      reason: 'Top-level screen $screenLabel must NOT show a Back arrow',
    );
    expect(
      menuBtn,
      findsOneWidget,
      reason: 'Missing Hamburger menu on $screenLabel',
    );
    expect(titleFinder, findsOneWidget);
    final menuX = tester.getCenter(menuBtn).dx;
    final titleX = tester.getCenter(titleFinder).dx;
    expect(
      menuX < titleX,
      isTrue,
      reason: 'Expected Menu on LEFT of title on top-level $screenLabel',
    );
  }

  void expectChildLayout(
    WidgetTester tester,
    String screenLabel,
    String title,
  ) {
    final backBtn = find.byTooltip('Back');
    final menuBtn = find.byTooltip('Open navigation menu');
    final titleFinder = find.descendant(
      of: find.byType(AppBar),
      matching: find.text(title),
    );
    expect(
      backBtn,
      findsOneWidget,
      reason: 'Missing Back arrow on child $screenLabel',
    );
    expect(
      menuBtn,
      findsOneWidget,
      reason: 'Missing Hamburger menu on child $screenLabel',
    );
    expect(titleFinder, findsOneWidget);
    final backX = tester.getCenter(backBtn).dx;
    final titleX = tester.getCenter(titleFinder).dx;
    final menuX = tester.getCenter(menuBtn).dx;
    expect(
      backX < titleX && titleX < menuX,
      isTrue,
      reason:
          'Expected [Back] [Title] [Menu] order on child $screenLabel',
    );
  }

  testWidgets('all top-level screens use [Menu] [Title] with no Back arrow; all child screens use [Back] [Title] [Menu]', (
    tester,
  ) async {
    final themeController = ThemeController(ThemeMode.light, settingsService);
    addTearDown(themeController.dispose);

    await tester.pumpWidget(buildApp(themeController));
    await tester.pumpAndSettle();

    // Root Dashboard: Menu on LEFT, Title beside it, NO Back arrow
    expectTopLevelLayout(tester, 'Dashboard', 'Dashboard');

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final topLevelRoutes = <({String route, String title})>[
      (route: AppRoutes.groups, title: 'My Groups'),
      (route: AppRoutes.joinGroup, title: 'Join Group'),
      (route: AppRoutes.activity, title: 'Activity'),
      (route: AppRoutes.settlementAssistant, title: 'Settle Up'),
      (route: AppRoutes.notifications, title: 'Notifications'),
      (route: AppRoutes.reports, title: 'Reports & Analytics'),
      (route: AppRoutes.currencyConverter, title: 'Currency Converter'),
      (route: AppRoutes.profile, title: 'Profile'),
      (route: AppRoutes.settings, title: 'Settings'),
      (route: AppRoutes.about, title: 'About SplitMate'),
    ];
    for (final entry in topLevelRoutes) {
      navigator.pushNamed(entry.route);
      await tester.pumpAndSettle();
      expectTopLevelLayout(tester, entry.route, entry.title);
      expect(tester.takeException(), isNull, reason: 'Exception on ${entry.route}');
      await _openDrawer(tester);
      await _selectDrawerItem(tester, 'Dashboard');
    }

    final childRoutes = <({String route, Object? args, String title})>[
      (route: AppRoutes.createGroup, args: null, title: 'Create Group'),
      (route: AppRoutes.groupDetails, args: sampleGroup, title: 'Group Details'),
      (route: AppRoutes.editGroup, args: sampleGroup, title: 'Edit Group'),
      (route: AppRoutes.expenseHistory, args: sampleGroup, title: 'Expense History'),
      (
        route: AppRoutes.addExpense,
        args: AddExpenseArgs(group: sampleGroup),
        title: 'Add Expense',
      ),
      (
        route: AppRoutes.expenseDetails,
        args: ExpenseDetailsArgs(
          group: sampleGroup,
          expenseId: sampleExpense.id,
          initialExpense: sampleExpense,
        ),
        title: 'Expense Details',
      ),
      (route: AppRoutes.groupBalances, args: sampleGroup, title: 'Balances'),
      (
        route: AppRoutes.settlementHistory,
        args: sampleGroup,
        title: 'Settlements & Requests',
      ),
      (
        route: AppRoutes.recordSettlement,
        args: sampleGroup,
        title: 'Record Settlement',
      ),
      (route: AppRoutes.editProfile, args: 'Ali Khan', title: 'Edit Profile'),
      (route: AppRoutes.changePassword, args: null, title: 'Change Password'),
      (route: AppRoutes.changeEmail, args: null, title: 'Change Email'),
    ];

    for (final entry in childRoutes) {
      navigator.pushNamed(entry.route, arguments: entry.args);
      await tester.pumpAndSettle();
      expectChildLayout(tester, entry.route, entry.title);
      expect(tester.takeException(), isNull, reason: 'Exception on ${entry.route}');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Back arrow returns to actual previous screen and Dashboard has no Back arrow with safe system Back', (
    tester,
  ) async {
    final themeController = ThemeController(ThemeMode.light, settingsService);
    addTearDown(themeController.dispose);

    await tester.pumpWidget(buildApp(themeController));
    await tester.pumpAndSettle();

    // Dashboard has NO Back arrow and system Back stays safely on Dashboard
    expect(find.byTooltip('Back'), findsNothing);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Dashboard')),
      findsOneWidget,
    );

    // Dashboard -> My Groups -> Create Group -> Back -> My Groups
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'My Groups');
    await tester.tap(find.byTooltip('Create Group'));
    await tester.pumpAndSettle();
    expect(find.text('Create Group'), findsWidgets);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('My Groups')),
      findsOneWidget,
    );

    // My Groups -> Group Details -> Add Expense -> Back -> Group Details
    await tester.tap(find.text('Murree Weekend Trip'));
    await tester.pumpAndSettle();
    final addExpenseBtn = find.text('Add Expense');
    await tester.ensureVisible(addExpenseBtn);
    await tester.tap(addExpenseBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Group Details')),
      findsOneWidget,
    );

    // Group Details -> Back -> My Groups
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('My Groups')),
      findsOneWidget,
    );

    // Profile -> Edit Profile -> Back -> Profile
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'My Profile');
    await tester.tap(find.text('Edit Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Profile')),
      findsOneWidget,
    );
  });

  testWidgets('drawer opens from child screens and navigates directly without duplicating routes', (
    tester,
  ) async {
    final themeController = ThemeController(ThemeMode.light, settingsService);
    addTearDown(themeController.dispose);

    await tester.pumpWidget(buildApp(themeController));
    await tester.pumpAndSettle();

    // Dashboard -> My Groups -> Group Details
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'My Groups');
    await tester.tap(find.text('Murree Weekend Trip'));
    await tester.pumpAndSettle();

    // From child Group Details, open drawer and jump directly to parent My Groups
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'My Groups');
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('My Groups')),
      findsOneWidget,
    );

    // System Back from top-level My Groups returns straight to Dashboard
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Dashboard')),
      findsOneWidget,
    );

    // Deep child: Settings -> Change Password -> Drawer -> Dashboard
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'Settings');
    await tester.tap(find.text('Change Password'));
    await tester.pumpAndSettle();
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'Dashboard');
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Dashboard')),
      findsOneWidget,
    );
    expect(navigator.canPop(), isFalse);
  });

  testWidgets('long AppBar titles do not overflow at 320x640 in light and dark mode', (
    tester,
  ) async {
    const longTitle = 'Very Long Group Settlements & Analytics Screen Title';
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          themeMode: mode,
          theme: ThemeData.light(useMaterial3: true),
          darkTheme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            appBar: CommonAppBar(
              title: longTitle,
              showBackButton: true,
              showDrawerButton: true,
              onToggleTheme: () {},
            ),
            endDrawer: AppNavigationDrawer(
              currentDestination: AppDrawerDestination.reports,
              isChildScreen: true,
              authService: authService,
              firestoreService: firestoreService,
            ),
            body: const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expectChildLayout(tester, 'LongTitleAppBar ($mode)', longTitle);
      expect(tester.takeException(), isNull);
    }
  });
}
