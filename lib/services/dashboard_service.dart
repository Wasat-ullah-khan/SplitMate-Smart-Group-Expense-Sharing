import 'dart:async';

import '../models/dashboard_summary.dart';
import '../models/expense.dart';
import '../models/group.dart';
import '../models/group_balance.dart';
import '../models/settlement.dart';
import 'balance_service.dart';
import 'expense_service.dart';
import 'group_service.dart';
import 'settlement_service.dart';

/// Aggregates real-time group, expense, approved-settlement, and personal
/// balance data across all groups the signed-in user belongs to.
///
/// Reuses [BalanceService] for all balance calculations and never persists
/// calculated totals to Firestore or combines different currencies.
class DashboardService {
  const DashboardService({
    this.balanceService = const BalanceService(),
  });

  static const int maxRecentItems = 5;

  final BalanceService balanceService;

  /// Pure aggregation building a [DashboardSummary] from the user's current
  /// [groups] and per-group [expensesByGroup] / [settlementsByGroup] lists.
  DashboardSummary buildSummary({
    required String currentUid,
    required List<Group> groups,
    required Map<String, List<Expense>> expensesByGroup,
    required Map<String, List<Settlement>> settlementsByGroup,
  }) {
    final uid = currentUid.trim();
    final memberGroups = groups
        .where((group) => uid.isNotEmpty && group.memberIds.contains(uid))
        .toList(growable: false);

    final totalExpensesByCurrency = <String, int>{};
    final youOweByCurrency = <String, int>{};
    final youAreOwedByCurrency = <String, int>{};
    final inconsistencyByCurrency = <String, bool>{};
    final inconsistentGroupNames = <String>[];
    final groupSummaries = <String, GroupBalanceSummary>{};
    final allExpenses = <RecentExpenseItem>[];
    final allSettlements = <RecentSettlementItem>[];

    for (final group in memberGroups) {
      final groupId = group.id.trim();
      final groupCurrency = group.currencyCode.trim().toUpperCase();
      final groupExpenses = expensesByGroup[group.id] ?? const <Expense>[];
      final groupSettlements =
          settlementsByGroup[group.id] ?? const <Settlement>[];

      final groupSummary = balanceService.calculateGroupBalances(
        group: group,
        expenses: groupExpenses,
        settlements: groupSettlements,
      );
      groupSummaries[group.id] = groupSummary;

      totalExpensesByCurrency[groupCurrency] =
          (totalExpensesByCurrency[groupCurrency] ?? 0) +
              groupSummary.totalExpensesMinor;

      if (groupSummary.hasSettlementInconsistency) {
        inconsistencyByCurrency[groupCurrency] = true;
        inconsistentGroupNames.add(group.name);
      }

      MemberBalance? myBalance;
      for (final balance in groupSummary.memberBalances) {
        if (balance.uid == uid) {
          myBalance = balance;
          break;
        }
      }
      if (myBalance != null) {
        if (myBalance.netBalanceMinor < 0) {
          youOweByCurrency[groupCurrency] =
              (youOweByCurrency[groupCurrency] ?? 0) +
                  (-myBalance.netBalanceMinor);
        } else if (myBalance.netBalanceMinor > 0) {
          youAreOwedByCurrency[groupCurrency] =
              (youAreOwedByCurrency[groupCurrency] ?? 0) +
                  myBalance.netBalanceMinor;
        }
      }

      for (final expense in groupExpenses) {
        final expGroupId = expense.groupId.trim();
        if (expGroupId.isNotEmpty &&
            groupId.isNotEmpty &&
            expGroupId != groupId) {
          continue;
        }
        if (expense.currencyCode.trim().toUpperCase() != groupCurrency) {
          continue;
        }
        allExpenses.add(RecentExpenseItem(expense: expense, group: group));
      }

      for (final settlement in groupSettlements) {
        if (settlement.status != SettlementStatus.approved) {
          continue;
        }
        final setGroupId = settlement.groupId.trim();
        if (setGroupId.isNotEmpty &&
            groupId.isNotEmpty &&
            setGroupId != groupId) {
          continue;
        }
        if (settlement.currencyCode.trim().toUpperCase() != groupCurrency) {
          continue;
        }
        allSettlements.add(
          RecentSettlementItem(settlement: settlement, group: group),
        );
      }
    }

    allExpenses.sort((a, b) {
      final aDate = a.expense.createdAt ?? a.expense.updatedAt;
      final bDate = b.expense.createdAt ?? b.expense.updatedAt;
      if (aDate != null && bDate != null) {
        final dateCmp = bDate.compareTo(aDate);
        if (dateCmp != 0) return dateCmp;
      } else if (aDate != null) {
        return -1;
      } else if (bDate != null) {
        return 1;
      }
      return b.expense.id.compareTo(a.expense.id);
    });

    allSettlements.sort((a, b) {
      final aDate = a.settlement.createdAt;
      final bDate = b.settlement.createdAt;
      if (aDate != null && bDate != null) {
        final dateCmp = bDate.compareTo(aDate);
        if (dateCmp != 0) return dateCmp;
      } else if (aDate != null) {
        return -1;
      } else if (bDate != null) {
        return 1;
      }
      return b.settlement.id.compareTo(a.settlement.id);
    });

    final allCurrencies = <String>{
      ...totalExpensesByCurrency.keys,
      ...youOweByCurrency.keys,
      ...youAreOwedByCurrency.keys,
      ...inconsistencyByCurrency.keys,
    };

    final orderedCurrencies = allCurrencies.toList(growable: false)
      ..sort((a, b) {
        final aIdx = kSupportedCurrencies.indexWhere((c) => c.code == a);
        final bIdx = kSupportedCurrencies.indexWhere((c) => c.code == b);
        if (aIdx != -1 && bIdx != -1) return aIdx.compareTo(bIdx);
        if (aIdx != -1) return -1;
        if (bIdx != -1) return 1;
        return a.compareTo(b);
      });

    final currencySummaries = orderedCurrencies
        .map(
          (code) => CurrencyFinancialSummary(
            currencyCode: code,
            totalExpensesMinor: totalExpensesByCurrency[code] ?? 0,
            youOweMinor: youOweByCurrency[code] ?? 0,
            youAreOwedMinor: youAreOwedByCurrency[code] ?? 0,
            hasInconsistency: inconsistencyByCurrency[code] ?? false,
          ),
        )
        .where((s) => s.hasActivity || s.hasInconsistency)
        .toList(growable: false);

    return DashboardSummary(
      userUid: uid,
      groups: List<Group>.unmodifiable(memberGroups),
      currencySummaries:
          List<CurrencyFinancialSummary>.unmodifiable(currencySummaries),
      recentExpenses: List<RecentExpenseItem>.unmodifiable(
        allExpenses.length > maxRecentItems
            ? allExpenses.sublist(0, maxRecentItems)
            : allExpenses,
      ),
      recentSettlements: List<RecentSettlementItem>.unmodifiable(
        allSettlements.length > maxRecentItems
            ? allSettlements.sublist(0, maxRecentItems)
            : allSettlements,
      ),
      groupSummaries:
          Map<String, GroupBalanceSummary>.unmodifiable(groupSummaries),
      inconsistentGroupNames:
          List<String>.unmodifiable(inconsistentGroupNames),
    );
  }

  /// Watches the signed-in user's groups and fans out one expense stream and
  /// one approved-settlement stream per active group. Cleans up removed group
  /// subscriptions automatically and cancels all subscriptions on [onCancel].
  Stream<DashboardStreamState> watchDashboard({
    required String currentUid,
    required GroupService groupService,
    required ExpenseService expenseService,
    required SettlementService settlementService,
  }) {
    final uid = currentUid.trim();
    StreamSubscription<List<Group>>? groupsSub;
    final expenseSubs = <String, StreamSubscription<List<Expense>>>{};
    final settlementSubs = <String, StreamSubscription<List<Settlement>>>{};
    final expensesByGroup = <String, List<Expense>>{};
    final settlementsByGroup = <String, List<Settlement>>{};
    final loadedExpenses = <String>{};
    final loadedSettlements = <String>{};
    final expenseErrors = <String, String>{};
    final settlementErrors = <String, String>{};
    var currentGroups = <Group>[];
    var isDisposed = false;

    late final StreamController<DashboardStreamState> controller;

    void emitState({String? groupsError}) {
      if (isDisposed || controller.isClosed) return;

      if (groupsError != null) {
        controller.add(
          DashboardStreamState(
            isLoading: false,
            groupsError: groupsError,
          ),
        );
        return;
      }

      final allReady = currentGroups.every(
        (g) =>
            loadedExpenses.contains(g.id) && loadedSettlements.contains(g.id),
      );

      if (!allReady) {
        controller.add(const DashboardStreamState(isLoading: true));
        return;
      }

      final warnings = <String>[
        ...expenseErrors.values,
        ...settlementErrors.values,
      ];

      controller.add(
        DashboardStreamState(
          isLoading: false,
          summary: buildSummary(
            currentUid: uid,
            groups: currentGroups,
            expensesByGroup: expensesByGroup,
            settlementsByGroup: settlementsByGroup,
          ),
          sectionWarnings: List<String>.unmodifiable(warnings),
        ),
      );
    }

    Future<void> cancelGroupSubscriptions(String groupId) async {
      await expenseSubs.remove(groupId)?.cancel();
      await settlementSubs.remove(groupId)?.cancel();
      expensesByGroup.remove(groupId);
      settlementsByGroup.remove(groupId);
      loadedExpenses.remove(groupId);
      loadedSettlements.remove(groupId);
      expenseErrors.remove(groupId);
      settlementErrors.remove(groupId);
    }

    void syncGroupSubscriptions(List<Group> groups) {
      final activeIds = groups.map((g) => g.id).toSet();

      final removedIds = <String>{
        ...expenseSubs.keys,
        ...settlementSubs.keys,
      }.where((id) => !activeIds.contains(id)).toList(growable: false);

      for (final removedId in removedIds) {
        cancelGroupSubscriptions(removedId);
      }

      for (final group in groups) {
        final groupId = group.id;

        if (!expenseSubs.containsKey(groupId)) {
          try {
            expenseSubs[groupId] =
                expenseService.watchGroupExpenses(groupId).listen(
              (expenses) {
                expenseErrors.remove(groupId);
                expensesByGroup[groupId] = expenses;
                loadedExpenses.add(groupId);
                emitState();
              },
              onError: (Object error) {
                expensesByGroup[groupId] = const <Expense>[];
                expenseErrors[groupId] = error is ExpenseServiceException
                    ? 'Expenses (${group.name}): ${error.message}'
                    : 'Could not load expenses for ${group.name}.';
                loadedExpenses.add(groupId);
                emitState();
              },
            );
          } catch (_) {
            expensesByGroup[groupId] = const <Expense>[];
            expenseErrors[groupId] =
                'Could not load expenses for ${group.name}.';
            loadedExpenses.add(groupId);
          }
        }

        if (!settlementSubs.containsKey(groupId)) {
          try {
            settlementSubs[groupId] =
                settlementService.watchGroupSettlements(groupId).listen(
              (settlements) {
                settlementErrors.remove(groupId);
                settlementsByGroup[groupId] = settlements;
                loadedSettlements.add(groupId);
                emitState();
              },
              onError: (Object error) {
                settlementsByGroup[groupId] = const <Settlement>[];
                settlementErrors[groupId] = error is SettlementServiceException
                    ? 'Settlements (${group.name}): ${error.message}'
                    : 'Could not load settlements for ${group.name}.';
                loadedSettlements.add(groupId);
                emitState();
              },
            );
          } catch (_) {
            settlementsByGroup[groupId] = const <Settlement>[];
            settlementErrors[groupId] =
                'Could not load settlements for ${group.name}.';
            loadedSettlements.add(groupId);
          }
        }
      }
    }

    controller = StreamController<DashboardStreamState>(
      onListen: () {
        if (uid.isEmpty) {
          emitState(groupsError: 'Please sign in to view your dashboard.');
          return;
        }

        controller.add(const DashboardStreamState(isLoading: true));

        try {
          groupsSub = groupService.watchUserGroups().listen(
            (groups) {
              currentGroups = groups
                  .where((g) => g.memberIds.contains(uid))
                  .toList(growable: false);
              syncGroupSubscriptions(currentGroups);
              emitState();
            },
            onError: (Object error) {
              final message = error is GroupServiceException
                  ? error.message
                  : 'Could not load your groups. Please try again.';
              emitState(groupsError: message);
            },
          );
        } on GroupServiceException catch (e) {
          emitState(groupsError: e.message);
        } catch (_) {
          emitState(
            groupsError: 'Could not load your groups. Please try again.',
          );
        }
      },
      onCancel: () async {
        isDisposed = true;
        await groupsSub?.cancel();
        final cancellations = <Future<void>>[
          for (final sub in expenseSubs.values) sub.cancel(),
          for (final sub in settlementSubs.values) sub.cancel(),
        ];
        expenseSubs.clear();
        settlementSubs.clear();
        await Future.wait(cancellations);
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }
}
