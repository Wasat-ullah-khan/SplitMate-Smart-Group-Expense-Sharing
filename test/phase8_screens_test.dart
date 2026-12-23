import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/balance_service.dart';
import 'package:splitmate/services/exchange_rate_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/settlement_service.dart';
import 'package:splitmate/theme/theme_controller.dart';
import 'package:splitmate/widgets/report_charts.dart';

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
  Stream<List<Group>> watchUserGroups() => Stream.value(List<Group>.from(groups));
}

class _FakeExpenseService extends ExpenseService {
  final Map<String, List<Expense>> byGroup = {};

  @override
  Future<List<Expense>> getGroupExpenses(String groupId) async =>
      List<Expense>.from(byGroup[groupId] ?? const []);

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) =>
      Stream.value(List<Expense>.from(byGroup[groupId] ?? const []));
}

class _FakeSettlementService extends SettlementService {
  @override
  Stream<List<Settlement>> watchGroupSettlements(String groupId) =>
      Stream.value(const []);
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
      );
    groupService = _FakeGroupService();
    expenseService = _FakeExpenseService();
    settlementService = _FakeSettlementService();
  });

  tearDown(() {
    authService.dispose();
  });

  Widget buildApp({
    required ExchangeRateService exchangeRateService,
    ThemeMode mode = ThemeMode.light,
  }) {
    return SplitMateApp(
      themeController: ThemeController(mode),
      authService: authService,
      firestoreService: firestoreService,
      groupService: groupService,
      expenseService: expenseService,
      settlementService: settlementService,
      exchangeRateService: exchangeRateService,
    );
  }

  testWidgets('ReportsScreen loads charts, filters by currency, handles empty state, and preserves accounting records', (
    tester,
  ) async {
    final now = DateTime.now();
    final gPkr = Group(
      id: 'g1',
      name: 'Flat',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      accountingRevision: 3,
      createdAt: now,
    );
    final e1 = Expense(
      id: 'e1',
      groupId: 'g1',
      title: 'Groceries Run',
      amount: 1200,
      currencyCode: 'PKR',
      category: 'Groceries',
      paidBy: 'ali',
      participantIds: const ['ali', 'ahmed'],
      splitType: ExpenseSplitType.equal,
      splits: const {'ali': 600, 'ahmed': 600},
      createdBy: 'ali',
      createdAt: DateTime(now.year, now.month, 1),
    );
    groupService.groups.add(gPkr);
    expenseService.byGroup['g1'] = [e1];

    final beforeSummary = const BalanceService().calculateGroupBalances(
      group: gPkr,
      expenses: [e1],
    );

    final exchangeService = ExchangeRateService(
      httpClient: MockClient((_) async => http.Response('[]', 200)),
    );

    await tester.pumpWidget(buildApp(exchangeRateService: exchangeService));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.reports);
    await tester.pumpAndSettle();

    expect(find.text('Reports & Analytics'), findsOneWidget);
    expect(find.text('Expense Overview'), findsOneWidget);
    expect(find.text('Expense Breakdown by Category (PKR)'), findsOneWidget);
    expect(find.text('Monthly Spending Trends (PKR)'), findsOneWidget);
    expect(find.byType(CategoryDonutChart), findsOneWidget);
    expect(find.byType(MonthlyTrendBarChart), findsOneWidget);

    // Switch currency filter to USD -> empty state
    await tester.tap(find.byType(DropdownButtonFormField<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD — US Dollar').last);
    await tester.pumpAndSettle();
    expect(find.text('No Expenses Found'), findsOneWidget);

    // Accounting protection: original expense, balance, and revision unchanged
    final afterSummary = const BalanceService().calculateGroupBalances(
      group: groupService.groups.single,
      expenses: expenseService.byGroup['g1']!,
    );
    expect(expenseService.byGroup['g1']!.single.amount, 1200);
    expect(expenseService.byGroup['g1']!.single.currencyCode, 'PKR');
    expect(groupService.groups.single.accountingRevision, 3);
    expect(afterSummary.totalExpensesMinor, beforeSummary.totalExpensesMinor);
  });

  testWidgets('CurrencyConverterScreen validates, swaps, converts, handles errors/retry, and renders cleanly on 320px dark theme', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var failRate = false;
    final client = MockClient((request) async {
      if (request.url.path == '/v2/currencies') {
        return http.Response(
          jsonEncode([
            {'iso_code': 'USD', 'name': 'US Dollar', 'symbol': r'$'},
            {'iso_code': 'PKR', 'name': 'Pakistani Rupee', 'symbol': 'Rs'},
            {'iso_code': 'EUR', 'name': 'Euro', 'symbol': '€'},
          ]),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (failRate) {
        return http.Response('error', 500);
      }
      if (request.url.path == '/v2/rate/usd/pkr') {
        return http.Response(
          jsonEncode({'date': '2026-12-23', 'base': 'USD', 'quote': 'PKR', 'rate': 276.93}),
          200,
        );
      }
      if (request.url.path == '/v2/rate/pkr/usd') {
        return http.Response(
          jsonEncode({'date': '2026-12-23', 'base': 'PKR', 'quote': 'USD', 'rate': 0.0036}),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final exchangeService = ExchangeRateService(httpClient: client);
    await tester.pumpWidget(
      buildApp(exchangeRateService: exchangeService, mode: ThemeMode.dark),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.currencyConverter);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Currency Converter'), findsOneWidget);

    // Invalid amount rejected
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '0');
    final convertBtn = find.widgetWithText(ElevatedButton, 'Convert');
    await tester.ensureVisible(convertBtn);
    await tester.tap(convertBtn);
    await tester.pumpAndSettle();
    expect(find.text('Amount must be greater than zero.'), findsOneWidget);

    // Valid conversion USD -> PKR
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '100');
    await tester.ensureVisible(convertBtn);
    await tester.tap(convertBtn);
    await tester.pumpAndSettle();
    expect(find.text('27693.00 PKR'), findsOneWidget);
    expect(find.text('Approximate converted value'), findsOneWidget);
    expect(find.text('Source: Frankfurter'), findsOneWidget);

    // Swap -> PKR -> USD
    final swapBtn = find.text('Swap');
    await tester.ensureVisible(swapBtn);
    await tester.tap(swapBtn);
    await tester.pumpAndSettle();

    failRate = true;
    await tester.ensureVisible(convertBtn);
    await tester.tap(convertBtn);
    await tester.pumpAndSettle();
    expect(
      find.text('The exchange rate service is temporarily unavailable. Please try again.'),
      findsOneWidget,
    );

    // Retry succeeds
    failRate = false;
    final retryBtn = find.widgetWithText(OutlinedButton, 'Retry');
    await tester.ensureVisible(retryBtn);
    await tester.tap(retryBtn);
    await tester.pumpAndSettle();
    expect(find.text('0.36 USD'), findsOneWidget);
  });
}
