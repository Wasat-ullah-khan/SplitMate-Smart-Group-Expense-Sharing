import 'expense.dart';

/// Settlement status for a group member's net balance.
enum BalanceStatus {
  getsBack,
  owes,
  settled;

  /// Human-readable label shown on the Balance screen.
  String get label => switch (this) {
        BalanceStatus.getsBack => 'Gets back',
        BalanceStatus.owes => 'Owes',
        BalanceStatus.settled => 'Settled',
      };
}

/// Calculated balance breakdown for a single group member using integer minor
/// units (cents/paise) to avoid floating-point rounding errors.
class MemberBalance {
  const MemberBalance({
    required this.uid,
    required this.totalPaidMinor,
    required this.totalShareMinor,
    this.settlementsAdjustmentMinor = 0,
  });

  final String uid;
  final int totalPaidMinor;
  final int totalShareMinor;

  /// Net effect of recorded settlements in minor units: positive when this
  /// member sent settlement payments, negative when they received them.
  final int settlementsAdjustmentMinor;

  /// Expense-only net balance before applying settlements.
  int get expenseNetBalanceMinor => totalPaidMinor - totalShareMinor;

  /// Net balance in minor units: positive gets money back, negative owes money.
  int get netBalanceMinor =>
      (totalPaidMinor - totalShareMinor) + settlementsAdjustmentMinor;

  double get totalPaid => minorUnitsToAmount(totalPaidMinor);
  double get totalShare => minorUnitsToAmount(totalShareMinor);
  double get netBalance => minorUnitsToAmount(netBalanceMinor);

  BalanceStatus get status {
    final net = netBalanceMinor;
    if (net > 0) return BalanceStatus.getsBack;
    if (net < 0) return BalanceStatus.owes;
    return BalanceStatus.settled;
  }
}

/// A suggested transfer from a member who owes money to one who should receive
/// money. Suggestions are derived from current balances and are not persisted.
class DebtSuggestion {
  const DebtSuggestion({
    required this.fromUid,
    required this.toUid,
    required this.amountMinor,
  });

  final String fromUid;
  final String toUid;
  final int amountMinor;

  double get amount => minorUnitsToAmount(amountMinor);
}

/// Complete calculated balance summary for a single group.
class GroupBalanceSummary {
  const GroupBalanceSummary({
    required this.groupId,
    required this.currencyCode,
    required this.totalExpensesMinor,
    this.totalSettlementsMinor = 0,
    required this.memberBalances,
    required this.suggestions,
    this.ignoredCurrencyMismatchCount = 0,
    this.ignoredSettlementCurrencyMismatchCount = 0,
    this.hasSettlementInconsistency = false,
  });

  final String groupId;
  final String currencyCode;
  final int totalExpensesMinor;
  final int totalSettlementsMinor;
  final List<MemberBalance> memberBalances;
  final List<DebtSuggestion> suggestions;
  final int ignoredCurrencyMismatchCount;
  final int ignoredSettlementCurrencyMismatchCount;

  /// True when an expense edit or deletion caused previously recorded
  /// settlements to push at least one member past zero in the opposite
  /// direction. Balances remain exact and zero-sum; the UI surfaces a warning.
  final bool hasSettlementInconsistency;

  double get totalExpenses => minorUnitsToAmount(totalExpensesMinor);
  double get totalSettlements => minorUnitsToAmount(totalSettlementsMinor);

  /// Number of members whose net balance is non-zero.
  int get outstandingMemberCount =>
      memberBalances.where((b) => b.netBalanceMinor != 0).length;

  /// Sum of all positive net balances in minor units.
  int get totalPositiveMinor {
    var sum = 0;
    for (final balance in memberBalances) {
      if (balance.netBalanceMinor > 0) {
        sum += balance.netBalanceMinor;
      }
    }
    return sum;
  }

  /// Absolute sum of all negative net balances in minor units.
  int get totalNegativeMinor {
    var sum = 0;
    for (final balance in memberBalances) {
      if (balance.netBalanceMinor < 0) {
        sum += -balance.netBalanceMinor;
      }
    }
    return sum;
  }

  /// Sum of all suggested transfer amounts in minor units.
  int get totalSuggestedMinor {
    var sum = 0;
    for (final suggestion in suggestions) {
      sum += suggestion.amountMinor;
    }
    return sum;
  }

  /// True when every member has a zero balance and no transfers are needed.
  bool get isSettled => outstandingMemberCount == 0 && suggestions.isEmpty;
}
