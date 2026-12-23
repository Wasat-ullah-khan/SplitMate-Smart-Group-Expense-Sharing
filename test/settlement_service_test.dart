import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/group_balance.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/services/balance_service.dart';
import 'package:splitmate/services/settlement_service.dart';

Group _makeGroup({
  String id = 'g1',
  String currencyCode = 'PKR',
  String createdBy = 'ali',
  List<String> memberIds = const ['ali', 'ahmed', 'bilal'],
}) {
  return Group(
    id: id,
    name: 'Shared House',
    currencyCode: currencyCode,
    createdBy: createdBy,
    memberIds: memberIds,
  );
}

Expense _makeExpense({
  required String id,
  String groupId = 'g1',
  required double amount,
  String currencyCode = 'PKR',
  required String paidBy,
  required Map<String, double> splits,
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
  );
}

Settlement _makeSettlement({
  required String id,
  String groupId = 'g1',
  required String paidBy,
  required String receivedBy,
  required double amount,
  String currencyCode = 'PKR',
  String note = '',
  DateTime? createdAt,
}) {
  return Settlement(
    id: id,
    groupId: groupId,
    paidBy: paidBy,
    receivedBy: receivedBy,
    amount: amount,
    currencyCode: currencyCode,
    note: note,
    createdBy: paidBy,
    createdAt: createdAt,
  );
}

MemberBalance _bal(GroupBalanceSummary s, String uid) =>
    s.memberBalances.firstWhere((b) => b.uid == uid);

void _assertZeroSum(GroupBalanceSummary s) {
  final sum = s.memberBalances.fold<int>(0, (acc, b) => acc + b.netBalanceMinor);
  expect(sum, 0);
  expect(s.totalPositiveMinor, s.totalNegativeMinor);
  expect(s.totalSuggestedMinor, s.totalNegativeMinor);
}

void main() {
  const balanceService = BalanceService();
  final settlementService = SettlementService(balanceService: balanceService);

  group('SettlementService.validateSettlement', () {
    final group = _makeGroup();
    final expenses = [
      _makeExpense(
        id: 'e1',
        amount: 1000,
        paidBy: 'ali',
        splits: const {'ali': 500, 'ahmed': 500},
      ),
    ];

    test('1. accepts a valid settlement within outstanding balance', () {
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 200,
          expenses: expenses,
          settlements: const [],
        ),
        returnsNormally,
      );
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 500,
          expenses: expenses,
          settlements: const [],
        ),
        returnsNormally,
      );
    });

    test('2. rejects zero, negative, NaN, and infinite amounts', () {
      for (final bad in [0.0, -50.0, double.nan, double.infinity]) {
        expect(
          () => settlementService.validateSettlement(
            group: group,
            paidBy: 'ahmed',
            receivedBy: 'ali',
            amount: bad,
            expenses: expenses,
            settlements: const [],
          ),
          throwsA(isA<SettlementServiceException>()),
        );
      }
    });

    test('3. rejects amounts with more than two decimal places', () {
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 100.123,
          expenses: expenses,
          settlements: const [],
        ),
        throwsA(
          isA<SettlementServiceException>().having(
            (e) => e.message,
            'message',
            contains('2 decimal places'),
          ),
        ),
      );
    });

    test('4. rejects settlement between the same member', () {
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'ahmed',
          receivedBy: 'ahmed',
          amount: 100,
          expenses: expenses,
          settlements: const [],
        ),
        throwsA(
          isA<SettlementServiceException>().having(
            (e) => e.message,
            'message',
            contains('same member'),
          ),
        ),
      );
    });

    test('5. rejects settlement by a non-member payer', () {
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'outsider',
          receivedBy: 'ali',
          amount: 100,
          expenses: expenses,
          settlements: const [],
        ),
        throwsA(isA<SettlementServiceException>()),
      );
    });

    test('6. rejects settlement to a non-member receiver', () {
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'ahmed',
          receivedBy: 'outsider',
          amount: 100,
          expenses: expenses,
          settlements: const [],
        ),
        throwsA(isA<SettlementServiceException>()),
      );
    });

    test('7. rejects amount greater than remaining debt', () {
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 600,
          expenses: expenses,
          settlements: const [],
        ),
        throwsA(
          isA<SettlementServiceException>().having(
            (e) => e.message,
            'message',
            contains('exceeds what the payer owes'),
          ),
        ),
      );
    });

    test('15. rejects reversed direction and members with no outstanding debt', () {
      // Ali is owed money, cannot pay Ahmed
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'ali',
          receivedBy: 'ahmed',
          amount: 100,
          expenses: expenses,
          settlements: const [],
        ),
        throwsA(isA<SettlementServiceException>()),
      );
      // Bilal has 0 balance
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'bilal',
          receivedBy: 'ali',
          amount: 100,
          expenses: expenses,
          settlements: const [],
        ),
        throwsA(isA<SettlementServiceException>()),
      );
    });

    test('rejects overpayment after prior partial settlement', () {
      final prior = [
        _makeSettlement(
          id: 's1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 200,
        ),
      ];
      expect(
        () => settlementService.validateSettlement(
          group: group,
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 350,
          expenses: expenses,
          settlements: prior,
        ),
        throwsA(isA<SettlementServiceException>()),
      );
    });
  });

  group('BalanceService with settlements', () {
    test('8 & 11 & 12. partial settlement updates balances and simplified debts', () {
      final group = _makeGroup(memberIds: const ['ali', 'ahmed']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 1000,
          paidBy: 'ali',
          splits: const {'ali': 500, 'ahmed': 500},
        ),
      ];
      final settlements = [
        _makeSettlement(
          id: 's1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 200,
        ),
      ];

      final summary = balanceService.calculateGroupBalances(
        group: group,
        expenses: expenses,
        settlements: settlements,
      );

      expect(summary.totalExpensesMinor, 100000);
      expect(summary.totalSettlementsMinor, 20000);
      expect(_bal(summary, 'ali').netBalanceMinor, 30000);
      expect(_bal(summary, 'ahmed').netBalanceMinor, -30000);
      expect(summary.suggestions, hasLength(1));
      expect(summary.suggestions.first.fromUid, 'ahmed');
      expect(summary.suggestions.first.toUid, 'ali');
      expect(summary.suggestions.first.amountMinor, 30000);
      expect(summary.hasSettlementInconsistency, isFalse);
      _assertZeroSum(summary);
    });

    test('9. full settlement clears balances and simplified debts', () {
      final group = _makeGroup(memberIds: const ['ali', 'ahmed']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 500,
          paidBy: 'ali',
          splits: const {'ahmed': 500},
        ),
      ];
      final settlements = [
        _makeSettlement(
          id: 's1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 500,
        ),
      ];

      final summary = balanceService.calculateGroupBalances(
        group: group,
        expenses: expenses,
        settlements: settlements,
      );

      expect(summary.isSettled, isTrue);
      expect(summary.suggestions, isEmpty);
      expect(summary.outstandingMemberCount, 0);
      _assertZeroSum(summary);
    });

    test('10. multiple partial settlements accumulate accurately', () {
      final group = _makeGroup(memberIds: const ['ali', 'ahmed']);
      final expenses = [
        _makeExpense(
          id: 'e1',
          amount: 500.00,
          paidBy: 'ali',
          splits: const {'ahmed': 500.00},
        ),
      ];
      final settlements = [
        _makeSettlement(id: 's1', paidBy: 'ahmed', receivedBy: 'ali', amount: 150.25),
        _makeSettlement(id: 's2', paidBy: 'ahmed', receivedBy: 'ali', amount: 149.75),
        _makeSettlement(id: 's3', paidBy: 'ahmed', receivedBy: 'ali', amount: 100.00),
      ];

      final summary = balanceService.calculateGroupBalances(
        group: group,
        expenses: expenses,
        settlements: settlements,
      );

      expect(summary.totalSettlementsMinor, 40000);
      expect(_bal(summary, 'ali').netBalanceMinor, 10000);
      expect(_bal(summary, 'ahmed').netBalanceMinor, -10000);
      _assertZeroSum(summary);
    });

    test('16 & 17. different groups remain independent and mismatched currency settlements are excluded', () {
      final groupA = _makeGroup(id: 'gA', currencyCode: 'PKR', memberIds: const ['ali', 'ahmed']);
      final groupB = _makeGroup(id: 'gB', currencyCode: 'USD', memberIds: const ['ali', 'ahmed']);

      final expenses = [
        _makeExpense(id: 'e1', groupId: 'gA', amount: 500, currencyCode: 'PKR', paidBy: 'ali', splits: const {'ahmed': 500}),
      ];
      final settlements = [
        _makeSettlement(id: 's1', groupId: 'gA', paidBy: 'ahmed', receivedBy: 'ali', amount: 100, currencyCode: 'PKR'),
        _makeSettlement(id: 's2', groupId: 'gA', paidBy: 'ahmed', receivedBy: 'ali', amount: 50, currencyCode: 'USD'),
        _makeSettlement(id: 's3', groupId: 'gB', paidBy: 'ahmed', receivedBy: 'ali', amount: 25, currencyCode: 'USD'),
      ];

      final summaryA = balanceService.calculateGroupBalances(
        group: groupA,
        expenses: expenses,
        settlements: settlements,
      );
      final summaryB = balanceService.calculateGroupBalances(
        group: groupB,
        expenses: expenses,
        settlements: settlements,
      );

      expect(summaryA.totalSettlementsMinor, 10000);
      expect(summaryA.ignoredSettlementCurrencyMismatchCount, 1);
      expect(_bal(summaryA, 'ali').netBalanceMinor, 40000);

      expect(summaryB.totalExpensesMinor, 0);
      expect(summaryB.totalSettlementsMinor, 2500);
      _assertZeroSum(summaryA);
      _assertZeroSum(summaryB);
    });

    test('flags inconsistency cleanly when an expense deletion reverses prior settlement', () {
      final group = _makeGroup(memberIds: const ['ali', 'ahmed']);
      final settlements = [
        _makeSettlement(id: 's1', paidBy: 'ahmed', receivedBy: 'ali', amount: 200),
      ];

      final summary = balanceService.calculateGroupBalances(
        group: group,
        expenses: const [],
        settlements: settlements,
      );

      expect(summary.hasSettlementInconsistency, isTrue);
      expect(_bal(summary, 'ahmed').netBalanceMinor, 20000);
      expect(_bal(summary, 'ali').netBalanceMinor, -20000);
      _assertZeroSum(summary);
    });
  });
}
