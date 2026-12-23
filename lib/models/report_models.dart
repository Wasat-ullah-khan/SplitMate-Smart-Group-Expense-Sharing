import 'expense.dart';
import 'group.dart';

/// Supported report date filter presets for SplitMate Reports & Analytics.
enum ReportPeriod {
  thisMonth,
  lastMonth,
  last3Months,
  last6Months,
  thisYear,
  custom;

  String get label => switch (this) {
        ReportPeriod.thisMonth => 'This Month',
        ReportPeriod.lastMonth => 'Last Month',
        ReportPeriod.last3Months => 'Last 3 Months',
        ReportPeriod.last6Months => 'Last 6 Months',
        ReportPeriod.thisYear => 'This Year',
        ReportPeriod.custom => 'Custom Range',
      };
}

/// Inclusive calendar-day date range used for filtering expense reports.
class ReportDateRange {
  const ReportDateRange({
    required this.start,
    required this.end,
  });

  final DateTime start;
  final DateTime end;

  /// Returns true when [date] falls within `[start 00:00:00.000, end 23:59:59.999]`.
  bool contains(DateTime date) {
    final normalizedStart = DateTime(start.year, start.month, start.day);
    final normalizedEnd = DateTime(
      end.year,
      end.month,
      end.day,
      23,
      59,
      59,
      999,
    );
    return !date.isBefore(normalizedStart) && !date.isAfter(normalizedEnd);
  }
}

/// Resolves [period] into an inclusive [ReportDateRange].
///
/// Throws [ArgumentError] when [period] is [ReportPeriod.custom] and either
/// date is missing or [customStart] is after [customEnd].
ReportDateRange resolveReportDateRange(
  ReportPeriod period, {
  DateTime? now,
  DateTime? customStart,
  DateTime? customEnd,
}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);

  return switch (period) {
    ReportPeriod.thisMonth => ReportDateRange(
        start: DateTime(today.year, today.month, 1),
        end: today,
      ),
    ReportPeriod.lastMonth => ReportDateRange(
        start: DateTime(today.year, today.month - 1, 1),
        end: DateTime(today.year, today.month, 0),
      ),
    ReportPeriod.last3Months => ReportDateRange(
        start: DateTime(today.year, today.month - 2, 1),
        end: today,
      ),
    ReportPeriod.last6Months => ReportDateRange(
        start: DateTime(today.year, today.month - 5, 1),
        end: today,
      ),
    ReportPeriod.thisYear => ReportDateRange(
        start: DateTime(today.year, 1, 1),
        end: today,
      ),
    ReportPeriod.custom => _resolveCustomRange(customStart, customEnd),
  };
}

ReportDateRange _resolveCustomRange(DateTime? start, DateTime? end) {
  if (start == null || end == null) {
    throw ArgumentError('Both start and end dates are required for a custom range.');
  }
  final normalizedStart = DateTime(start.year, start.month, start.day);
  final normalizedEnd = DateTime(end.year, end.month, end.day);
  if (normalizedStart.isAfter(normalizedEnd)) {
    throw ArgumentError('Start date cannot be after end date.');
  }
  return ReportDateRange(start: normalizedStart, end: normalizedEnd);
}

/// Expense paired with its owning [Group] for report details and navigation.
class ReportExpenseItem {
  const ReportExpenseItem({
    required this.expense,
    required this.group,
  });

  final Expense expense;
  final Group group;
}

/// Aggregated spending for a single category and currency.
class CategorySpending {
  const CategorySpending({
    required this.category,
    required this.currencyCode,
    required this.totalMinor,
    required this.expenseCount,
    required this.percentage,
  });

  final String category;
  final String currencyCode;
  final int totalMinor;
  final int expenseCount;
  final double percentage;

  double get total => minorUnitsToAmount(totalMinor);
}

/// Aggregated spending for a single calendar month and currency.
class MonthlySpendingPoint {
  const MonthlySpendingPoint({
    required this.year,
    required this.month,
    required this.currencyCode,
    required this.totalMinor,
    required this.expenseCount,
  });

  final int year;
  final int month;
  final String currencyCode;
  final int totalMinor;
  final int expenseCount;

  double get total => minorUnitsToAmount(totalMinor);

  String get shortMonthLabel {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return months[month - 1];
  }

  String get monthLabel => '$shortMonthLabel $year';
}

/// Expense comparison summary for a single group within the reporting period.
class GroupSpendingSummary {
  const GroupSpendingSummary({
    required this.group,
    required this.currencyCode,
    required this.totalMinor,
    required this.expenseCount,
    this.highestExpense,
  });

  final Group group;
  final String currencyCode;
  final int totalMinor;
  final int expenseCount;
  final Expense? highestExpense;

  double get total => minorUnitsToAmount(totalMinor);
}

/// Per-currency expense report rollup. Never mixes amounts from different currencies.
class CurrencyReportSummary {
  const CurrencyReportSummary({
    required this.currencyCode,
    required this.totalExpensesMinor,
    required this.expenseCount,
    required this.highestExpense,
    required this.categoryBreakdown,
    required this.monthlyTrends,
    required this.groupComparison,
  });

  final String currencyCode;
  final int totalExpensesMinor;
  final int expenseCount;
  final ReportExpenseItem? highestExpense;
  final List<CategorySpending> categoryBreakdown;
  final List<MonthlySpendingPoint> monthlyTrends;
  final List<GroupSpendingSummary> groupComparison;

  int get averageExpenseMinor =>
      expenseCount > 0 ? (totalExpensesMinor / expenseCount).round() : 0;

  double get totalExpenses => minorUnitsToAmount(totalExpensesMinor);
  double get averageExpense => minorUnitsToAmount(averageExpenseMinor);
}

/// Complete report snapshot for a chosen period and optional currency filter.
class ExpenseReportData {
  const ExpenseReportData({
    required this.period,
    required this.dateRange,
    required this.selectedCurrency,
    required this.currencySummaries,
    required this.detailedExpenses,
  });

  final ReportPeriod period;
  final ReportDateRange dateRange;

  /// `null` means All Currencies.
  final String? selectedCurrency;
  final List<CurrencyReportSummary> currencySummaries;
  final List<ReportExpenseItem> detailedExpenses;

  int get totalExpenseCount => detailedExpenses.length;

  bool get isEmpty => totalExpenseCount == 0;
}
