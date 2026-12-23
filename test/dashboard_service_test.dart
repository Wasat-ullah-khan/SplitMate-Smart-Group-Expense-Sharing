import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/dashboard_summary.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/services/dashboard_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/settlement_service.dart';

class _FakeGroupService extends GroupService {
  final controller = StreamController<List<Group>>.broadcast();
  int cancelCount = 0;

  @override
  Stream<List<Group>> watchUserGroups() {
    late final StreamController<List<Group>> out;
    StreamSubscription<List<Group>>? sub;
    out = StreamController<List<Group>>(
      onListen: () {
        sub = controller.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async {
        cancelCount++;
        await sub?.cancel();
      },
    );
    return out.stream;
  }

  void dispose() => controller.close();
}

class _FakeExpenseService extends ExpenseService {
  final Map<String, StreamController<List<Expense>>> controllers = {};
  final Map<String, int> cancelCounts = {};

  StreamController<List<Expense>> ctrl(String groupId) =>
      controllers.putIfAbsent(
        groupId,
        () => StreamController<List<Expense>>.broadcast(),
      );

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) {
    final c = ctrl(groupId);
    late final StreamController<List<Expense>> out;
    StreamSubscription<List<Expense>>? sub;
    out = StreamController<List<Expense>>(
      onListen: () {
        sub = c.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async {
        cancelCounts[groupId] = (cancelCounts[groupId] ?? 0) + 1;
        await sub?.cancel();
      },
    );
    return out.stream;
  }

  void dispose() {
    for (final c in controllers.values) {
      c.close();
    }
  }
}

class _FakeSettlementService extends SettlementService {
  final Map<String, StreamController<List<Settlement>>> controllers = {};
  final Map<String, int> cancelCounts = {};

  StreamController<List<Settlement>> ctrl(String groupId) =>
      controllers.putIfAbsent(
        groupId,
        () => StreamController<List<Settlement>>.broadcast(),
      );

  @override
  Stream<List<Settlement>> watchGroupSettlements(String groupId) {
    final c = ctrl(groupId);
    late final StreamController<List<Settlement>> out;
    StreamSubscription<List<Settlement>>? sub;
    out = StreamController<List<Settlement>>(
      onListen: () {
        sub = c.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async {
        cancelCounts[groupId] = (cancelCounts[groupId] ?? 0) + 1;
        await sub?.cancel();
      },
    );
    return out.stream;
  }

  void dispose() {
    for (final c in controllers.values) {
      c.close();
    }
  }
}

Group _group({
  required String id,
  required String name,
  String currencyCode = 'PKR',
  String createdBy = 'ali',
  List<String> memberIds = const ['ali', 'ahmed'],
}) {
  return Group(
    id: id,
    name: name,
    currencyCode: currencyCode,
    createdBy: createdBy,
    memberIds: memberIds,
  );
}

Expense _expense({
  required String id,
  required String groupId,
  required double amount,
  String currencyCode = 'PKR',
  required String paidBy,
  required Map<String, double> splits,
  DateTime? createdAt,
}) {
  return Expense(
    id: id,
    groupId: groupId,
    title: 'Expense $id',
    amount: amount,
    currencyCode: currencyCode,
    category: 'Food',
    paidBy: paidBy,
    participantIds: splits.keys.toList(growable: false),
    splitType: ExpenseSplitType.custom,
    splits: splits,
    createdBy: paidBy,
    createdAt: createdAt,
  );
}

Settlement _settlement({
  required String id,
  required String groupId,
  required String paidBy,
  required String receivedBy,
  required double amount,
  String currencyCode = 'PKR',
  SettlementStatus status = SettlementStatus.approved,
  SettlementSource source = SettlementSource.adminDirect,
  DateTime? createdAt,
}) {
  return Settlement(
    id: id,
    groupId: groupId,
    paidBy: paidBy,
    receivedBy: receivedBy,
    amount: amount,
    currencyCode: currencyCode,
    status: status,
    source: source,
    createdBy: paidBy,
    createdAt: createdAt,
  );
}

void main() {
  const service = DashboardService();

  group('DashboardService.buildSummary', () {
    test('handles user with no groups cleanly', () {
      final summary = service.buildSummary(
        currentUid: 'ali',
        groups: const [],
        expensesByGroup: const {},
        settlementsByGroup: const {},
      );

      expect(summary.activeGroupCount, 0);
      expect(summary.latestGroups, isEmpty);
      expect(summary.currencySummaries, isEmpty);
      expect(summary.recentExpenses, isEmpty);
      expect(summary.recentSettlements, isEmpty);
      expect(summary.hasFinancialActivity, isFalse);
      expect(summary.hasAccountingInconsistency, isFalse);
    });

    test('includes only groups where user is a member', () {
      final g1 = _group(id: 'g1', name: 'Mine', memberIds: const ['ali', 'ahmed']);
      final g2 = _group(id: 'g2', name: 'Others', memberIds: const ['ahmed', 'bilal']);

      final summary = service.buildSummary(
        currentUid: 'ali',
        groups: [g1, g2],
        expensesByGroup: {
          'g1': [_expense(id: 'e1', groupId: 'g1', amount: 1000, paidBy: 'ali', splits: const {'ali': 500, 'ahmed': 500})],
          'g2': [_expense(id: 'e2', groupId: 'g2', amount: 5000, paidBy: 'ahmed', splits: const {'ahmed': 2500, 'bilal': 2500})],
        },
        settlementsByGroup: const {},
      );

      expect(summary.activeGroupCount, 1);
      expect(summary.groups.single.id, 'g1');
      expect(summary.recentExpenses, hasLength(1));
      expect(summary.recentExpenses.single.expense.id, 'e1');
      expect(summary.currencySummaries.single.totalExpensesMinor, 100000);
    });

    test('separates PKR, USD, and EUR without combining currencies and computes owe/owed/net', () {
      final gPkr1 = _group(id: 'p1', name: 'PKR Home', currencyCode: 'PKR');
      final gPkr2 = _group(id: 'p2', name: 'PKR Trip', currencyCode: 'PKR');
      final gUsd = _group(id: 'u1', name: 'USD SaaS', currencyCode: 'USD');
      final gEur = _group(id: 'e1', name: 'EUR Gift', currencyCode: 'EUR');

      final summary = service.buildSummary(
        currentUid: 'ali',
        groups: [gPkr1, gPkr2, gUsd, gEur],
        expensesByGroup: {
          // Ali is owed 2000 PKR
          'p1': [_expense(id: 'ex1', groupId: 'p1', amount: 3000, currencyCode: 'PKR', paidBy: 'ali', splits: const {'ali': 1000, 'ahmed': 2000})],
          // Ali owes 1500 PKR (custom split)
          'p2': [_expense(id: 'ex2', groupId: 'p2', amount: 2000, currencyCode: 'PKR', paidBy: 'ahmed', splits: const {'ali': 1500, 'ahmed': 500})],
          // Ali owes 10 USD
          'u1': [_expense(id: 'ex3', groupId: 'u1', amount: 30, currencyCode: 'USD', paidBy: 'ahmed', splits: const {'ali': 10, 'ahmed': 20})],
          // Ali is owed 15 EUR
          'e1': [_expense(id: 'ex4', groupId: 'e1', amount: 20, currencyCode: 'EUR', paidBy: 'ali', splits: const {'ali': 5, 'ahmed': 15})],
        },
        settlementsByGroup: const {},
      );

      expect(summary.currencySummaries, hasLength(3));
      expect(summary.currencySummaries.map((c) => c.currencyCode).toList(), ['PKR', 'USD', 'EUR']);

      final pkr = summary.currencySummaries[0];
      expect(pkr.totalExpensesMinor, 500000);
      expect(pkr.youOweMinor, 150000);
      expect(pkr.youAreOwedMinor, 200000);
      expect(pkr.netBalanceMinor, 50000);

      final usd = summary.currencySummaries[1];
      expect(usd.totalExpensesMinor, 3000);
      expect(usd.youOweMinor, 1000);
      expect(usd.youAreOwedMinor, 0);
      expect(usd.netBalanceMinor, -1000);

      final eur = summary.currencySummaries[2];
      expect(eur.totalExpensesMinor, 2000);
      expect(eur.youOweMinor, 0);
      expect(eur.youAreOwedMinor, 1500);
      expect(eur.netBalanceMinor, 1500);
    });

    test('approved settlements update balances; pending and rejected are excluded', () {
      final g1 = _group(id: 'g1', name: 'Flat');
      final summary = service.buildSummary(
        currentUid: 'ali',
        groups: [g1],
        expensesByGroup: {
          'g1': [_expense(id: 'e1', groupId: 'g1', amount: 1000, paidBy: 'ali', splits: const {'ali': 500, 'ahmed': 500})],
        },
        settlementsByGroup: {
          'g1': [
            _settlement(
              id: 's1',
              groupId: 'g1',
              paidBy: 'ahmed',
              receivedBy: 'ali',
              amount: 200,
              status: SettlementStatus.approved,
              source: SettlementSource.adminDirect,
              createdAt: DateTime(2026, 12, 20),
            ),
            _settlement(
              id: 's2',
              groupId: 'g1',
              paidBy: 'ahmed',
              receivedBy: 'ali',
              amount: 100,
              status: SettlementStatus.pending,
              source: SettlementSource.memberRequest,
              createdAt: DateTime(2026, 12, 21),
            ),
            _settlement(
              id: 's3',
              groupId: 'g1',
              paidBy: 'ahmed',
              receivedBy: 'ali',
              amount: 100,
              status: SettlementStatus.rejected,
              source: SettlementSource.memberRequest,
              createdAt: DateTime(2026, 12, 22),
            ),
            _settlement(
              id: 's4',
              groupId: 'g1',
              paidBy: 'ahmed',
              receivedBy: 'ali',
              amount: 50,
              status: SettlementStatus.approved,
              source: SettlementSource.memberRequest,
              createdAt: DateTime(2026, 12, 23),
            ),
          ],
        },
      );

      final pkr = summary.currencySummaries.single;
      expect(pkr.youAreOwedMinor, 25000); // 500 - 200 - 50
      expect(summary.recentSettlements, hasLength(2));
      expect(summary.recentSettlements.map((s) => s.settlement.id).toList(), ['s4', 's1']);
    });

    test('detects accounting inconsistency cleanly', () {
      final g1 = _group(id: 'g1', name: 'Edited Group');
      final summary = service.buildSummary(
        currentUid: 'ali',
        groups: [g1],
        expensesByGroup: const {'g1': []},
        settlementsByGroup: {
          'g1': [
            _settlement(
              id: 's1',
              groupId: 'g1',
              paidBy: 'ahmed',
              receivedBy: 'ali',
              amount: 300,
            ),
          ],
        },
      );

      expect(summary.hasAccountingInconsistency, isTrue);
      expect(summary.inconsistentGroupNames, ['Edited Group']);
      expect(summary.currencySummaries.single.hasInconsistency, isTrue);
    });

    test('caps and orders latest 5 expenses and latest 5 settlements newest first', () {
      final g1 = _group(id: 'g1', name: 'Main');
      final expenses = [
        for (var i = 1; i <= 7; i++)
          _expense(
            id: 'e$i',
            groupId: 'g1',
            amount: 100,
            paidBy: 'ali',
            splits: const {'ali': 50, 'ahmed': 50},
            createdAt: DateTime(2026, 12, i),
          ),
      ];
      final settlements = [
        for (var i = 1; i <= 7; i++)
          _settlement(
            id: 's$i',
            groupId: 'g1',
            paidBy: 'ahmed',
            receivedBy: 'ali',
            amount: 10,
            createdAt: DateTime(2026, 12, i),
          ),
      ];

      final summary = service.buildSummary(
        currentUid: 'ali',
        groups: [g1],
        expensesByGroup: {'g1': expenses},
        settlementsByGroup: {'g1': settlements},
      );

      expect(summary.recentExpenses.map((e) => e.expense.id).toList(), [
        'e7',
        'e6',
        'e5',
        'e4',
        'e3',
      ]);
      expect(summary.recentSettlements.map((s) => s.settlement.id).toList(), [
        's7',
        's6',
        's5',
        's4',
        's3',
      ]);
    });
  });

  group('DashboardService.watchDashboard', () {
    test('streams live updates and cancels all subscriptions on cancel', () async {
      final groupService = _FakeGroupService();
      final expenseService = _FakeExpenseService();
      final settlementService = _FakeSettlementService();

      final events = <DashboardStreamState>[];
      final sub = service
          .watchDashboard(
            currentUid: 'ali',
            groupService: groupService,
            expenseService: expenseService,
            settlementService: settlementService,
          )
          .listen(events.add);

      await Future<void>.delayed(Duration.zero);
      expect(events.last.isLoading, isTrue);

      final g1 = _group(id: 'g1', name: 'Trip');
      groupService.controller.add([g1]);
      await Future<void>.delayed(Duration.zero);
      // Waiting for initial expense + settlement emissions
      expect(events.last.isLoading, isTrue);

      expenseService.ctrl('g1').add([
        _expense(
          id: 'e1',
          groupId: 'g1',
          amount: 500,
          paidBy: 'ali',
          splits: const {'ali': 250, 'ahmed': 250},
        ),
      ]);
      settlementService.ctrl('g1').add(const []);
      await Future<void>.delayed(Duration.zero);

      expect(events.last.isLoading, isFalse);
      expect(events.last.summary!.currencySummaries.single.totalExpensesMinor, 50000);

      // Live settlement update
      settlementService.ctrl('g1').add([
        _settlement(
          id: 's1',
          groupId: 'g1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 100,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(events.last.summary!.currencySummaries.single.youAreOwedMinor, 15000);

      await sub.cancel();
      expect(groupService.cancelCount, 1);
      expect(expenseService.cancelCounts['g1'], 1);
      expect(settlementService.cancelCounts['g1'], 1);

      groupService.dispose();
      expenseService.dispose();
      settlementService.dispose();
    });
  });
}
