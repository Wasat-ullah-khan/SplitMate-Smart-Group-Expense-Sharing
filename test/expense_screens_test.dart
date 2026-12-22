import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';

class _TestUser implements User {
  _TestUser({required this.uid});

  @override
  final String uid;

  @override
  String? get email => 'user@example.com';

  @override
  String? get displayName => 'Ali Khan';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({User? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<User?>.broadcast();
  User? _currentUser;

  @override
  Stream<User?> get authStateChanges => _controller.stream;

  @override
  User? get currentUser => _currentUser;

  void emitUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  void dispose() => _controller.close();
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};

  @override
  Future<UserProfile?> getUserProfile(String uid) async => profiles[uid];
}

class _FakeGroupService extends GroupService {
  final Map<String, Group> groups = {};

  @override
  Future<Group?> getGroup(String groupId) async => groups[groupId];
}

class _FakeExpenseService extends ExpenseService {
  final Map<String, Expense> expenses = {};
  final _controller = StreamController<List<Expense>>.broadcast();
  bool emitOnListen = true;
  ExpenseServiceException? streamError;
  String? lastDeletedId;

  void emit(List<Expense> list) => _controller.add(list);

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) {
    if (streamError != null) {
      return Stream.error(streamError!);
    }
    if (emitOnListen) {
      Future<void>.microtask(() {
        if (!_controller.isClosed) {
          _controller.add(expenses.values.toList(growable: false));
        }
      });
    }
    return _controller.stream;
  }

  @override
  Future<List<Expense>> getGroupExpenses(String groupId) async =>
      expenses.values.where((e) => e.groupId == groupId).toList(growable: false);

  @override
  Future<Expense?> getExpense({
    required String groupId,
    required String expenseId,
  }) async =>
      expenses[expenseId];

  @override
  Future<Expense> addExpense({
    required String groupId,
    required String title,
    String? description,
    required double amount,
    required String category,
    required String paidBy,
    required List<String> participantIds,
    required ExpenseSplitType splitType,
    Map<String, double>? customSplits,
  }) async {
    final splits = splitType == ExpenseSplitType.equal
        ? calculateEqualSplits(
            totalAmount: amount,
            participantIds: participantIds,
          )
        : (customSplits ?? const <String, double>{});
    final expense = Expense(
      id: 'exp-1',
      groupId: groupId,
      title: title.trim(),
      description: (description ?? '').trim(),
      amount: roundAmount(amount),
      currencyCode: 'PKR',
      category: category,
      paidBy: paidBy,
      participantIds: participantIds,
      splitType: splitType,
      splits: splits,
      createdBy: 'u1',
      createdAt: DateTime(2026, 12, 22),
    );
    expenses[expense.id] = expense;
    emit(expenses.values.toList(growable: false));
    return expense;
  }

  @override
  Future<void> deleteExpense({
    required String groupId,
    required String expenseId,
  }) async {
    lastDeletedId = expenseId;
    expenses.remove(expenseId);
    emit(expenses.values.toList(growable: false));
  }

  void dispose() => _controller.close();
}

void main() {
  late _FakeAuthService fakeAuth;
  late _FakeFirestoreService fakeFirestore;
  late _FakeGroupService fakeGroups;
  late _FakeExpenseService fakeExpenses;

  const group = Group(
    id: 'g1',
    name: 'Road Trip',
    currencyCode: 'PKR',
    createdBy: 'u1',
    memberIds: ['u1', 'u2'],
  );

  setUp(() {
    fakeAuth = _FakeAuthService(initialUser: _TestUser(uid: 'u1'));
    fakeFirestore = _FakeFirestoreService()
      ..profiles['u1'] = const UserProfile(
        uid: 'u1',
        displayName: 'Ali Khan',
        email: 'ali@example.com',
      )
      ..profiles['u2'] = const UserProfile(
        uid: 'u2',
        displayName: 'Sara Ahmed',
        email: 'sara@example.com',
      );
    fakeGroups = _FakeGroupService()..groups['g1'] = group;
    fakeExpenses = _FakeExpenseService();
  });

  tearDown(() {
    fakeAuth.dispose();
    fakeExpenses.dispose();
  });

  Future<void> pumpAppWithRoute(
    WidgetTester tester,
    String route,
    Object arguments,
  ) async {
    await tester.pumpWidget(
      SplitMateApp(
        authService: fakeAuth,
        firestoreService: fakeFirestore,
        groupService: fakeGroups,
        expenseService: fakeExpenses,
      ),
    );
    fakeAuth.emitUser(fakeAuth.currentUser);
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(route, arguments: arguments);
    await tester.pump();
  }

  testWidgets('Expense History shows loading, empty, and error states',
      (WidgetTester tester) async {
    fakeExpenses.emitOnListen = false;
    await pumpAppWithRoute(tester, AppRoutes.expenseHistory, group);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Loading expenses...'), findsOneWidget);

    fakeExpenses.emit(const []);
    await tester.pumpAndSettle();
    expect(find.text('No Expenses Yet'), findsOneWidget);
    expect(find.text('Add First Expense'), findsOneWidget);
  });

  testWidgets('Expense History shows error banner and retry button',
      (WidgetTester tester) async {
    fakeExpenses.streamError =
        const ExpenseServiceException('Could not load expenses.');
    await pumpAppWithRoute(tester, AppRoutes.expenseHistory, group);
    await tester.pumpAndSettle();

    expect(find.text('Could not load expenses.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('Add Expense validates and saves equal split expense',
      (WidgetTester tester) async {
    await pumpAppWithRoute(
      tester,
      AppRoutes.addExpense,
      const AddExpenseArgs(group: group),
    );
    await tester.pumpAndSettle();

    final saveBtn = find.widgetWithText(ElevatedButton, 'Save Expense');
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();
    expect(find.text('Please enter an expense title.'), findsOneWidget);
    expect(find.text('Please enter an amount.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Expense Title'),
      'Dinner',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount (PKR)'),
      '1000',
    );
    final aliCheckbox = find.widgetWithText(CheckboxListTile, 'Ali Khan');
    await tester.ensureVisible(aliCheckbox);
    await tester.tap(aliCheckbox);
    await tester.pumpAndSettle();

    final saraCheckbox = find.widgetWithText(CheckboxListTile, 'Sara Ahmed');
    await tester.ensureVisible(saraCheckbox);
    await tester.tap(saraCheckbox);
    await tester.pumpAndSettle();

    expect(find.text('Share: PKR 500.00'), findsNWidgets(2));

    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(fakeExpenses.expenses.length, 1);
    expect(fakeExpenses.expenses.values.first.title, 'Dinner');
    expect(fakeExpenses.expenses.values.first.splits, {
      'u1': 500.0,
      'u2': 500.0,
    });
  });

  testWidgets('Expense Details shows creator actions and deletes on confirm',
      (WidgetTester tester) async {
    final expense = Expense(
      id: 'exp-1',
      groupId: 'g1',
      title: 'Hotel Booking',
      description: 'Two nights',
      amount: 6000,
      currencyCode: 'PKR',
      category: 'Travel',
      paidBy: 'u1',
      participantIds: const ['u1', 'u2'],
      splitType: ExpenseSplitType.equal,
      splits: const {'u1': 3000, 'u2': 3000},
      createdBy: 'u1',
      createdAt: DateTime(2026, 12, 20),
    );
    fakeExpenses.expenses[expense.id] = expense;

    await pumpAppWithRoute(
      tester,
      AppRoutes.expenseDetails,
      ExpenseDetailsArgs(
        group: group,
        expenseId: expense.id,
        initialExpense: expense,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hotel Booking'), findsOneWidget);
    expect(find.text('PKR 6000.00'), findsOneWidget);
    expect(find.text('PKR 3000.00'), findsNWidgets(2));
    expect(find.text('Edit Expense'), findsOneWidget);
    expect(find.text('Delete Expense'), findsOneWidget);

    final deleteBtn = find.widgetWithText(OutlinedButton, 'Delete Expense');
    await tester.ensureVisible(deleteBtn);
    await tester.tap(deleteBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(fakeExpenses.lastDeletedId, 'exp-1');
  });
}
