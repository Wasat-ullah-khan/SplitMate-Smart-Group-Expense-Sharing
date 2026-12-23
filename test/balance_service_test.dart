import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/group_balance.dart';
import 'package:splitmate/services/balance_service.dart';

Group _makeGroup({
  String id = 'g1',
  String name = 'Trip',
  String currencyCode = 'PKR',
  String createdBy = 'u1',
  List<String> memberIds = const ['u1', 'u2', 'u3'],
}) {
  return Group(
    id: id,
    name: name,
    currencyCode: currencyCode,
    createdBy: createdBy,
    memberIds: memberIds,
  );
}

Expense _makeExpense({
  required String id,
  String groupId = 'g1',
  String title = 'Expense',
  required double amount,
  String currencyCode = 'PKR',
  required String paidBy,
  required Map<String, double> splits,
  ExpenseSplitType splitType = ExpenseSplitType.custom,
}) {
  return Expense(
    id: id,
    groupId: groupId,
    title: title,
    amount: amount,
    currencyCode: currencyCode,
    category: 'Food',
    paidBy: paidBy,
    participantIds: splits.keys.toList(growable: false),
    splitType: splitType,
    splits: splits,
    createdBy: paidBy,
  );
}

MemberBalance _balanceFor(GroupBalanceSummary summary, String uid) {
  return summary.memberBalances.firstWhere((b) => b.uid == uid);
}

void _verifyZeroSumAndSettlement(GroupBalanceSummary summary) {
  final netSum = summary.memberBalances.fold<int>(
    0,
    (acc, b) => acc + b.netBalanceMinor,
  );
  expect(netSum, 0);
  expect(summary.totalPositiveMinor, summary.totalNegativeMinor);
  expect(summary.totalSuggestedMinor, summary.totalNegativeMinor);

  final simulated = <String, int>{
    for (final b in summary.memberBalances) b.uid: b.netBalanceMinor,
  };
  for (final suggestion in summary.suggestions) {
    expect(suggestion.amountMinor, greaterThan(0));
    expect(simulated[suggestion.fromUid]!, lessThan(0));
    expect(simulated[suggestion.toUid]!, greaterThan(0));
    expect(suggestion.amountMinor, lessThanOrEqualTo(-simulated[suggestion.fromUid]!));
    expect(suggestion.amountMinor, lessThanOrEqualTo(simulated[suggestion.toUid]!));
    simulated[suggestion.fromUid] = simulated[suggestion.fromUid]! + suggestion.amountMinor;
    simulated[suggestion.toUid] = simulated[suggestion.toUid]! - suggestion.amountMinor;
  }

  for (final value in simulated.values) {
    expect(value, 0);
  }
}

void main() {
  const service = BalanceService();

  group('BalanceService.calculateGroupBalances', () {
    test('1. group with no expenses shows all members settled at zero', () {
      final group = _makeGroup(memberIds: const ['u1', 'u2', 'u3']);

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: const [],
      );

      expect(summary.totalExpensesMinor, 0);
      expect(summary.outstandingMemberCount, 0);
      expect(summary.isSettled, isTrue);
      expect(summary.suggestions, isEmpty);
      expect(summary.memberBalances, hasLength(3));
      for (final b in summary.memberBalances) {
        expect(b.totalPaidMinor, 0);
        expect(b.totalShareMinor, 0);
        expect(b.netBalanceMinor, 0);
        expect(b.status, BalanceStatus.settled);
      }
      _verifyZeroSumAndSettlement(summary);
    });

    test('2. one member pays the entire expense for another member', () {
      final group = _makeGroup(memberIds: const ['u1', 'u2']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 500,
          paidBy: 'u1',
          splits: const {'u2': 500},
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      expect(summary.totalExpensesMinor, 50000);
      expect(_balanceFor(summary, 'u1').totalPaidMinor, 50000);
      expect(_balanceFor(summary, 'u1').totalShareMinor, 0);
      expect(_balanceFor(summary, 'u1').netBalanceMinor, 50000);
      expect(_balanceFor(summary, 'u1').status, BalanceStatus.getsBack);

      expect(_balanceFor(summary, 'u2').totalPaidMinor, 0);
      expect(_balanceFor(summary, 'u2').totalShareMinor, 50000);
      expect(_balanceFor(summary, 'u2').netBalanceMinor, -50000);
      expect(_balanceFor(summary, 'u2').status, BalanceStatus.owes);

      expect(summary.suggestions, hasLength(1));
      expect(summary.suggestions.first.fromUid, 'u2');
      expect(summary.suggestions.first.toUid, 'u1');
      expect(summary.suggestions.first.amountMinor, 50000);
      _verifyZeroSumAndSettlement(summary);
    });

    test('3. equal split between three members handles remainder cents', () {
      final group = _makeGroup(memberIds: const ['u1', 'u2', 'u3']);
      final splits = calculateEqualSplits(
        totalAmount: 100.00,
        participantIds: const ['u1', 'u2', 'u3'],
      );
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 100.00,
          paidBy: 'u1',
          splits: splits,
          splitType: ExpenseSplitType.equal,
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      // u1 paid 100.00, share 33.34 => net +66.66
      // u2 paid 0.00, share 33.33 => net -33.33
      // u3 paid 0.00, share 33.33 => net -33.33
      expect(_balanceFor(summary, 'u1').totalPaidMinor, 10000);
      expect(_balanceFor(summary, 'u1').totalShareMinor, 3334);
      expect(_balanceFor(summary, 'u1').netBalanceMinor, 6666);
      expect(_balanceFor(summary, 'u2').netBalanceMinor, -3333);
      expect(_balanceFor(summary, 'u3').netBalanceMinor, -3333);
      expect(summary.outstandingMemberCount, 3);
      _verifyZeroSumAndSettlement(summary);
    });

    test('4. custom expense split', () {
      final group = _makeGroup(memberIds: const ['ali', 'ahmed', 'bilal']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 1000,
          paidBy: 'ali',
          splits: const {'ali': 500, 'ahmed': 300, 'bilal': 200},
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      expect(_balanceFor(summary, 'ali').netBalanceMinor, 50000);
      expect(_balanceFor(summary, 'ahmed').netBalanceMinor, -30000);
      expect(_balanceFor(summary, 'bilal').netBalanceMinor, -20000);

      expect(summary.suggestions, hasLength(2));
      expect(summary.suggestions[0].fromUid, 'ahmed');
      expect(summary.suggestions[0].toUid, 'ali');
      expect(summary.suggestions[0].amountMinor, 30000);
      expect(summary.suggestions[1].fromUid, 'bilal');
      expect(summary.suggestions[1].toUid, 'ali');
      expect(summary.suggestions[1].amountMinor, 20000);
      _verifyZeroSumAndSettlement(summary);
    });

    test('5. payer is not a participant and still gets full credit', () {
      final group = _makeGroup(memberIds: const ['payer', 'p1', 'p2']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 600,
          paidBy: 'payer',
          splits: const {'p1': 250, 'p2': 350},
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      expect(_balanceFor(summary, 'payer').totalPaidMinor, 60000);
      expect(_balanceFor(summary, 'payer').totalShareMinor, 0);
      expect(_balanceFor(summary, 'payer').netBalanceMinor, 60000);
      expect(_balanceFor(summary, 'p1').netBalanceMinor, -25000);
      expect(_balanceFor(summary, 'p2').netBalanceMinor, -35000);
      _verifyZeroSumAndSettlement(summary);
    });

    test('6 & 7. distinguishes members who get back vs owe money', () {
      final group = _makeGroup(memberIds: const ['u1', 'u2']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 800,
          paidBy: 'u1',
          splits: const {'u1': 200, 'u2': 600},
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      final u1 = _balanceFor(summary, 'u1');
      final u2 = _balanceFor(summary, 'u2');
      expect(u1.totalPaidMinor, greaterThan(u1.totalShareMinor));
      expect(u1.status, BalanceStatus.getsBack);
      expect(u2.totalPaidMinor, lessThan(u2.totalShareMinor));
      expect(u2.status, BalanceStatus.owes);
      _verifyZeroSumAndSettlement(summary);
    });

    test('8. all members are settled when expenses cancel out', () {
      final group = _makeGroup(memberIds: const ['u1', 'u2']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 400,
          paidBy: 'u1',
          splits: const {'u1': 200, 'u2': 200},
        ),
        _makeExpense(
          id: 'e2',
          amount: 400,
          paidBy: 'u2',
          splits: const {'u1': 200, 'u2': 200},
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      expect(summary.totalExpensesMinor, 80000);
      expect(summary.isSettled, isTrue);
      expect(summary.outstandingMemberCount, 0);
      expect(summary.suggestions, isEmpty);
      _verifyZeroSumAndSettlement(summary);
    });

    test('9. multiple expenses involving different members', () {
      final group = _makeGroup(memberIds: const ['u1', 'u2', 'u3', 'u4']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 900,
          paidBy: 'u1',
          splits: const {'u1': 300, 'u2': 300, 'u3': 300},
        ),
        _makeExpense(
          id: 'e2',
          amount: 500,
          paidBy: 'u2',
          splits: const {'u2': 200, 'u3': 100, 'u4': 200},
        ),
        _makeExpense(
          id: 'e3',
          amount: 400,
          paidBy: 'u4',
          splits: const {'u1': 200, 'u4': 200},
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      // u1: paid 900, share 500 => +400
      // u2: paid 500, share 500 => 0
      // u3: paid 0,   share 400 => -400
      // u4: paid 400, share 400 => 0
      expect(summary.totalExpensesMinor, 180000);
      expect(_balanceFor(summary, 'u1').netBalanceMinor, 40000);
      expect(_balanceFor(summary, 'u2').netBalanceMinor, 0);
      expect(_balanceFor(summary, 'u3').netBalanceMinor, -40000);
      expect(_balanceFor(summary, 'u4').netBalanceMinor, 0);
      expect(summary.outstandingMemberCount, 2);
      expect(summary.suggestions, hasLength(1));
      expect(summary.suggestions.first.fromUid, 'u3');
      expect(summary.suggestions.first.toUid, 'u1');
      expect(summary.suggestions.first.amountMinor, 40000);
      _verifyZeroSumAndSettlement(summary);
    });

    test('10. decimal amounts avoid floating-point rounding errors', () {
      final group = _makeGroup(memberIds: const ['u1', 'u2', 'u3']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 0.30,
          paidBy: 'u1',
          splits: const {'u1': 0.10, 'u2': 0.10, 'u3': 0.10},
        ),
        _makeExpense(
          id: 'e2',
          amount: 19.99,
          paidBy: 'u2',
          splits: const {'u1': 6.66, 'u2': 6.67, 'u3': 6.66},
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      // Total: 2029 minor units
      // u1: paid 30, share 676 => -646
      // u2: paid 1999, share 677 => +1322
      // u3: paid 0, share 676 => -676
      expect(summary.totalExpensesMinor, 2029);
      expect(_balanceFor(summary, 'u1').netBalanceMinor, -646);
      expect(_balanceFor(summary, 'u2').netBalanceMinor, 1322);
      expect(_balanceFor(summary, 'u3').netBalanceMinor, -676);
      _verifyZeroSumAndSettlement(summary);
    });

    test('11. adding, editing, and deleting expenses recalculates balances', () {
      final group = _makeGroup(memberIds: const ['u1', 'u2']);

      // Add
      final added = [
        _makeExpense(
          id: 'e1',
          amount: 300,
          paidBy: 'u1',
          splits: const {'u1': 150, 'u2': 150},
        ),
      ];
      final afterAdd = service.calculateGroupBalances(
        group: group,
        expenses: added,
      );
      expect(_balanceFor(afterAdd, 'u1').netBalanceMinor, 15000);
      expect(_balanceFor(afterAdd, 'u2').netBalanceMinor, -15000);

      // Edit amount & payer
      final edited = [
        added.first.copyWith(
          amount: 500,
          paidBy: 'u2',
          splits: const {'u1': 300, 'u2': 200},
        ),
      ];
      final afterEdit = service.calculateGroupBalances(
        group: group,
        expenses: edited,
      );
      expect(_balanceFor(afterEdit, 'u1').netBalanceMinor, -30000);
      expect(_balanceFor(afterEdit, 'u2').netBalanceMinor, 30000);

      // Delete
      final afterDelete = service.calculateGroupBalances(
        group: group,
        expenses: const [],
      );
      expect(afterDelete.totalExpensesMinor, 0);
      expect(afterDelete.isSettled, isTrue);
      _verifyZeroSumAndSettlement(afterDelete);
    });

    test('12. suggested payments settle complex multi-debtor balances deterministically', () {
      final group = _makeGroup(memberIds: const ['a', 'b', 'c', 'd']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 700,
          paidBy: 'a',
          splits: const {'c': 400, 'd': 300},
        ),
        _makeExpense(
          id: 'e2',
          amount: 500,
          paidBy: 'b',
          splits: const {'c': 250, 'd': 250},
        ),
      ];

      final firstRun = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );
      final secondRun = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      expect(firstRun.suggestions.length, secondRun.suggestions.length);
      for (var i = 0; i < firstRun.suggestions.length; i++) {
        expect(firstRun.suggestions[i].fromUid, secondRun.suggestions[i].fromUid);
        expect(firstRun.suggestions[i].toUid, secondRun.suggestions[i].toUid);
        expect(
          firstRun.suggestions[i].amountMinor,
          secondRun.suggestions[i].amountMinor,
        );
      }
      _verifyZeroSumAndSettlement(firstRun);
    });

    test('13. different groups are calculated independently', () {
      final groupA = _makeGroup(id: 'gA', currencyCode: 'PKR', memberIds: const ['u1', 'u2']);
      final groupB = _makeGroup(id: 'gB', currencyCode: 'USD', memberIds: const ['u1', 'u2']);

      final allExpenses = [
        _makeExpense(
          id: 'eA',
          groupId: 'gA',
          amount: 200,
          currencyCode: 'PKR',
          paidBy: 'u1',
          splits: const {'u1': 100, 'u2': 100},
        ),
        _makeExpense(
          id: 'eB',
          groupId: 'gB',
          amount: 50,
          currencyCode: 'USD',
          paidBy: 'u2',
          splits: const {'u1': 25, 'u2': 25},
        ),
      ];

      final summaryA = service.calculateGroupBalances(
        group: groupA,
        expenses: allExpenses,
      );
      final summaryB = service.calculateGroupBalances(
        group: groupB,
        expenses: allExpenses,
      );

      expect(summaryA.totalExpensesMinor, 20000);
      expect(_balanceFor(summaryA, 'u1').netBalanceMinor, 10000);
      expect(summaryA.ignoredCurrencyMismatchCount, 0);

      expect(summaryB.totalExpensesMinor, 5000);
      expect(_balanceFor(summaryB, 'u2').netBalanceMinor, 2500);
      expect(summaryB.ignoredCurrencyMismatchCount, 0);
      _verifyZeroSumAndSettlement(summaryA);
      _verifyZeroSumAndSettlement(summaryB);
    });

    test('14. members with no expenses appear with zero balance', () {
      final group = _makeGroup(
        createdBy: 'creator',
        memberIds: const ['creator', 'u2', 'idle'],
      );
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 200,
          paidBy: 'creator',
          splits: const {'creator': 100, 'u2': 100},
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      final idle = _balanceFor(summary, 'idle');
      expect(idle.totalPaidMinor, 0);
      expect(idle.totalShareMinor, 0);
      expect(idle.netBalanceMinor, 0);
      expect(idle.status, BalanceStatus.settled);
      _verifyZeroSumAndSettlement(summary);
    });

    test('safely excludes expenses whose currency does not match group currency', () {
      final group = _makeGroup(currencyCode: 'PKR', memberIds: const ['u1', 'u2']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 500,
          currencyCode: 'PKR',
          paidBy: 'u1',
          splits: const {'u1': 250, 'u2': 250},
        ),
        _makeExpense(
          id: 'e2',
          amount: 100,
          currencyCode: 'USD',
          paidBy: 'u2',
          splits: const {'u1': 50, 'u2': 50},
        ),
      ];

      final summary = service.calculateGroupBalances(
        group: group,
        expenses: expenses,
      );

      expect(summary.totalExpensesMinor, 50000);
      expect(summary.ignoredCurrencyMismatchCount, 1);
      expect(_balanceFor(summary, 'u1').netBalanceMinor, 25000);
      expect(_balanceFor(summary, 'u2').netBalanceMinor, -25000);
      _verifyZeroSumAndSettlement(summary);
    });
  });
}
