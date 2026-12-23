import '../models/expense.dart';
import '../models/group.dart';
import '../models/report_models.dart';
import 'expense_service.dart';
import 'group_service.dart';

/// Read-only reporting and analytics service.
///
/// Always calculates from original Firestore expense records without modifying
/// expenses, groups, balances, settlements, or `accountingRevision`. Never
/// combines amounts across different currencies.
class ReportService {
  const ReportService();

  /// Fetches the authenticated user's member groups and their expenses using
  /// existing [GroupService] and [ExpenseService] methods.
  Future<({List<Group> groups, Map<String, List<Expense>> expensesByGroup})>
      fetchUserReportInputs({
    required GroupService groupService,
    required ExpenseService expenseService,
  }) async {
    final groups = await groupService.getUserGroups();
    final expensesByGroup = <String, List<Expense>>{};

    for (final group in groups) {
      expensesByGroup[group.id] = await expenseService.getGroupExpenses(group.id);
    }

    return (groups: groups, expensesByGroup: expensesByGroup);
  }

  /// Purely builds an [ExpenseReportData] for [period] and optional
  /// [selectedCurrency] (`null` = All Currencies).
  ExpenseReportData buildReport({
    required String currentUid,
    required List<Group> groups,
    required Map<String, List<Expense>> expensesByGroup,
    required ReportPeriod period,
    String? selectedCurrency,
    DateTime? now,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    final uid = currentUid.trim();
    final dateRange = resolveReportDateRange(
      period,
      now: now,
      customStart: customStart,
      customEnd: customEnd,
    );

    final normalizedFilterCurrency =
        selectedCurrency != null && selectedCurrency.trim().isNotEmpty
            ? selectedCurrency.trim().toUpperCase()
            : null;

    final memberGroups = groups.where((g) {
      if (uid.isEmpty || !g.memberIds.contains(uid)) return false;
      if (normalizedFilterCurrency != null &&
          g.currencyCode.trim().toUpperCase() != normalizedFilterCurrency) {
        return false;
      }
      return true;
    }).toList(growable: false);

    final groupsByCurrency = <String, List<Group>>{};
    final matchedByCurrency = <String, List<ReportExpenseItem>>{};
    final allDetailed = <ReportExpenseItem>[];

    for (final group in memberGroups) {
      final currency = group.currencyCode.trim().toUpperCase();
      groupsByCurrency.putIfAbsent(currency, () => <Group>[]).add(group);

      final rawExpenses = expensesByGroup[group.id] ?? const <Expense>[];
      for (final expense in rawExpenses) {
        final expGroupId = expense.groupId.trim();
        if (expGroupId.isNotEmpty &&
            group.id.trim().isNotEmpty &&
            expGroupId != group.id.trim()) {
          continue;
        }
        if (expense.currencyCode.trim().toUpperCase() != currency) {
          continue;
        }
        final timestamp = expense.createdAt ?? expense.updatedAt;
        if (timestamp == null || !dateRange.contains(timestamp)) {
          continue;
        }
        final item = ReportExpenseItem(expense: expense, group: group);
        matchedByCurrency
            .putIfAbsent(currency, () => <ReportExpenseItem>[])
            .add(item);
        allDetailed.add(item);
      }
    }

    allDetailed.sort(_compareNewestFirst);

    final currenciesToBuild = normalizedFilterCurrency != null
        ? <String>[
            if (groupsByCurrency.containsKey(normalizedFilterCurrency) ||
                matchedByCurrency.containsKey(normalizedFilterCurrency))
              normalizedFilterCurrency,
          ]
        : (groupsByCurrency.keys.toList(growable: false)
          ..sort(_compareCurrencyCode));

    final monthBuckets = _buildMonthBuckets(dateRange);
    final currencySummaries = <CurrencyReportSummary>[];

    for (final currency in currenciesToBuild) {
      final items = matchedByCurrency[currency] ?? const <ReportExpenseItem>[];
      final currencyGroups = groupsByCurrency[currency] ?? const <Group>[];

      var totalMinor = 0;
      ReportExpenseItem? highestItem;
      var highestMinor = -1;

      final catTotalsMinor = <String, int>{};
      final catCounts = <String, int>{};
      final monthTotalsMinor = <String, int>{};
      final monthCounts = <String, int>{};
      final groupTotalsMinor = <String, int>{};
      final groupCounts = <String, int>{};
      final groupHighest = <String, Expense>{};
      final groupHighestMinor = <String, int>{};

      for (final item in items) {
        final expense = item.expense;
        final amountMinor = amountToMinorUnits(expense.amount);
        totalMinor += amountMinor;

        if (amountMinor > highestMinor) {
          highestMinor = amountMinor;
          highestItem = item;
        }

        final category = expense.category.trim().isNotEmpty
            ? expense.category.trim()
            : 'Other';
        catTotalsMinor[category] = (catTotalsMinor[category] ?? 0) + amountMinor;
        catCounts[category] = (catCounts[category] ?? 0) + 1;

        final timestamp = expense.createdAt ?? expense.updatedAt!;
        final mKey = '${timestamp.year}-${timestamp.month}';
        monthTotalsMinor[mKey] = (monthTotalsMinor[mKey] ?? 0) + amountMinor;
        monthCounts[mKey] = (monthCounts[mKey] ?? 0) + 1;

        final gId = item.group.id;
        groupTotalsMinor[gId] = (groupTotalsMinor[gId] ?? 0) + amountMinor;
        groupCounts[gId] = (groupCounts[gId] ?? 0) + 1;
        if (amountMinor > (groupHighestMinor[gId] ?? -1)) {
          groupHighestMinor[gId] = amountMinor;
          groupHighest[gId] = expense;
        }
      }

      final categories = catTotalsMinor.entries.map((entry) {
        final pct = totalMinor > 0 ? (entry.value / totalMinor) * 100.0 : 0.0;
        return CategorySpending(
          category: entry.key,
          currencyCode: currency,
          totalMinor: entry.value,
          expenseCount: catCounts[entry.key] ?? 0,
          percentage: pct,
        );
      }).toList(growable: false)
        ..sort((a, b) {
          final cmp = b.totalMinor.compareTo(a.totalMinor);
          if (cmp != 0) return cmp;
          return a.category.compareTo(b.category);
        });

      final monthlyTrends = monthBuckets
          .map(
            (m) => MonthlySpendingPoint(
              year: m.year,
              month: m.month,
              currencyCode: currency,
              totalMinor: monthTotalsMinor['${m.year}-${m.month}'] ?? 0,
              expenseCount: monthCounts['${m.year}-${m.month}'] ?? 0,
            ),
          )
          .toList(growable: false);

      final groupComparison = currencyGroups
          .map(
            (g) => GroupSpendingSummary(
              group: g,
              currencyCode: currency,
              totalMinor: groupTotalsMinor[g.id] ?? 0,
              expenseCount: groupCounts[g.id] ?? 0,
              highestExpense: groupHighest[g.id],
            ),
          )
          .toList(growable: false)
        ..sort((a, b) {
          final cmp = b.totalMinor.compareTo(a.totalMinor);
          if (cmp != 0) return cmp;
          return a.group.name.toLowerCase().compareTo(b.group.name.toLowerCase());
        });

      currencySummaries.add(
        CurrencyReportSummary(
          currencyCode: currency,
          totalExpensesMinor: totalMinor,
          expenseCount: items.length,
          highestExpense: highestItem,
          categoryBreakdown: List<CategorySpending>.unmodifiable(categories),
          monthlyTrends: List<MonthlySpendingPoint>.unmodifiable(monthlyTrends),
          groupComparison:
              List<GroupSpendingSummary>.unmodifiable(groupComparison),
        ),
      );
    }

    return ExpenseReportData(
      period: period,
      dateRange: dateRange,
      selectedCurrency: normalizedFilterCurrency,
      currencySummaries:
          List<CurrencyReportSummary>.unmodifiable(currencySummaries),
      detailedExpenses: List<ReportExpenseItem>.unmodifiable(allDetailed),
    );
  }

  List<({int year, int month})> _buildMonthBuckets(ReportDateRange range) {
    final buckets = <({int year, int month})>[];
    var cursor = DateTime(range.start.year, range.start.month, 1);
    final endCursor = DateTime(range.end.year, range.end.month, 1);
    while (!cursor.isAfter(endCursor)) {
      buckets.add((year: cursor.year, month: cursor.month));
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    return buckets;
  }

  static int _compareNewestFirst(ReportExpenseItem a, ReportExpenseItem b) {
    final aDate = a.expense.createdAt ?? a.expense.updatedAt;
    final bDate = b.expense.createdAt ?? b.expense.updatedAt;
    if (aDate != null && bDate != null) {
      final cmp = bDate.compareTo(aDate);
      if (cmp != 0) return cmp;
    } else if (aDate != null) {
      return -1;
    } else if (bDate != null) {
      return 1;
    }
    return b.expense.id.compareTo(a.expense.id);
  }

  static int _compareCurrencyCode(String a, String b) {
    final aIdx = kSupportedCurrencies.indexWhere((c) => c.code == a);
    final bIdx = kSupportedCurrencies.indexWhere((c) => c.code == b);
    if (aIdx != -1 && bIdx != -1) return aIdx.compareTo(bIdx);
    if (aIdx != -1) return -1;
    if (bIdx != -1) return 1;
    return a.compareTo(b);
  }
}
