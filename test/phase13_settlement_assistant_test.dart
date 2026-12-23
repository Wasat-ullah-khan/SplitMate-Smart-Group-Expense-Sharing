import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/group_activity.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/settlement_request.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/services/activity_service.dart';
import 'package:splitmate/services/auth_service.dart';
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

class _LiveGroupService extends GroupService {
  final List<Group> groups = [];
  bool failNextWatch = false;
  int watchCalls = 0;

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
  Stream<List<Group>> watchUserGroups() {
    watchCalls++;
    if (failNextWatch) {
      failNextWatch = false;
      return Stream.error(
        const GroupServiceException('Network error loading groups.'),
      );
    }
    return Stream.value(List<Group>.from(groups));
  }
}

class _LiveExpenseService extends ExpenseService {
  final Map<String, List<Expense>> byGroup = {};
  final Map<String, StreamController<List<Expense>>> _controllers = {};

  StreamController<List<Expense>> _controllerFor(String groupId) =>
      _controllers.putIfAbsent(
        groupId,
        () => StreamController<List<Expense>>.broadcast(),
      );

  void emitExpenses(String groupId, List<Expense> expenses) {
    byGroup[groupId] = List<Expense>.from(expenses);
    _controllerFor(groupId).add(List<Expense>.from(expenses));
  }

  @override
  Future<List<Expense>> getGroupExpenses(String groupId) async =>
      List<Expense>.from(byGroup[groupId] ?? const []);

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) {
    final live = _controllerFor(groupId);
    late final StreamController<List<Expense>> out;
    StreamSubscription<List<Expense>>? sub;
    out = StreamController<List<Expense>>(
      onListen: () {
        out.add(List<Expense>.from(byGroup[groupId] ?? const []));
        sub = live.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  void dispose() {
    for (final c in _controllers.values) {
      c.close();
    }
    _controllers.clear();
  }
}

class _LiveSettlementService extends SettlementService {
  final Map<String, List<Settlement>> byGroup = {};
  final Map<String, List<SettlementRequest>> requestsByGroup = {};
  final Map<String, StreamController<List<Settlement>>> _controllers = {};
  final List<Settlement> recordedDirect = [];
  final List<SettlementRequest> submittedRequests = [];

  StreamController<List<Settlement>> _controllerFor(String groupId) =>
      _controllers.putIfAbsent(
        groupId,
        () => StreamController<List<Settlement>>.broadcast(),
      );

  void emitSettlements(String groupId, List<Settlement> settlements) {
    byGroup[groupId] = List<Settlement>.from(settlements);
    _controllerFor(groupId).add(List<Settlement>.from(settlements));
  }

  @override
  Stream<List<Settlement>> watchGroupSettlements(String groupId) {
    final live = _controllerFor(groupId);
    late final StreamController<List<Settlement>> out;
    StreamSubscription<List<Settlement>>? sub;
    out = StreamController<List<Settlement>>(
      onListen: () {
        out.add(List<Settlement>.from(byGroup[groupId] ?? const []));
        sub = live.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Stream<List<SettlementRequest>> watchGroupSettlementRequests(String groupId) =>
      Stream.value(
        List<SettlementRequest>.from(requestsByGroup[groupId] ?? const []),
      );

  @override
  Future<Settlement> recordSettlementAsAdmin({
    required String groupId,
    required String paidBy,
    required String receivedBy,
    required double amount,
    String? note,
    int maxRevisionRetries = 2,
  }) async {
    final settlement = Settlement(
      id: 'set-direct-${recordedDirect.length + 1}',
      groupId: groupId,
      paidBy: paidBy,
      receivedBy: receivedBy,
      amount: roundAmount(amount),
      currencyCode: 'PKR',
      note: (note ?? '').trim(),
      status: SettlementStatus.approved,
      source: SettlementSource.adminDirect,
      createdBy: 'ali',
      createdAt: DateTime(2026, 12, 23),
    );
    recordedDirect.add(settlement);
    final updated = [...(byGroup[groupId] ?? const <Settlement>[]), settlement];
    emitSettlements(groupId, updated);
    return settlement;
  }

  @override
  Future<SettlementRequest> submitSettlementRequest({
    required String groupId,
    required String paidBy,
    required String receivedBy,
    required double amount,
    String? note,
  }) async {
    final req = SettlementRequest(
      id: 'req-${submittedRequests.length + 1}',
      groupId: groupId,
      paidBy: paidBy,
      receivedBy: receivedBy,
      amount: roundAmount(amount),
      currencyCode: 'PKR',
      note: (note ?? '').trim(),
      status: SettlementRequestStatus.pending,
      requestedBy: 'ahmed',
      requestedAt: DateTime(2026, 12, 23),
    );
    submittedRequests.add(req);
    return req;
  }

  void dispose() {
    for (final c in _controllers.values) {
      c.close();
    }
    _controllers.clear();
  }
}

class _FakeActivityService extends ActivityService {
  @override
  Stream<List<GroupActivity>> watchGroupActivities(
    String groupId, {
    int limit = ActivityService.defaultPageSize,
  }) =>
      Stream.value(const []);
}

Future<void> _openDrawer(WidgetTester tester) async {
  final menuBtn = find.byTooltip('Open navigation menu');
  await tester.tap(menuBtn);
  await tester.pumpAndSettle();
}

Future<void> _selectDrawerItem(WidgetTester tester, String label) async {
  final finder = find.descendant(
    of: find.byType(NavigationDrawer),
    matching: find.text(label),
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late _LiveGroupService groupService;
  late _LiveExpenseService expenseService;
  late _LiveSettlementService settlementService;
  late _FakeActivityService activityService;
  late SettingsService settingsService;

  late Group pkrGroup;
  late Group usdGroup;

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
        createdAt: DateTime(2026, 1, 11),
      )
      ..profiles['bilal'] = UserProfile(
        uid: 'bilal',
        displayName: 'Bilal Shah',
        email: 'bilal@example.com',
        createdAt: DateTime(2026, 1, 12),
      );

    pkrGroup = Group(
      id: 'grp-pkr',
      name: 'Lahore Trip',
      description: 'Trip expenses',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed', 'bilal'],
      createdAt: DateTime(2026, 12, 1),
    );
    usdGroup = Group(
      id: 'grp-usd',
      name: 'Cloud Hosting',
      description: 'Shared SaaS',
      currencyCode: 'USD',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 2),
    );

    groupService = _LiveGroupService();
    expenseService = _LiveExpenseService();
    settlementService = _LiveSettlementService();
    activityService = _FakeActivityService();
    settingsService = SettingsService();
  });

  tearDown(() {
    authService.dispose();
    expenseService.dispose();
    settlementService.dispose();
  });

  Widget buildApp({ThemeMode mode = ThemeMode.light}) {
    final controller = ThemeController(mode, settingsService);
    addTearDown(controller.dispose);
    return SplitMateApp(
      themeController: controller,
      settingsService: settingsService,
      authService: authService,
      firestoreService: firestoreService,
      groupService: groupService,
      expenseService: expenseService,
      settlementService: settlementService,
      activityService: activityService,
    );
  }

  Future<void> openSettleUpFromDrawer(WidgetTester tester) async {
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'Settle Up');
  }

  testWidgets('displays positive/negative member balances, legend, and multiple suggested payments', (
    tester,
  ) async {
    groupService.groups.add(pkrGroup);
    expenseService.byGroup[pkrGroup.id] = [
      Expense(
        id: 'exp-1',
        groupId: pkrGroup.id,
        title: 'Dinner',
        amount: 900,
        currencyCode: 'PKR',
        category: 'Food',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed', 'bilal'],
        splits: const {'ali': 400, 'ahmed': 300, 'bilal': 200},
        splitType: ExpenseSplitType.custom,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 10),
      ),
    ];

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openSettleUpFromDrawer(tester);

    // Overview + balance legend
    expect(find.text('Settlement Overview'), findsOneWidget);
    expect(find.text('Positive (+) means gets money back'), findsOneWidget);
    expect(find.text('Negative (-) means owes money'), findsOneWidget);
    expect(find.text('Zero (0.00) means settled'), findsOneWidget);
    expect(find.text('PKR 500.00'), findsWidgets);
    expect(find.textContaining('2 suggested payments'), findsOneWidget);

    // Member net balances
    expect(find.text('+PKR 500.00'), findsOneWidget);
    expect(find.text('-PKR 300.00'), findsOneWidget);
    expect(find.text('-PKR 200.00'), findsOneWidget);
    expect(find.text('Gets back'), findsOneWidget);
    expect(find.text('Owes'), findsNWidgets(2));

    // Multiple suggested payments
    expect(find.text('Ahmed Raza pays Ali Khan'), findsOneWidget);
    expect(find.text('Bilal Shah pays Ali Khan'), findsOneWidget);
    expect(find.text('PKR 300.00'), findsOneWidget);
    expect(find.text('PKR 200.00'), findsOneWidget);

    // Top-level drawer screen has NO Back arrow
    expect(find.byTooltip('Back'), findsNothing);
    expect(find.byTooltip('Open navigation menu'), findsOneWidget);
  });

  testWidgets('keeps multiple currencies completely separate and never combines totals', (
    tester,
  ) async {
    groupService.groups.addAll([pkrGroup, usdGroup]);
    expenseService.byGroup[pkrGroup.id] = [
      Expense(
        id: 'exp-pkr',
        groupId: pkrGroup.id,
        title: 'Hotel',
        amount: 1000,
        currencyCode: 'PKR',
        category: 'Travel',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed'],
        splits: const {'ali': 500, 'ahmed': 500},
        splitType: ExpenseSplitType.equal,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 10),
      ),
    ];
    expenseService.byGroup[usdGroup.id] = [
      Expense(
        id: 'exp-usd',
        groupId: usdGroup.id,
        title: 'Server',
        amount: 40,
        currencyCode: 'USD',
        category: 'Bills',
        paidBy: 'ahmed',
        participantIds: const ['ali', 'ahmed'],
        splits: const {'ali': 20, 'ahmed': 20},
        splitType: ExpenseSplitType.equal,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 11),
      ),
    ];

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openSettleUpFromDrawer(tester);

    expect(find.text('PKR — Pakistani Rupee'), findsOneWidget);
    expect(find.text('USD — US Dollar'), findsOneWidget);
    expect(find.text('PKR 500.00'), findsWidgets);
    expect(find.text('USD 20.00'), findsWidgets);
    // Must never combine 500 + 20 = 520
    expect(find.textContaining('520'), findsNothing);
  });

  testWidgets('shows All settled state when group has no outstanding balances', (
    tester,
  ) async {
    groupService.groups.add(pkrGroup);
    expenseService.byGroup[pkrGroup.id] = [
      Expense(
        id: 'exp-1',
        groupId: pkrGroup.id,
        title: 'Lunch',
        amount: 600,
        currencyCode: 'PKR',
        category: 'Food',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed'],
        splits: const {'ali': 300, 'ahmed': 300},
        splitType: ExpenseSplitType.equal,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 10),
      ),
    ];
    settlementService.byGroup[pkrGroup.id] = [
      Settlement(
        id: 'set-1',
        groupId: pkrGroup.id,
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 300,
        currencyCode: 'PKR',
        status: SettlementStatus.approved,
        source: SettlementSource.adminDirect,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 12),
      ),
    ];

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openSettleUpFromDrawer(tester);

    expect(
      find.text('All settled! No payments are needed in this group.'),
      findsOneWidget,
    );
    expect(find.text('Record Payment'), findsNothing);
    expect(find.text('Request Settlement'), findsNothing);
    expect(find.text('Settled'), findsNWidgets(3));
  });

  testWidgets('updates suggestions live when expenses or approved settlements change', (
    tester,
  ) async {
    groupService.groups.add(pkrGroup);
    expenseService.byGroup[pkrGroup.id] = [
      Expense(
        id: 'exp-1',
        groupId: pkrGroup.id,
        title: 'Snacks',
        amount: 400,
        currencyCode: 'PKR',
        category: 'Food',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed'],
        splits: const {'ali': 200, 'ahmed': 200},
        splitType: ExpenseSplitType.equal,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 10),
      ),
    ];

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openSettleUpFromDrawer(tester);

    expect(find.text('PKR 200.00'), findsWidgets);

    // Emit new expense live
    expenseService.emitExpenses(pkrGroup.id, [
      ...expenseService.byGroup[pkrGroup.id]!,
      Expense(
        id: 'exp-2',
        groupId: pkrGroup.id,
        title: 'Taxi',
        amount: 600,
        currencyCode: 'PKR',
        category: 'Transport',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed'],
        splits: const {'ali': 300, 'ahmed': 300},
        splitType: ExpenseSplitType.equal,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 11),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('PKR 500.00'), findsWidgets);

    // Emit approved settlement live
    settlementService.emitSettlements(pkrGroup.id, [
      Settlement(
        id: 'set-live-1',
        groupId: pkrGroup.id,
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 200,
        currencyCode: 'PKR',
        status: SettlementStatus.approved,
        source: SettlementSource.adminDirect,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 13),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('PKR 300.00'), findsWidgets);
  });

  testWidgets('guided button pre-fills RecordSettlementScreen and admin records directly without creating a request', (
    tester,
  ) async {
    groupService.groups.add(pkrGroup);
    expenseService.byGroup[pkrGroup.id] = [
      Expense(
        id: 'exp-1',
        groupId: pkrGroup.id,
        title: 'Tickets',
        amount: 900,
        currencyCode: 'PKR',
        category: 'Travel',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed', 'bilal'],
        splits: const {'ali': 400, 'ahmed': 300, 'bilal': 200},
        splitType: ExpenseSplitType.custom,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 10),
      ),
    ];

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openSettleUpFromDrawer(tester);

    expect(find.text('Record Payment'), findsNWidgets(2));
    // Tap the second suggestion (Bilal -> Ali, PKR 200.00) to prove pre-fill
    // overrides the default first-debtor (Ahmed) selection.
    final recordButtons = find.widgetWithText(ElevatedButton, 'Record Payment');
    await tester.ensureVisible(recordButtons.at(1));
    await tester.tap(recordButtons.at(1));
    await tester.pumpAndSettle();

    // Pre-filled values in RecordSettlementScreen
    expect(find.text('Record Settlement'), findsWidgets);
    expect(find.byKey(const ValueKey('paidBy_bilal')), findsOneWidget);
    expect(find.byKey(const ValueKey('receivedBy_ali')), findsOneWidget);
    final amountField = tester.widget<TextFormField>(
      find.widgetWithText(TextFormField, '200.00'),
    );
    expect(amountField.controller?.text, '200.00');

    // Confirming records directly (no pending request created)
    final saveBtn = find.widgetWithText(ElevatedButton, 'Record Settlement');
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Record'),
      ),
    );
    await tester.pumpAndSettle();

    expect(settlementService.recordedDirect, hasLength(1));
    expect(settlementService.recordedDirect.first.paidBy, 'bilal');
    expect(settlementService.recordedDirect.first.receivedBy, 'ali');
    expect(settlementService.recordedDirect.first.amount, 200.0);
    expect(settlementService.submittedRequests, isEmpty);
  });

  testWidgets('regular member sees Request Settlement and submits a pending request instead of recording directly', (
    tester,
  ) async {
    authService.setUser(
      _TestUser(
        uid: 'ahmed',
        email: 'ahmed@example.com',
        displayName: 'Ahmed Raza',
      ),
    );
    groupService.groups.add(pkrGroup);
    expenseService.byGroup[pkrGroup.id] = [
      Expense(
        id: 'exp-1',
        groupId: pkrGroup.id,
        title: 'Groceries',
        amount: 600,
        currencyCode: 'PKR',
        category: 'Groceries',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed'],
        splits: const {'ali': 300, 'ahmed': 300},
        splitType: ExpenseSplitType.equal,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 10),
      ),
    ];

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openSettleUpFromDrawer(tester);

    expect(find.text('Record Payment'), findsNothing);
    expect(find.text('Request Settlement'), findsOneWidget);
    expect(find.text('Sends request for admin approval'), findsOneWidget);

    await tester.ensureVisible(find.text('Request Settlement'));
    await tester.tap(find.text('Request Settlement'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('paidBy_ahmed')), findsOneWidget);
    expect(find.byKey(const ValueKey('receivedBy_ali')), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '300.00'), findsOneWidget);

    final submitBtn =
        find.widgetWithText(ElevatedButton, 'Submit Settlement Request');
    await tester.ensureVisible(submitBtn);
    await tester.tap(submitBtn);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Submit'),
      ),
    );
    await tester.pumpAndSettle();

    expect(settlementService.submittedRequests, hasLength(1));
    expect(settlementService.submittedRequests.first.paidBy, 'ahmed');
    expect(settlementService.submittedRequests.first.receivedBy, 'ali');
    expect(settlementService.submittedRequests.first.amount, 300.0);
    expect(settlementService.recordedDirect, isEmpty);
  });

  testWidgets('Group Details Settle Up chip opens child screen scoped to that group with Back arrow', (
    tester,
  ) async {
    groupService.groups.addAll([pkrGroup, usdGroup]);
    expenseService.byGroup[pkrGroup.id] = const [];
    expenseService.byGroup[usdGroup.id] = const [];

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'My Groups');
    await tester.tap(find.text('Lahore Trip'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ActionChip, 'Settle Up'));
    await tester.pumpAndSettle();

    // Child mode shows both Back arrow and Hamburger menu
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Open navigation menu'), findsOneWidget);
    expect(find.text('Lahore Trip'), findsWidgets);

    // Back returns to Group Details
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Group Details'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows empty state with Create Group button and error state with Retry', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    groupService.failNextWatch = true;
    await openSettleUpFromDrawer(tester);

    expect(find.text('Network error loading groups.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('No Groups Yet'), findsOneWidget);
    expect(find.text('Create Group'), findsOneWidget);
  });

  testWidgets('renders cleanly with zero overflow in light/dark themes at 320x640 and 360x800', (
    tester,
  ) async {
    groupService.groups.addAll([pkrGroup, usdGroup]);
    expenseService.byGroup[pkrGroup.id] = [
      Expense(
        id: 'exp-1',
        groupId: pkrGroup.id,
        title: 'Dinner',
        amount: 900,
        currencyCode: 'PKR',
        category: 'Food',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed', 'bilal'],
        splits: const {'ali': 400, 'ahmed': 300, 'bilal': 200},
        splitType: ExpenseSplitType.custom,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 10),
      ),
    ];
    expenseService.byGroup[usdGroup.id] = const [];

    for (final size in [const Size(320, 640), const Size(360, 800)]) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildApp(mode: mode));
        await tester.pumpAndSettle();
        await openSettleUpFromDrawer(tester);

        expect(
          tester.takeException(),
          isNull,
          reason: 'SettlementAssistantScreen overflowed at $size in $mode',
        );
      }
    }
  });
}
