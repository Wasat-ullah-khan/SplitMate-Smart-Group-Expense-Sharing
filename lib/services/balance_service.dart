import '../models/expense.dart';
import '../models/group.dart';
import '../models/group_balance.dart';

/// Pure calculation service for per-group member balances and simplified debt
/// suggestions. All arithmetic is performed in integer minor units (cents/paise).
class BalanceService {
  const BalanceService();

  /// Calculates each member's total paid, total share, net balance, and
  /// suggested transfers for [group] from its current [expenses].
  ///
  /// - Only expenses belonging to [group.id] (or with an empty `groupId`) are
  ///   included so different groups remain strictly independent.
  /// - Expenses whose currency does not match [group.currencyCode] are excluded
  ///   and counted in [GroupBalanceSummary.ignoredCurrencyMismatchCount] so
  ///   different currencies are never combined.
  /// - Includes the group creator and all current members even if they have no
  ///   expenses.
  /// - Credits `paidBy` for the full expense amount even when the payer is not
  ///   listed as a participant in `splits`.
  GroupBalanceSummary calculateGroupBalances({
    required Group group,
    required List<Expense> expenses,
  }) {
    final normalizedGroupId = group.id.trim();
    final groupCurrency = group.currencyCode.trim().toUpperCase();

    final orderedUids = <String>[];
    final paidMinor = <String, int>{};
    final shareMinor = <String, int>{};

    void ensureMember(String rawUid) {
      final uid = rawUid.trim();
      if (uid.isEmpty) return;
      if (!paidMinor.containsKey(uid)) {
        orderedUids.add(uid);
        paidMinor[uid] = 0;
        shareMinor[uid] = 0;
      }
    }

    // Include the group creator and all current members (even with 0 expenses).
    ensureMember(group.createdBy);
    for (final uid in group.memberIds) {
      ensureMember(uid);
    }

    var totalExpensesMinor = 0;
    var ignoredCurrencyMismatchCount = 0;

    for (final expense in expenses) {
      final expenseGroupId = expense.groupId.trim();
      if (expenseGroupId.isNotEmpty &&
          normalizedGroupId.isNotEmpty &&
          expenseGroupId != normalizedGroupId) {
        continue;
      }

      final expenseCurrency = expense.currencyCode.trim().toUpperCase();
      if (expenseCurrency != groupCurrency) {
        ignoredCurrencyMismatchCount++;
        continue;
      }

      final expenseAmountMinor = amountToMinorUnits(expense.amount);
      totalExpensesMinor += expenseAmountMinor;

      final payerUid = expense.paidBy.trim();
      if (payerUid.isNotEmpty) {
        ensureMember(payerUid);
        paidMinor[payerUid] = (paidMinor[payerUid] ?? 0) + expenseAmountMinor;
      }

      for (final entry in expense.splits.entries) {
        final participantUid = entry.key.trim();
        if (participantUid.isEmpty) continue;
        ensureMember(participantUid);
        final shareCents = amountToMinorUnits(entry.value);
        shareMinor[participantUid] =
            (shareMinor[participantUid] ?? 0) + shareCents;
      }
    }

    final memberBalances = orderedUids
        .map(
          (uid) => MemberBalance(
            uid: uid,
            totalPaidMinor: paidMinor[uid] ?? 0,
            totalShareMinor: shareMinor[uid] ?? 0,
          ),
        )
        .toList(growable: false);

    final suggestions = simplifyDebts(memberBalances);

    return GroupBalanceSummary(
      groupId: normalizedGroupId,
      currencyCode: groupCurrency,
      totalExpensesMinor: totalExpensesMinor,
      memberBalances: List<MemberBalance>.unmodifiable(memberBalances),
      suggestions: List<DebtSuggestion>.unmodifiable(suggestions),
      ignoredCurrencyMismatchCount: ignoredCurrencyMismatchCount,
    );
  }

  /// Converts member net balances into deterministic suggested transfers using
  /// a greedy matching strategy (largest remaining debtor pays largest
  /// remaining creditor).
  ///
  /// Guarantees:
  /// - Only members with negative balances pay.
  /// - Only members with positive balances receive.
  /// - No transfer exceeds either member's remaining balance.
  /// - Zero-value transfers are omitted.
  /// - Total suggested transfers equal total outstanding debt when net balances
  ///   sum to zero.
  ///
  /// This reduces unnecessary transfers in common cases without claiming to
  /// always find the mathematically minimum possible number of transactions.
  List<DebtSuggestion> simplifyDebts(List<MemberBalance> balances) {
    final debtors = <_MutableBalance>[];
    final creditors = <_MutableBalance>[];

    for (final balance in balances) {
      final net = balance.netBalanceMinor;
      if (net < 0) {
        debtors.add(_MutableBalance(uid: balance.uid, amountMinor: -net));
      } else if (net > 0) {
        creditors.add(_MutableBalance(uid: balance.uid, amountMinor: net));
      }
    }

    // Deterministic ordering: largest remaining amount first, then UID ascending.
    debtors.sort(_compareDescending);
    creditors.sort(_compareDescending);

    final suggestions = <DebtSuggestion>[];
    var debtorIndex = 0;
    var creditorIndex = 0;

    while (debtorIndex < debtors.length && creditorIndex < creditors.length) {
      final debtor = debtors[debtorIndex];
      final creditor = creditors[creditorIndex];

      final transferMinor = debtor.amountMinor < creditor.amountMinor
          ? debtor.amountMinor
          : creditor.amountMinor;

      if (transferMinor > 0) {
        suggestions.add(
          DebtSuggestion(
            fromUid: debtor.uid,
            toUid: creditor.uid,
            amountMinor: transferMinor,
          ),
        );
        debtor.amountMinor -= transferMinor;
        creditor.amountMinor -= transferMinor;
      }

      if (debtor.amountMinor == 0) {
        debtorIndex++;
      }
      if (creditor.amountMinor == 0) {
        creditorIndex++;
      }
    }

    return suggestions;
  }

  static int _compareDescending(_MutableBalance a, _MutableBalance b) {
    final amountComparison = b.amountMinor.compareTo(a.amountMinor);
    if (amountComparison != 0) return amountComparison;
    return a.uid.compareTo(b.uid);
  }
}

class _MutableBalance {
  _MutableBalance({
    required this.uid,
    required this.amountMinor,
  });

  final String uid;
  int amountMinor;
}
