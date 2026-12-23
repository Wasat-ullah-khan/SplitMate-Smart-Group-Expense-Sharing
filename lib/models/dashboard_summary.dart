import 'expense.dart';
import 'group.dart';
import 'group_balance.dart';
import 'settlement.dart';

/// Per-currency financial rollup for the signed-in user across all groups they
/// belong to. Amounts are stored in integer minor units (cents/paise) and are
/// never combined across different currencies.
class CurrencyFinancialSummary {
  const CurrencyFinancialSummary({
    required this.currencyCode,
    required this.totalExpensesMinor,
    required this.youOweMinor,
    required this.youAreOwedMinor,
    this.hasInconsistency = false,
  });

  final String currencyCode;
  final int totalExpensesMinor;
  final int youOweMinor;
  final int youAreOwedMinor;
  final bool hasInconsistency;

  /// Net position: positive means others owe the user, negative means the user
  /// owes others, and zero means settled.
  int get netBalanceMinor => youAreOwedMinor - youOweMinor;

  double get totalExpenses => minorUnitsToAmount(totalExpensesMinor);
  double get youOwe => minorUnitsToAmount(youOweMinor);
  double get youAreOwed => minorUnitsToAmount(youAreOwedMinor);
  double get netBalance => minorUnitsToAmount(netBalanceMinor);

  bool get hasActivity =>
      totalExpensesMinor > 0 || youOweMinor > 0 || youAreOwedMinor > 0;
}

/// An expense paired with its owning [Group] for dashboard display and navigation.
class RecentExpenseItem {
  const RecentExpenseItem({
    required this.expense,
    required this.group,
  });

  final Expense expense;
  final Group group;
}

/// An approved settlement paired with its owning [Group] for dashboard display
/// and navigation.
class RecentSettlementItem {
  const RecentSettlementItem({
    required this.settlement,
    required this.group,
  });

  final Settlement settlement;
  final Group group;
}

/// Complete real-time aggregated dashboard snapshot for the signed-in user.
class DashboardSummary {
  const DashboardSummary({
    required this.userUid,
    required this.groups,
    required this.currencySummaries,
    required this.recentExpenses,
    required this.recentSettlements,
    required this.groupSummaries,
    this.inconsistentGroupNames = const <String>[],
  });

  final String userUid;
  final List<Group> groups;
  final List<CurrencyFinancialSummary> currencySummaries;
  final List<RecentExpenseItem> recentExpenses;
  final List<RecentSettlementItem> recentSettlements;
  final Map<String, GroupBalanceSummary> groupSummaries;
  final List<String> inconsistentGroupNames;

  int get activeGroupCount => groups.length;

  /// Latest three groups ordered as provided by [GroupService].
  List<Group> get latestGroups =>
      groups.length <= 3 ? groups : groups.sublist(0, 3);

  bool get hasAccountingInconsistency => inconsistentGroupNames.isNotEmpty;

  bool get hasFinancialActivity =>
      currencySummaries.any((summary) => summary.hasActivity);
}

/// Emission from [DashboardService.watchDashboard] carrying loading status,
/// aggregated summary data, and any group-level or section-level error info.
class DashboardStreamState {
  const DashboardStreamState({
    this.isLoading = false,
    this.summary,
    this.groupsError,
    this.sectionWarnings = const <String>[],
  });

  final bool isLoading;
  final DashboardSummary? summary;
  final String? groupsError;
  final List<String> sectionWarnings;
}
