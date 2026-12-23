import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/group_balance.dart';
import '../models/settlement.dart';
import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/balance_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../services/settlement_service.dart';
import '../theme/app_radii.dart';
import '../theme/app_semantic_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Displays live-calculated member balances and simplified debt suggestions
/// for a SplitMate group. Balances are never persisted to Firestore; they are
/// recalculated on every expense stream update.
class GroupBalancesScreen extends StatefulWidget {
  const GroupBalancesScreen({
    super.key,
    required this.groupId,
    this.initialGroup,
    required this.authService,
    required this.firestoreService,
    required this.groupService,
    required this.expenseService,
    this.settlementService,
    this.balanceService = const BalanceService(),
    this.onToggleTheme,
  });

  final String groupId;
  final Group? initialGroup;
  final AuthService authService;
  final FirestoreService firestoreService;
  final GroupService groupService;
  final ExpenseService expenseService;
  final SettlementService? settlementService;
  final BalanceService balanceService;
  final VoidCallback? onToggleTheme;

  @override
  State<GroupBalancesScreen> createState() => _GroupBalancesScreenState();
}

class _GroupBalancesScreenState extends State<GroupBalancesScreen> {
  Group? _group;
  Stream<List<Expense>>? _expensesStream;
  Stream<List<Settlement>>? _settlementsStream;
  final Map<String, UserProfile?> _memberProfiles = {};
  final Set<String> _requestedProfileUids = {};

  bool _isLoadingGroup = true;
  bool _isLoadingMembers = false;
  String? _groupErrorMessage;
  String? _membersErrorMessage;

  @override
  void initState() {
    super.initState();
    _group = widget.initialGroup;
    if (_group != null) {
      _expensesStream = widget.expenseService.watchGroupExpenses(_group!.id);
      _settlementsStream =
          widget.settlementService?.watchGroupSettlements(_group!.id);
    }
    _loadGroup();
  }

  Future<void> _loadGroup() async {
    setState(() {
      _isLoadingGroup = _group == null;
      _groupErrorMessage = null;
    });

    try {
      final fetched = await widget.groupService.getGroup(widget.groupId);
      if (!mounted) return;
      if (fetched == null) {
        setState(() {
          _group = null;
          _expensesStream = null;
          _isLoadingGroup = false;
          _groupErrorMessage = 'This group could not be found.';
        });
        return;
      }

      setState(() {
        _group = fetched;
        _isLoadingGroup = false;
        _expensesStream = widget.expenseService.watchGroupExpenses(fetched.id);
        _settlementsStream =
            widget.settlementService?.watchGroupSettlements(fetched.id);
      });
      await _loadProfilesForUids(_orderedMemberUids(fetched));
    } on GroupServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingGroup = false;
        _groupErrorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingGroup = false;
        _groupErrorMessage = 'Could not load group details. Please try again.';
      });
    }
  }

  void _retryExpenses() {
    final group = _group;
    if (group == null) {
      _loadGroup();
      return;
    }
    setState(() {
      _expensesStream = widget.expenseService.watchGroupExpenses(group.id);
      _settlementsStream =
          widget.settlementService?.watchGroupSettlements(group.id);
    });
  }

  Future<void> _loadProfilesForUids(List<String> uids) async {
    final missingUids = uids
        .map((uid) => uid.trim())
        .where((uid) => uid.isNotEmpty && !_requestedProfileUids.contains(uid))
        .toList(growable: false);
    if (missingUids.isEmpty) return;

    _requestedProfileUids.addAll(missingUids);

    if (mounted) {
      setState(() {
        _isLoadingMembers = true;
        _membersErrorMessage = null;
      });
    }

    String? firstError;
    for (final uid in missingUids) {
      try {
        _memberProfiles[uid] =
            await widget.firestoreService.getUserProfile(uid);
      } on FirestoreServiceException catch (e) {
        _memberProfiles[uid] = null;
        firstError ??= e.message;
      } catch (_) {
        _memberProfiles[uid] = null;
        firstError ??= 'Could not load some member profiles. Please try again.';
      }
    }

    if (!mounted) return;
    setState(() {
      _membersErrorMessage = firstError;
      _isLoadingMembers = false;
    });
  }

  void _retryMemberProfiles(Group group) {
    final uids = _orderedMemberUids(group);
    for (final uid in uids) {
      if (_memberProfiles[uid] == null) {
        _requestedProfileUids.remove(uid);
      }
    }
    _loadProfilesForUids(uids);
  }

  void _ensureExpenseProfilesLoaded(GroupBalanceSummary summary) {
    final extraUids = summary.memberBalances
        .map((b) => b.uid)
        .where((uid) => !_requestedProfileUids.contains(uid))
        .toList(growable: false);
    if (extraUids.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadProfilesForUids(extraUids);
      }
    });
  }

  List<String> _orderedMemberUids(Group group) {
    final creatorUid = group.createdBy.trim();
    final ordered = <String>[];
    if (creatorUid.isNotEmpty) {
      ordered.add(creatorUid);
    }
    for (final rawUid in group.memberIds) {
      final uid = rawUid.trim();
      if (uid.isNotEmpty && !ordered.contains(uid)) {
        ordered.add(uid);
      }
    }
    return ordered;
  }

  ({String displayName, String? email}) _resolveMemberIdentity({
    required String uid,
    required bool isAdmin,
  }) {
    final profile = _memberProfiles[uid];
    final currentUser = widget.authService.currentUser;
    final isCurrentUser = currentUser != null && currentUser.uid == uid;

    final profileName = profile?.displayName.trim() ?? '';
    final authName =
        isCurrentUser ? (currentUser.displayName?.trim() ?? '') : '';
    final displayName = profileName.isNotEmpty
        ? profileName
        : (authName.isNotEmpty
            ? authName
            : (isAdmin ? 'Name unavailable' : 'Member'));

    final profileEmail = profile?.email.trim() ?? '';
    final authEmail = isCurrentUser ? (currentUser.email?.trim() ?? '') : '';
    final email = profileEmail.isNotEmpty
        ? profileEmail
        : (authEmail.isNotEmpty ? authEmail : null);

    return (displayName: displayName, email: email);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CommonAppBar(
        title: 'Balances',
        showBackButton: true,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
      ),
      endDrawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.groups,
        isChildScreen: true,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
      body: SafeArea(
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoadingGroup) {
      return const LoadingIndicator(message: 'Loading balances...');
    }

    final group = _group;
    if (_groupErrorMessage != null && group == null) {
      return _ErrorCard(
        message: _groupErrorMessage!,
        onRetry: _loadGroup,
      );
    }

    if (group == null) {
      return _ErrorCard(
        message: 'This group could not be found.',
        onRetry: _loadGroup,
      );
    }

    final stream = _expensesStream;
    if (stream == null) {
      return const LoadingIndicator(message: 'Loading balances...');
    }

    return StreamBuilder<List<Expense>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData &&
            !snapshot.hasError) {
          return const LoadingIndicator(message: 'Calculating balances...');
        }

        if (snapshot.hasError) {
          final error = snapshot.error;
          final message = error is ExpenseServiceException
              ? error.message
              : 'Could not load expenses for balance calculation. Please try again.';
          return _ErrorCard(
            message: message,
            onRetry: _retryExpenses,
          );
        }

        final expenses = snapshot.data ?? const <Expense>[];
        final settlementsStream = _settlementsStream;
        if (settlementsStream == null) {
          return _buildBalanceContent(
            context: context,
            group: group,
            expenses: expenses,
            settlements: const <Settlement>[],
          );
        }

        return StreamBuilder<List<Settlement>>(
          stream: settlementsStream,
          builder: (context, settlementSnapshot) {
            if (settlementSnapshot.connectionState == ConnectionState.waiting &&
                !settlementSnapshot.hasData &&
                !settlementSnapshot.hasError) {
              return const LoadingIndicator(message: 'Calculating balances...');
            }

            if (settlementSnapshot.hasError) {
              final error = settlementSnapshot.error;
              final message = error is SettlementServiceException
                  ? error.message
                  : 'Could not load settlements for balance calculation. Please try again.';
              return _ErrorCard(
                message: message,
                onRetry: _retryExpenses,
              );
            }

            return _buildBalanceContent(
              context: context,
              group: group,
              expenses: expenses,
              settlements: settlementSnapshot.data ?? const <Settlement>[],
            );
          },
        );
      },
    );
  }

  Widget _buildBalanceContent({
    required BuildContext context,
    required Group group,
    required List<Expense> expenses,
    required List<Settlement> settlements,
  }) {
    final summary = widget.balanceService.calculateGroupBalances(
      group: group,
      expenses: expenses,
      settlements: settlements,
    );
    _ensureExpenseProfilesLoaded(summary);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_groupErrorMessage != null) ...[
                AuthStatusBanner(
                  message: _groupErrorMessage!,
                  isError: true,
                ),
                const SizedBox(height: 12),
              ],
              _GroupSummaryCard(
                group: group,
                summary: summary,
                expenseCount: expenses.length,
              ),
              if (summary.ignoredCurrencyMismatchCount > 0) ...[
                const SizedBox(height: 12),
                AuthStatusBanner(
                  message: summary.ignoredCurrencyMismatchCount == 1
                      ? '1 expense in a different currency was excluded from these balances.'
                      : '${summary.ignoredCurrencyMismatchCount} expenses in a different currency were excluded from these balances.',
                  isError: true,
                ),
              ],
              if (summary.ignoredSettlementCurrencyMismatchCount > 0) ...[
                const SizedBox(height: 12),
                AuthStatusBanner(
                  message: summary.ignoredSettlementCurrencyMismatchCount == 1
                      ? '1 settlement in a different currency was excluded from these balances.'
                      : '${summary.ignoredSettlementCurrencyMismatchCount} settlements in a different currency were excluded from these balances.',
                  isError: true,
                ),
              ],
              if (summary.hasSettlementInconsistency) ...[
                const SizedBox(height: 12),
                const AuthStatusBanner(
                  message:
                      'Accounting review needed: an expense change shifted a previously approved settlement past zero. New settlement requests and approvals are paused until reviewed.',
                  isError: true,
                ),
              ],
              if (widget.settlementService != null) ...[
                const SizedBox(height: 16),
                Builder(
                  builder: (context) {
                    final currentUid =
                        widget.authService.currentUser?.uid.trim() ?? '';
                    final isAdmin = currentUid.isNotEmpty &&
                        currentUid == group.createdBy.trim();
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CustomButton(
                              label: isAdmin
                                  ? 'Record Settlement'
                                  : 'Submit Settlement Request',
                              icon: isAdmin
                                  ? Icons.handshake_outlined
                                  : Icons.send_rounded,
                              onPressed: () {
                                Navigator.of(context).pushNamed(
                                  AppRoutes.recordSettlement,
                                  arguments: group,
                                );
                              },
                            ),
                            const SizedBox(height: 10),
                            CustomButton(
                              label: 'Settlements & Requests',
                              icon: Icons.history_rounded,
                              isOutlined: true,
                              onPressed: () {
                                Navigator.of(context).pushNamed(
                                  AppRoutes.settlementHistory,
                                  arguments: group,
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 16),
              _SimplifiedDebtsCard(
                group: group,
                summary: summary,
                hasExpenses: expenses.isNotEmpty,
                nameForUid: (uid) => _resolveMemberIdentity(
                  uid: uid,
                  isAdmin: uid == group.createdBy.trim(),
                ).displayName,
              ),
              const SizedBox(height: 16),
              _MemberBalancesCard(
                group: group,
                summary: summary,
                isLoadingMembers: _isLoadingMembers,
                membersErrorMessage: _membersErrorMessage,
                onRetryMembers: () => _retryMemberProfiles(group),
                identityForUid: (uid) => _resolveMemberIdentity(
                  uid: uid,
                  isAdmin: uid == group.createdBy.trim(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupSummaryCard extends StatelessWidget {
  const _GroupSummaryCard({
    required this.group,
    required this.summary,
    required this.expenseCount,
  });

  final Group group;
  final GroupBalanceSummary summary;
  final int expenseCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final outstanding = summary.outstandingMemberCount;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: semantic.heroBackground,
              border: Border(
                bottom: BorderSide(color: semantic.heroBorder),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: semantic.brandTeal.withValues(alpha: 0.2),
                        borderRadius: AppRadii.mdAll,
                      ),
                      child: Icon(
                        Icons.account_balance_wallet_outlined,
                        color: semantic.heroForeground,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: semantic.heroForeground,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Group Summary',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: semantic.heroMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: semantic.heroForeground.withValues(alpha: 0.12),
                        borderRadius: AppRadii.pillAll,
                        border: Border.all(
                          color: semantic.heroForeground.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Text(
                        summary.currencyCode.toUpperCase(),
                        style: AppTextStyles.statusBadge(
                          semantic.heroForeground,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Total Group Expenses',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: semantic.heroMuted,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatAmount(summary.totalExpenses, summary.currencyCode),
                    style: AppTextStyles.amountHero(semantic.heroForeground),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SummaryStatRow(
                  icon: Icons.currency_exchange_rounded,
                  label: 'Currency',
                  value: currencyDisplayLabel(summary.currencyCode),
                ),
                const SizedBox(height: 12),
                _SummaryStatRow(
                  icon: Icons.people_outline_rounded,
                  label: 'Members with Outstanding Balances',
                  value:
                      '$outstanding ${outstanding == 1 ? 'member' : 'members'}',
                ),
                if (expenseCount == 0) ...[
                  const SizedBox(height: 14),
                  Text(
                    'No expenses have been recorded in this group yet.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryStatRow extends StatelessWidget {
  const _SummaryStatRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 2),
              Text(value, style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      ],
    );
  }
}

class _SimplifiedDebtsCard extends StatelessWidget {
  const _SimplifiedDebtsCard({
    required this.group,
    required this.summary,
    required this.hasExpenses,
    required this.nameForUid,
  });

  final Group group;
  final GroupBalanceSummary summary;
  final bool hasExpenses;
  final String Function(String uid) nameForUid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Simplified Debts',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Suggested transfers to settle balances. No payments are recorded here.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            if (summary.isSettled)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        hasExpenses
                            ? 'All settled! There are no outstanding balances.'
                            : 'There are no outstanding balances yet.',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (summary.suggestions.isEmpty)
              Text(
                'No suggested transfers are available right now.',
                style: theme.textTheme.bodyMedium,
              )
            else
              Column(
                children: [
                  for (var i = 0; i < summary.suggestions.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _SuggestionRow(
                      fromName: nameForUid(summary.suggestions[i].fromUid),
                      toName: nameForUid(summary.suggestions[i].toUid),
                      formattedAmount: formatAmount(
                        summary.suggestions[i].amount,
                        summary.currencyCode,
                      ),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.fromName,
    required this.toName,
    required this.formattedAmount,
  });

  final String fromName;
  final String toName;
  final String formattedAmount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.outline.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colorScheme.secondary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.arrow_forward_rounded,
              size: 18,
              color: colorScheme.secondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '$fromName owes $toName $formattedAmount.',
              style: theme.textTheme.bodyLarge,
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberBalancesCard extends StatelessWidget {
  const _MemberBalancesCard({
    required this.group,
    required this.summary,
    required this.isLoadingMembers,
    required this.membersErrorMessage,
    required this.onRetryMembers,
    required this.identityForUid,
  });

  final Group group;
  final GroupBalanceSummary summary;
  final bool isLoadingMembers;
  final String? membersErrorMessage;
  final VoidCallback onRetryMembers;
  final ({String displayName, String? email}) Function(String uid)
      identityForUid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Member Balances',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                Text(
                  '${summary.memberBalances.length} ${summary.memberBalances.length == 1 ? 'member' : 'members'}',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (membersErrorMessage != null && !isLoadingMembers) ...[
              AuthStatusBanner(
                message: membersErrorMessage!,
                isError: true,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onRetryMembers,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry Loading Members'),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (isLoadingMembers && summary.memberBalances.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LoadingIndicator(message: 'Loading members...'),
              )
            else if (summary.memberBalances.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No members found in this group.',
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else
              Column(
                children: [
                  for (var i = 0; i < summary.memberBalances.length; i++) ...[
                    if (i > 0) const Divider(height: 20),
                    Builder(
                      builder: (context) {
                        final balance = summary.memberBalances[i];
                        final identity = identityForUid(balance.uid);
                        return _MemberBalanceRow(
                          balance: balance,
                          currencyCode: summary.currencyCode,
                          displayName: identity.displayName,
                          email: identity.email,
                          isAdmin: balance.uid == group.createdBy.trim(),
                        );
                      },
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _MemberBalanceRow extends StatelessWidget {
  const _MemberBalanceRow({
    required this.balance,
    required this.currencyCode,
    required this.displayName,
    required this.email,
    required this.isAdmin,
  });

  final MemberBalance balance;
  final String currencyCode;
  final String displayName;
  final String? email;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final statusColor = switch (balance.status) {
      BalanceStatus.getsBack => colorScheme.primary,
      BalanceStatus.owes => colorScheme.error,
      BalanceStatus.settled =>
        theme.textTheme.bodyMedium?.color ?? colorScheme.onSurfaceVariant,
    };

    final netPrefix = balance.netBalanceMinor > 0 ? '+' : '';
    final formattedNet =
        '$netPrefix${formatAmount(balance.netBalance, currencyCode)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: statusColor.withValues(alpha: 0.14),
              child: Text(
                displayName.isNotEmpty ? displayName[0].toUpperCase() : 'M',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        displayName,
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (isAdmin)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.secondary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Admin',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.secondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (email != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      email!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                balance.status.label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _AmountColumn(
                label: 'Paid',
                value: formatAmount(balance.totalPaid, currencyCode),
              ),
            ),
            Expanded(
              child: _AmountColumn(
                label: 'Share',
                value: formatAmount(balance.totalShare, currencyCode),
              ),
            ),
            Expanded(
              child: _AmountColumn(
                label: 'Net',
                value: formattedNet,
                valueColor: statusColor,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AmountColumn extends StatelessWidget {
  const _AmountColumn({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: valueColor ?? theme.textTheme.bodyLarge?.color,
          ),
        ),
      ],
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AuthStatusBanner(message: message, isError: true),
                  const SizedBox(height: 16),
                  CustomButton(
                    label: 'Retry',
                    icon: Icons.refresh_rounded,
                    isOutlined: true,
                    onPressed: onRetry,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
