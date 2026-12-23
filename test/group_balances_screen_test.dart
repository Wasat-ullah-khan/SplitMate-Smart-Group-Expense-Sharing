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
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/settlement_service.dart';

class _TestUser implements User {
  _TestUser({required this.uid});

  @override
  final String uid;

  @override
  String? get email => 'ali@example.com';

  @override
  String? get displayName => 'Ali';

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
}

class _FakeGroupService extends GroupService {
  final Map<String, Group> groups = {};
  GroupServiceException? errorToThrow;

  @override
  Future<Group?> getGroup(String groupId) async {
    if (errorToThrow != null) throw errorToThrow!;
    return groups[groupId];
  }
}

class _FakeExpenseService extends ExpenseService {
  final Map<String, List<Expense>> _byGroup = {};
  final Map<String, StreamController<List<Expense>>> _controllers = {};
  ExpenseServiceException? streamError;

  StreamController<List<Expense>> _controllerFor(String groupId) {
    return _controllers.putIfAbsent(
      groupId,
      () => StreamController<List<Expense>>.broadcast(),
    );
  }

  void setExpenses(String groupId, List<Expense> expenses) {
    _byGroup[groupId] = List<Expense>.from(expenses);
    final controller = _controllers[groupId];
    if (controller != null && !controller.isClosed) {
      controller.add(List<Expense>.from(expenses));
    }
  }

  @override
  Future<List<Expense>> getGroupExpenses(String groupId) async =>
      List<Expense>.from(_byGroup[groupId] ?? const <Expense>[]);

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) {
    if (streamError != null) {
      return Stream.error(streamError!);
    }
    final controller = _controllerFor(groupId);
    late final StreamController<List<Expense>> output;
    StreamSubscription<List<Expense>>? subscription;
    output = StreamController<List<Expense>>(
      onListen: () {
        output.add(List<Expense>.from(_byGroup[groupId] ?? const <Expense>[]));
        subscription = controller.stream.listen(
          output.add,
          onError: output.addError,
        );
      },
      onCancel: () async {
        await subscription?.cancel();
      },
    );
    return output.stream;
  }

  void dispose() {
    for (final c in _controllers.values) {
      c.close();
    }
  }
}

class _FakeSettlementService extends SettlementService {
  @override
  Stream<List<Settlement>> watchGroupSettlements(String groupId) =>
      Stream.value(const <Settlement>[]);

  @override
  Stream<List<SettlementRequest>> watchGroupSettlementRequests(String groupId) =>
      Stream.value(const <SettlementRequest>[]);
}

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late _FakeGroupService groupService;
  late _FakeExpenseService expenseService;
  late Group group;

  setUp(() {
    authService = _FakeAuthService(initialUser: _TestUser(uid: 'u1'));
    firestoreService = _FakeFirestoreService()
      ..profiles['u1'] = const UserProfile(
        uid: 'u1',
        displayName: 'Ali',
        email: 'ali@example.com',
      )
      ..profiles['u2'] = const UserProfile(
        uid: 'u2',
        displayName: 'Ahmed',
        email: 'ahmed@example.com',
      )
      ..profiles['u3'] = const UserProfile(
        uid: 'u3',
        displayName: 'Bilal',
        email: 'bilal@example.com',
      );
    group = const Group(
      id: 'g1',
      name: 'Hunza Trip',
      currencyCode: 'PKR',
      createdBy: 'u1',
      memberIds: ['u1', 'u2', 'u3'],
    );
    groupService = _FakeGroupService()..groups['g1'] = group;
    expenseService = _FakeExpenseService();
  });

  tearDown(() {
    authService.dispose();
    expenseService.dispose();
  });

  Widget buildApp() {
    return SplitMateApp(
      authService: authService,
      firestoreService: firestoreService,
      groupService: groupService,
      expenseService: expenseService,
      settlementService: _FakeSettlementService(),
    );
  }

  testWidgets('Group details screen navigates to Balances with group ID', (
    tester,
  ) async {
    expenseService.setExpenses('g1', const []);

    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupDetails, arguments: group);
    await tester.pumpAndSettle();

    final viewBalancesBtn = find.text('View Balances');
    expect(viewBalancesBtn, findsOneWidget);
    await tester.ensureVisible(viewBalancesBtn);
    await tester.tap(viewBalancesBtn);
    await tester.pumpAndSettle();

    expect(find.text('Balances'), findsOneWidget);
    expect(find.text('Group Summary'), findsOneWidget);
    expect(find.text('Hunza Trip'), findsOneWidget);
  });

  testWidgets('Balance screen displays empty settled state when no expenses', (
    tester,
  ) async {
    expenseService.setExpenses('g1', const []);

    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupBalances, arguments: 'g1');
    await tester.pumpAndSettle();

    expect(find.text('Hunza Trip'), findsOneWidget);
    expect(find.text('PKR 0.00'), findsWidgets);
    expect(find.text('0 members'), findsOneWidget);
    expect(
      find.text('There are no outstanding balances yet.'),
      findsOneWidget,
    );
    expect(find.text('Ali'), findsOneWidget);
    expect(find.text('ali@example.com'), findsOneWidget);
    expect(find.text('Settled'), findsNWidgets(3));
  });

  testWidgets('Balance screen displays member balances and simplified debts', (
    tester,
  ) async {
    expenseService.setExpenses('g1', [
      const Expense(
        id: 'e1',
        groupId: 'g1',
        title: 'Dinner',
        amount: 1000,
        currencyCode: 'PKR',
        category: 'Food',
        paidBy: 'u1',
        participantIds: ['u1', 'u2', 'u3'],
        splitType: ExpenseSplitType.custom,
        splits: {'u1': 500, 'u2': 300, 'u3': 200},
        createdBy: 'u1',
      ),
    ]);

    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupBalances, arguments: 'g1');
    await tester.pumpAndSettle();

    expect(find.text('PKR 1000.00'), findsWidgets);
    expect(find.text('3 members'), findsWidgets);
    expect(find.text('Ahmed owes Ali PKR 300.00.'), findsOneWidget);
    expect(find.text('Bilal owes Ali PKR 200.00.'), findsOneWidget);
    expect(find.text('Gets back'), findsOneWidget);
    expect(find.text('Owes'), findsNWidgets(2));
    expect(find.text('+PKR 500.00'), findsOneWidget);
  });

  testWidgets('Balance screen updates live when expenses are added, edited, and deleted', (
    tester,
  ) async {
    expenseService.setExpenses('g1', const []);

    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupBalances, arguments: 'g1');
    await tester.pumpAndSettle();

    expect(
      find.text('There are no outstanding balances yet.'),
      findsOneWidget,
    );

    // Add expense
    expenseService.setExpenses('g1', [
      const Expense(
        id: 'e1',
        groupId: 'g1',
        title: 'Fuel',
        amount: 600,
        currencyCode: 'PKR',
        category: 'Transport',
        paidBy: 'u1',
        participantIds: ['u1', 'u2'],
        splitType: ExpenseSplitType.equal,
        splits: {'u1': 300, 'u2': 300},
        createdBy: 'u1',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Ahmed owes Ali PKR 300.00.'), findsOneWidget);

    // Edit expense
    expenseService.setExpenses('g1', [
      const Expense(
        id: 'e1',
        groupId: 'g1',
        title: 'Fuel Updated',
        amount: 800,
        currencyCode: 'PKR',
        category: 'Transport',
        paidBy: 'u2',
        participantIds: ['u1', 'u2'],
        splitType: ExpenseSplitType.equal,
        splits: {'u1': 400, 'u2': 400},
        createdBy: 'u1',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Ali owes Ahmed PKR 400.00.'), findsOneWidget);

    // Delete expense
    expenseService.setExpenses('g1', const []);
    await tester.pumpAndSettle();
    expect(
      find.text('There are no outstanding balances yet.'),
      findsOneWidget,
    );
  });

  testWidgets('Balance screen shows error state and retries successfully', (
    tester,
  ) async {
    expenseService.streamError = const ExpenseServiceException(
      'Unable to load expenses.',
    );

    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupBalances, arguments: 'g1');
    await tester.pumpAndSettle();

    expect(find.text('Unable to load expenses.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    expenseService.streamError = null;
    expenseService.setExpenses('g1', const []);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Group Summary'), findsOneWidget);
  });
}
