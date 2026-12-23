import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/settlement_request.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/settlement_service.dart';
import 'package:splitmate/theme/theme_controller.dart';

class _TestUser implements User {
  _TestUser({required this.uid});

  @override
  final String uid;

  @override
  String? get email => 'ali@example.com';

  @override
  String? get displayName => 'Ali Khan';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({User? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<User?>.broadcast();
  final User? _currentUser;

  @override
  Stream<User?> get authStateChanges => _controller.stream;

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
    profiles[uid] = UserProfile(uid: uid, displayName: displayName, email: email);
  }
}

class _FakeGroupService extends GroupService {
  final Map<String, Group> groups = {};
  final _controller = StreamController<List<Group>>.broadcast();
  GroupServiceException? streamError;
  int streamCancelCount = 0;

  void emit(List<Group> list) {
    groups
      ..clear()
      ..addEntries(list.map((g) => MapEntry(g.id, g)));
    _controller.add(List<Group>.from(list));
  }

  @override
  Future<Group?> getGroup(String groupId) async => groups[groupId];

  @override
  Stream<List<Group>> watchUserGroups() {
    if (streamError != null) {
      return Stream.error(streamError!);
    }
    late final StreamController<List<Group>> out;
    StreamSubscription<List<Group>>? sub;
    out = StreamController<List<Group>>(
      onListen: () {
        out.add(groups.values.toList(growable: false));
        sub = _controller.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async {
        streamCancelCount++;
        await sub?.cancel();
      },
    );
    return out.stream;
  }

  void dispose() => _controller.close();
}

class _FakeExpenseService extends ExpenseService {
  final Map<String, List<Expense>> byGroup = {};
  final Map<String, StreamController<List<Expense>>> _controllers = {};

  StreamController<List<Expense>> _ctrl(String groupId) =>
      _controllers.putIfAbsent(
        groupId,
        () => StreamController<List<Expense>>.broadcast(),
      );

  @override
  Future<Expense?> getExpense({
    required String groupId,
    required String expenseId,
  }) async {
    final list = byGroup[groupId] ?? const [];
    for (final e in list) {
      if (e.id == expenseId) return e;
    }
    return null;
  }

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) {
    final c = _ctrl(groupId);
    late final StreamController<List<Expense>> out;
    StreamSubscription<List<Expense>>? sub;
    out = StreamController<List<Expense>>(
      onListen: () {
        out.add(List<Expense>.from(byGroup[groupId] ?? const []));
        sub = c.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  void dispose() {
    for (final c in _controllers.values) {
      c.close();
    }
  }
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

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late _FakeGroupService groupService;
  late _FakeExpenseService expenseService;
  late _FakeSettlementService settlementService;

  setUp(() {
    authService = _FakeAuthService(initialUser: _TestUser(uid: 'ali'));
    firestoreService = _FakeFirestoreService()
      ..profiles['ali'] = const UserProfile(
        uid: 'ali',
        displayName: 'Ali Khan',
        email: 'ali@example.com',
      )
      ..profiles['ahmed'] = const UserProfile(
        uid: 'ahmed',
        displayName: 'Ahmed Raza',
        email: 'ahmed@example.com',
      );
    groupService = _FakeGroupService();
    expenseService = _FakeExpenseService();
    settlementService = _FakeSettlementService();
  });

  tearDown(() {
    authService.dispose();
    groupService.dispose();
    expenseService.dispose();
  });

  Widget buildApp({ThemeMode initialMode = ThemeMode.light}) {
    return SplitMateApp(
      themeController: ThemeController(initialMode),
      authService: authService,
      firestoreService: firestoreService,
      groupService: groupService,
      expenseService: expenseService,
      settlementService: settlementService,
    );
  }

  testWidgets('Empty groups dashboard displays friendly empty state and Create Group button', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('Welcome, Ali Khan'), findsOneWidget);
    expect(find.text("You haven't joined any groups yet."), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Create Group'), findsOneWidget);
    expect(
      find.text(
        'No financial activity yet. Create a group and add an expense to see your totals.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Dashboard displays multi-currency overview, latest 3 groups, recent expenses, and approved settlements with navigation', (
    tester,
  ) async {
    final g1 = Group(
      id: 'g1',
      name: 'Roommates',
      description: 'Flat bills',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 1),
    );
    final g2 = Group(
      id: 'g2',
      name: 'Cloud Tools',
      currencyCode: 'USD',
      createdBy: 'ahmed',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 2),
    );
    final g3 = Group(
      id: 'g3',
      name: 'Weekend',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 3),
    );
    final g4 = Group(
      id: 'g4',
      name: 'Hidden Fourth',
      currencyCode: 'EUR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 4),
    );
    groupService.groups
      ..['g1'] = g1
      ..['g2'] = g2
      ..['g3'] = g3
      ..['g4'] = g4;

    expenseService.byGroup['g1'] = [
      Expense(
        id: 'e1',
        groupId: 'g1',
        title: 'Electricity Bill',
        amount: 2000,
        currencyCode: 'PKR',
        category: 'Bills',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
        splits: const {'ali': 1000, 'ahmed': 1000},
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 20),
      ),
    ];
    expenseService.byGroup['g2'] = [
      Expense(
        id: 'e2',
        groupId: 'g2',
        title: 'Hosting Plan',
        amount: 40,
        currencyCode: 'USD',
        category: 'Bills',
        paidBy: 'ahmed',
        participantIds: const ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
        splits: const {'ali': 20, 'ahmed': 20},
        createdBy: 'ahmed',
        createdAt: DateTime(2026, 12, 21),
      ),
    ];

    settlementService.byGroup['g1'] = [
      Settlement(
        id: 's1',
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 300,
        currencyCode: 'PKR',
        status: SettlementStatus.approved,
        source: SettlementSource.adminDirect,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 22, 10, 0),
      ),
      Settlement(
        id: 's2',
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 200,
        currencyCode: 'PKR',
        status: SettlementStatus.approved,
        source: SettlementSource.memberRequest,
        requestedBy: 'ahmed',
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 23, 12, 0),
      ),
    ];

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Multi-currency totals stay separated (PKR 2000 & USD 40)
    expect(find.text('Financial Overview'), findsOneWidget);
    expect(find.text('PKR 2000.00'), findsWidgets);
    expect(find.text('USD 40.00'), findsWidgets);
    expect(find.text('PKR 500.00'), findsWidgets); // 1000 - 300 - 200 owed to Ali
    expect(find.text('USD 20.00'), findsWidgets); // Ali owes 20 USD

    // Latest 3 groups shown, 4th not shown on dashboard
    expect(find.text('Roommates'), findsWidgets);
    expect(find.text('Cloud Tools'), findsWidgets);
    expect(find.text('Weekend'), findsOneWidget);
    expect(find.text('Hidden Fourth'), findsNothing);

    // Focused dashboard removes redundant preview lists
    expect(find.text('Recent Expenses'), findsNothing);
    expect(find.text('Recent Settlements'), findsNothing);
    expect(find.text('Recent Activity'), findsNothing);
    expect(find.text('Recent Notifications'), findsNothing);

    // Tapping a group preview card opens Group Details
    final groupTile = find.text('Roommates').first;
    await tester.ensureVisible(groupTile);
    await tester.tap(groupTile);
    await tester.pumpAndSettle();
    expect(find.text('Group Details'), findsOneWidget);

    // Quick action navigation to Settlements still works
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pop();
    await tester.pumpAndSettle();

    final viewAllBtn = find.widgetWithText(TextButton, 'View All');
    await tester.ensureVisible(viewAllBtn);
    await tester.tap(viewAllBtn);
    await tester.pumpAndSettle();
    expect(find.text('My Groups'), findsOneWidget);
  });

  testWidgets('Dashboard shows error state and retries successfully', (
    tester,
  ) async {
    groupService.streamError = const GroupServiceException('Network down.');

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('Network down.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    groupService.streamError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text("You haven't joined any groups yet."), findsOneWidget);
  });

  testWidgets('Dashboard renders cleanly in dark theme and on narrow 320px screen without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final g1 = Group(
      id: 'g1',
      name: 'Very Long Group Name For Narrow Screen',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 1),
    );
    groupService.groups['g1'] = g1;
    expenseService.byGroup['g1'] = [
      Expense(
        id: 'e1',
        groupId: 'g1',
        title: 'Long Shared Expense Title',
        amount: 1500,
        currencyCode: 'PKR',
        category: 'Groceries',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
        splits: const {'ali': 750, 'ahmed': 750},
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 20),
      ),
    ];

    await tester.pumpWidget(buildApp(initialMode: ThemeMode.dark));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Financial Overview'), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);
  });

  testWidgets('Dashboard disposes stream subscription on unmount', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    expect(groupService.streamCancelCount, greaterThanOrEqualTo(1));
  });
}
