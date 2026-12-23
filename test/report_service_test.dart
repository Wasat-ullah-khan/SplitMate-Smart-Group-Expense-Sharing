import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/report_models.dart';
import 'package:splitmate/services/report_service.dart';

Group _makeGroup({
  required String id,
  required String name,
  String currencyCode = 'PKR',
  List<String> memberIds = const ['ali', 'ahmed'],
}) {
  return Group(
    id: id,
    name: name,
    currencyCode: currencyCode,
    createdBy: memberIds.first,
    memberIds: memberIds,
  );
}

Expense _makeExpense({
  required String id,
  required String groupId,
  required String title,
  required double amount,
  String currencyCode = 'PKR',
  String category = 'Food',
  required DateTime createdAt,
}) {
  return Expense(
    id: id,
    groupId: groupId,
    title: title,
    amount: amount,
    currencyCode: currencyCode,
    category: category,
    paidBy: 'ali',
    participantIds: const ['ali', 'ahmed'],
    splitType: ExpenseSplitType.equal,
    splits: calculateEqualSplits(
      totalAmount: amount,
      participantIds: const ['ali', 'ahmed'],
    ),
    createdBy: 'ali',
    createdAt: createdAt,
  );
}

void main() {
  const service = ReportService();
  final fixedNow = DateTime(2026, 12, 23);

  group('resolveReportDateRange', () {
    test('1. This Month range starts on 1st of current month until today', () {
      final range = resolveReportDateRange(ReportPeriod.thisMonth, now: fixedNow);
      expect(range.start, DateTime(2026, 12, 1));
      expect(range.end, DateTime(2026, 12, 23));
    });

    test('2. Last Month covers complete previous calendar month', () {
      final range = resolveReportDateRange(ReportPeriod.lastMonth, now: fixedNow);
      expect(range.start, DateTime(2026, 11, 1));
      expect(range.end, DateTime(2026, 11, 30));
    });

    test('3. Last 3 Months covers previous 2 months plus current month', () {
      final range = resolveReportDateRange(ReportPeriod.last3Months, now: fixedNow);
      expect(range.start, DateTime(2026, 10, 1));
      expect(range.end, DateTime(2026, 12, 23));
    });

    test('4. Last 6 Months covers previous 5 months plus current month', () {
      final range = resolveReportDateRange(ReportPeriod.last6Months, now: fixedNow);
      expect(range.start, DateTime(2026, 7, 1));
      expect(range.end, DateTime(2026, 12, 23));
    });

    test('5. This Year covers Jan 1 through today', () {
      final range = resolveReportDateRange(ReportPeriod.thisYear, now: fixedNow);
      expect(range.start, DateTime(2026, 1, 1));
      expect(range.end, DateTime(2026, 12, 23));
    });

    test('6. Custom Range returns normalized inclusive boundaries', () {
      final range = resolveReportDateRange(
        ReportPeriod.custom,
        customStart: DateTime(2026, 10, 5),
        customEnd: DateTime(2026, 10, 20),
      );
      expect(range.start, DateTime(2026, 10, 5));
      expect(range.end, DateTime(2026, 10, 20));
      expect(range.contains(DateTime(2026, 10, 5, 0, 0)), isTrue);
      expect(range.contains(DateTime(2026, 10, 20, 23, 59)), isTrue);
      expect(range.contains(DateTime(2026, 10, 21)), isFalse);
    });

    test('7. Invalid custom range throws ArgumentError', () {
      expect(
        () => resolveReportDateRange(
          ReportPeriod.custom,
          customStart: DateTime(2026, 12, 20),
          customEnd: DateTime(2026, 12, 10),
        ),
        throwsArgumentError,
      );
      expect(
        () => resolveReportDateRange(ReportPeriod.custom),
        throwsArgumentError,
      );
    });
  });

  group('ReportService.buildReport', () {
    final gPkr1 = _makeGroup(id: 'p1', name: 'Flat', currencyCode: 'PKR');
    final gPkr2 = _makeGroup(id: 'p2', name: 'Friends', currencyCode: 'PKR');
    final gUsd = _makeGroup(id: 'u1', name: 'Cloud', currencyCode: 'USD');
    final gOther = _makeGroup(
      id: 'x1',
      name: 'Other Group',
      currencyCode: 'PKR',
      memberIds: const ['bilal', 'sara'],
    );

    final expensesByGroup = {
      'p1': [
        _makeExpense(
          id: 'e1',
          groupId: 'p1',
          title: 'Rent',
          amount: 1000,
          category: 'Rent',
          createdAt: DateTime(2026, 12, 10),
        ),
        _makeExpense(
          id: 'e2',
          groupId: 'p1',
          title: 'Old Rent',
          amount: 900,
          category: 'Rent',
          createdAt: DateTime(2026, 10, 15),
        ),
      ],
      'p2': [
        _makeExpense(
          id: 'e3',
          groupId: 'p2',
          title: 'Dinner',
          amount: 500,
          category: 'Food',
          createdAt: DateTime(2026, 12, 20),
        ),
        _makeExpense(
          id: 'e4',
          groupId: 'p2',
          title: 'Tea',
          amount: 500,
          category: 'Food',
          createdAt: DateTime(2026, 12, 22),
        ),
      ],
      'u1': [
        _makeExpense(
          id: 'e5',
          groupId: 'u1',
          title: 'API Plan',
          amount: 40,
          currencyCode: 'USD',
          category: 'Bills',
          createdAt: DateTime(2026, 12, 18),
        ),
      ],
      'x1': [
        _makeExpense(
          id: 'e6',
          groupId: 'x1',
          title: 'Not Mine',
          amount: 9999,
          createdAt: DateTime(2026, 12, 15),
        ),
      ],
    };

    test('8-16. calculates totals, averages, highest, categories, monthly trends, groups, and separates currencies', () {
      final report = service.buildReport(
        currentUid: 'ali',
        groups: [gPkr1, gPkr2, gUsd, gOther],
        expensesByGroup: expensesByGroup,
        period: ReportPeriod.last3Months,
        now: fixedNow,
      );

      // Unrelated group excluded, 5 expenses matched
      expect(report.totalExpenseCount, 5);
      expect(report.currencySummaries, hasLength(2));

      final pkr = report.currencySummaries[0];
      expect(pkr.currencyCode, 'PKR');
      // 1000 + 900 + 500 + 500 = 2900
      expect(pkr.totalExpensesMinor, 290000);
      expect(pkr.expenseCount, 4);
      expect(pkr.averageExpenseMinor, 72500);
      expect(pkr.highestExpense!.expense.id, 'e1');

      // Categories: Rent 1900 (~65.52%), Food 1000 (~34.48%)
      expect(pkr.categoryBreakdown, hasLength(2));
      expect(pkr.categoryBreakdown[0].category, 'Rent');
      expect(pkr.categoryBreakdown[0].totalMinor, 190000);
      expect(pkr.categoryBreakdown[0].percentage, closeTo(65.517, 0.01));
      expect(pkr.categoryBreakdown[1].category, 'Food');
      expect(pkr.categoryBreakdown[1].totalMinor, 100000);
      expect(pkr.categoryBreakdown[1].percentage, closeTo(34.482, 0.01));

      // Monthly trend buckets: Oct=900, Nov=0, Dec=2000
      expect(pkr.monthlyTrends, hasLength(3));
      expect(pkr.monthlyTrends[0].month, 10);
      expect(pkr.monthlyTrends[0].totalMinor, 90000);
      expect(pkr.monthlyTrends[1].month, 11);
      expect(pkr.monthlyTrends[1].totalMinor, 0);
      expect(pkr.monthlyTrends[2].month, 12);
      expect(pkr.monthlyTrends[2].totalMinor, 200000);

      // Group comparison: Flat=1900, Friends=1000
      expect(pkr.groupComparison, hasLength(2));
      expect(pkr.groupComparison[0].group.id, 'p1');
      expect(pkr.groupComparison[0].totalMinor, 190000);
      expect(pkr.groupComparison[1].group.id, 'p2');
      expect(pkr.groupComparison[1].totalMinor, 100000);

      // USD separated completely
      final usd = report.currencySummaries[1];
      expect(usd.currencyCode, 'USD');
      expect(usd.totalExpensesMinor, 4000);
      expect(usd.expenseCount, 1);
      expect(usd.highestExpense!.expense.id, 'e5');

      // Detailed expenses sorted newest first
      expect(
        report.detailedExpenses.map((e) => e.expense.id).toList(),
        ['e4', 'e3', 'e5', 'e1', 'e2'],
      );
    });

    test('filters strictly by selected currency and excludes out-of-range expenses', () {
      final report = service.buildReport(
        currentUid: 'ali',
        groups: [gPkr1, gPkr2, gUsd],
        expensesByGroup: expensesByGroup,
        period: ReportPeriod.thisMonth,
        selectedCurrency: 'PKR',
        now: fixedNow,
      );

      expect(report.currencySummaries, hasLength(1));
      expect(report.currencySummaries.single.currencyCode, 'PKR');
      // e2 from October excluded
      expect(report.totalExpenseCount, 3);
      expect(report.currencySummaries.single.totalExpensesMinor, 200000);
    });

    test('17. returns empty report cleanly when no expenses match', () {
      final report = service.buildReport(
        currentUid: 'ali',
        groups: [gPkr1],
        expensesByGroup: expensesByGroup,
        period: ReportPeriod.lastMonth,
        now: fixedNow,
      );

      expect(report.isEmpty, isTrue);
      expect(report.totalExpenseCount, 0);
      expect(report.detailedExpenses, isEmpty);
      expect(report.currencySummaries.single.averageExpenseMinor, 0);
      expect(report.currencySummaries.single.highestExpense, isNull);
    });
  });
}
