import 'package:flutter/material.dart';

import '../models/dashboard_summary.dart';
import '../models/expense.dart';
import '../models/group.dart';
import 'auth_status_banner.dart';
import 'custom_button.dart';
import 'loading_indicator.dart';

String _dashboardGreeting() {
  final hour = DateTime.now().hour;
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  return 'Good evening';
}

String _formatShortDate(DateTime? date) {
  if (date == null) return 'Pending';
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
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String _formatDateTime(DateTime? date) {
  if (date == null) return 'Pending';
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
  final monthName = months[date.month - 1];
  final hour12 = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final period = date.hour >= 12 ? 'PM' : 'AM';
  return '${date.day} $monthName ${date.year} • $hour12:$minute $period';
}

String _initialsFrom(String? displayName, String? email) {
  final name = displayName?.trim() ?? '';
  if (name.isNotEmpty) {
    final parts = name.split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return name[0].toUpperCase();
  }
  final mail = email?.trim() ?? '';
  if (mail.isNotEmpty) return mail[0].toUpperCase();
  return 'U';
}

/// Personalized dashboard header displaying greeting, user identity, avatar,
/// settings shortcut, and profile loading/error states.
class DashboardHeaderCard extends StatelessWidget {
  const DashboardHeaderCard({
    super.key,
    required this.displayName,
    required this.email,
    required this.isLoadingProfile,
    required this.profileErrorMessage,
    required this.hasSyncedProfile,
    required this.onRetryProfile,
    required this.onOpenSettings,
  });

  final String? displayName;
  final String? email;
  final bool isLoadingProfile;
  final String? profileErrorMessage;
  final bool hasSyncedProfile;
  final VoidCallback onRetryProfile;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasName = displayName != null && displayName!.trim().isNotEmpty;
    final hasEmail = email != null && email!.trim().isNotEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: colorScheme.primary.withValues(alpha: 0.14),
                  child: Text(
                    _initialsFrom(displayName, email),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _dashboardGreeting(),
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 2),
                      if (isLoadingProfile)
                        Text(
                          'Loading your profile...',
                          style: theme.textTheme.titleMedium,
                        )
                      else ...[
                        if (hasName)
                          Text(
                            'Welcome, ${displayName!.trim()}',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: colorScheme.primary,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 2,
                          )
                        else
                          Text(
                            'Welcome back',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: colorScheme.primary,
                            ),
                          ),
                        if (hasEmail) ...[
                          const SizedBox(height: 2),
                          Text(
                            email!.trim(),
                            style: theme.textTheme.bodySmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Settings',
                  onPressed: onOpenSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
            if (!isLoadingProfile && profileErrorMessage != null) ...[
              const SizedBox(height: 12),
              AuthStatusBanner(message: profileErrorMessage!, isError: true),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onRetryProfile,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry Loading Profile'),
                ),
              ),
            ] else if (!isLoadingProfile && !hasSyncedProfile) ...[
              const SizedBox(height: 8),
              Text(
                'Profile details are not synced yet. Showing your account information.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Prominent multi-currency financial overview displaying Total Expenses,
/// You Owe, You Are Owed, and Net Balance separately per currency.
class FinancialOverviewCard extends StatelessWidget {
  const FinancialOverviewCard({
    super.key,
    required this.isLoading,
    required this.summary,
    required this.errorMessage,
    required this.onRetry,
  });

  final bool isLoading;
  final DashboardSummary? summary;
  final String? errorMessage;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.account_balance_wallet_outlined,
                  color: colorScheme.primary,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Financial Overview',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LoadingIndicator(message: 'Calculating overview...'),
              )
            else if (errorMessage != null) ...[
              AuthStatusBanner(message: errorMessage!, isError: true),
              const SizedBox(height: 12),
              CustomButton(
                label: 'Retry',
                icon: Icons.refresh_rounded,
                isOutlined: true,
                onPressed: onRetry,
              ),
            ] else if (summary == null || !summary!.hasFinancialActivity)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'No financial activity yet. Create a group and add an expense to see your totals.',
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else ...[
              if (summary!.hasAccountingInconsistency) ...[
                AuthStatusBanner(
                  message:
                      'Accounting review needed in ${summary!.inconsistentGroupNames.join(', ')}. Totals may reflect an expense change after prior settlements.',
                  isError: true,
                ),
                const SizedBox(height: 14),
              ],
              _CurrencyMetricBlock(
                title: 'Total Expenses',
                icon: Icons.receipt_long_outlined,
                color: colorScheme.primary,
                entries: summary!.currencySummaries
                    .where((c) => c.totalExpensesMinor > 0)
                    .map(
                      (c) => formatAmount(c.totalExpenses, c.currencyCode),
                    )
                    .toList(growable: false),
                emptyText: 'No expenses yet',
              ),
              const SizedBox(height: 12),
              _CurrencyMetricBlock(
                title: 'You Owe',
                icon: Icons.arrow_upward_rounded,
                color: colorScheme.error,
                entries: summary!.currencySummaries
                    .where((c) => c.youOweMinor > 0)
                    .map((c) => formatAmount(c.youOwe, c.currencyCode))
                    .toList(growable: false),
                emptyText: 'Nothing owed',
              ),
              const SizedBox(height: 12),
              _CurrencyMetricBlock(
                title: 'You Are Owed',
                icon: Icons.arrow_downward_rounded,
                color: colorScheme.primary,
                entries: summary!.currencySummaries
                    .where((c) => c.youAreOwedMinor > 0)
                    .map((c) => formatAmount(c.youAreOwed, c.currencyCode))
                    .toList(growable: false),
                emptyText: 'Nothing owed to you',
              ),
              const SizedBox(height: 12),
              _NetBalanceBlock(currencies: summary!.currencySummaries),
            ],
          ],
        ),
      ),
    );
  }
}

class _CurrencyMetricBlock extends StatelessWidget {
  const _CurrencyMetricBlock({
    required this.title,
    required this.icon,
    required this.color,
    required this.entries,
    required this.emptyText,
  });

  final String title;
  final IconData icon;
  final Color color;
  final List<String> entries;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.outline.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            Text(emptyText, style: theme.textTheme.bodyMedium)
          else
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                for (final entry in entries)
                  Text(
                    entry,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _NetBalanceBlock extends StatelessWidget {
  const _NetBalanceBlock({required this.currencies});

  final List<CurrencyFinancialSummary> currencies;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.balance_rounded,
                size: 18,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Net Balance',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < currencies.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Builder(
              builder: (context) {
                final c = currencies[i];
                final net = c.netBalanceMinor;
                final color = net > 0
                    ? colorScheme.primary
                    : (net < 0
                        ? colorScheme.error
                        : theme.textTheme.bodyMedium?.color ??
                            colorScheme.onSurfaceVariant);
                final label = net > 0
                    ? 'Others owe you'
                    : (net < 0 ? 'You owe others' : 'Settled');
                final prefix = net > 0 ? '+' : '';
                return Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$prefix${formatAmount(c.netBalance, c.currencyCode)}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// "Your Balances" section summarizing per-currency owe/owed/net across groups.
class PersonalBalancesCard extends StatelessWidget {
  const PersonalBalancesCard({
    super.key,
    required this.summary,
    required this.onViewBalances,
  });

  final DashboardSummary summary;
  final VoidCallback onViewBalances;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Your Balances',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: summary.groups.isEmpty ? null : onViewBalances,
                  child: const Text('View Balances'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (summary.hasAccountingInconsistency) ...[
              AuthStatusBanner(
                message:
                    'Warning: Accounting inconsistency detected in ${summary.inconsistentGroupNames.join(', ')}. Review group balances before settling.',
                isError: true,
              ),
              const SizedBox(height: 12),
            ],
            if (!summary.hasFinancialActivity)
              Text(
                'All balances are settled across your groups.',
                style: theme.textTheme.bodyMedium,
              )
            else
              Column(
                children: [
                  for (var i = 0; i < summary.currencySummaries.length; i++) ...[
                    if (i > 0) const Divider(height: 20),
                    Builder(
                      builder: (context) {
                        final c = summary.currencySummaries[i];
                        final netColor = c.netBalanceMinor > 0
                            ? colorScheme.primary
                            : (c.netBalanceMinor < 0
                                ? colorScheme.error
                                : theme.textTheme.bodyMedium?.color ??
                                    colorScheme.onSurfaceVariant);
                        final prefix = c.netBalanceMinor > 0 ? '+' : '';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.currencyCode,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 16,
                              runSpacing: 8,
                              children: [
                                _MiniStat(
                                  label: 'You Owe',
                                  value: formatAmount(c.youOwe, c.currencyCode),
                                  color: c.youOweMinor > 0
                                      ? colorScheme.error
                                      : null,
                                ),
                                _MiniStat(
                                  label: 'Others Owe You',
                                  value: formatAmount(
                                    c.youAreOwed,
                                    c.currencyCode,
                                  ),
                                  color: c.youAreOwedMinor > 0
                                      ? colorScheme.primary
                                      : null,
                                ),
                                _MiniStat(
                                  label: 'Net',
                                  value:
                                      '$prefix${formatAmount(c.netBalance, c.currencyCode)}',
                                  color: netColor,
                                ),
                              ],
                            ),
                          ],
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

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    this.color,
  });

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: color ?? theme.textTheme.bodyLarge?.color,
          ),
        ),
      ],
    );
  }
}

/// "Quick Actions" card exposing 6 core SplitMate workflows.
class QuickActionsSection extends StatelessWidget {
  const QuickActionsSection({
    super.key,
    required this.onMyGroups,
    required this.onAddExpense,
    required this.onViewBalances,
    required this.onSettlements,
    required this.onProfile,
    required this.onSettings,
  });

  final VoidCallback onMyGroups;
  final VoidCallback onAddExpense;
  final VoidCallback onViewBalances;
  final VoidCallback onSettlements;
  final VoidCallback onProfile;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = [
      (label: 'My Groups', icon: Icons.group_outlined, onTap: onMyGroups),
      (label: 'Add Expense', icon: Icons.add_rounded, onTap: onAddExpense),
      (
        label: 'View Balances',
        icon: Icons.account_balance_wallet_outlined,
        onTap: onViewBalances,
      ),
      (
        label: 'Settlements',
        icon: Icons.handshake_outlined,
        onTap: onSettlements,
      ),
      (label: 'Profile', icon: Icons.person_outline_rounded, onTap: onProfile),
      (label: 'Settings', icon: Icons.settings_outlined, onTap: onSettings),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Quick Actions', style: theme.textTheme.titleLarge),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 520 ? 3 : 2;
                const spacing = 10.0;
                final itemWidth =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final item in items)
                      SizedBox(
                        width: itemWidth,
                        child: _QuickActionTile(
                          label: item.label,
                          icon: item.icon,
                          onTap: item.onTap,
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Material(
      color: colorScheme.primary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: colorScheme.primary, size: 22),
              const SizedBox(height: 6),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "My Groups" section displaying the latest 3 active groups or an empty state.
class MyGroupsSection extends StatelessWidget {
  const MyGroupsSection({
    super.key,
    required this.currentUid,
    required this.groups,
    required this.onViewAll,
    required this.onCreateGroup,
    required this.onSelectGroup,
  });

  final String currentUid;
  final List<Group> groups;
  final VoidCallback onViewAll;
  final VoidCallback onCreateGroup;
  final ValueChanged<Group> onSelectGroup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final latest = groups.length <= 3 ? groups : groups.sublist(0, 3);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          'My Groups',
                          style: theme.textTheme.titleLarge,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _PillBadge(
                        label: '${groups.length}',
                        color: colorScheme.primary,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: onViewAll,
                  child: const Text('View All'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (groups.isEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  children: [
                    Icon(
                      Icons.group_add_outlined,
                      size: 40,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "You haven't joined any groups yet.",
                      style: theme.textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 14),
                    CustomButton(
                      label: 'Create Group',
                      icon: Icons.add_rounded,
                      onPressed: onCreateGroup,
                    ),
                  ],
                ),
              ),
            ] else
              Column(
                children: [
                  for (var i = 0; i < latest.length; i++) ...[
                    if (i > 0) const Divider(height: 18),
                    _DashboardGroupTile(
                      group: latest[i],
                      isAdmin: currentUid.isNotEmpty &&
                          latest[i].createdBy.trim() == currentUid.trim(),
                      onTap: () => onSelectGroup(latest[i]),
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

class _DashboardGroupTile extends StatelessWidget {
  const _DashboardGroupTile({
    required this.group,
    required this.isAdmin,
    required this.onTap,
  });

  final Group group;
  final bool isAdmin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final memberCount = group.memberIds.length;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.group_outlined,
                color: colorScheme.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    style: theme.textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (group.description.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      group.description,
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _PillBadge(
                        label: group.currencyCode.toUpperCase(),
                        color: colorScheme.primary,
                      ),
                      _PillBadge(
                        label: isAdmin ? 'Admin' : 'Member',
                        color: colorScheme.secondary,
                      ),
                      Text(
                        '$memberCount ${memberCount == 1 ? 'member' : 'members'} • ${_formatShortDate(group.createdAt)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: theme.textTheme.bodySmall?.color,
            ),
          ],
        ),
      ),
    );
  }
}

/// "Recent Expenses" section showing up to 5 latest expenses across groups.
class RecentExpensesSection extends StatelessWidget {
  const RecentExpensesSection({
    super.key,
    required this.items,
    required this.memberName,
    required this.onViewAll,
    required this.onSelectExpense,
  });

  final List<RecentExpenseItem> items;
  final String Function(String uid) memberName;
  final VoidCallback? onViewAll;
  final ValueChanged<RecentExpenseItem> onSelectExpense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Recent Expenses',
                    style: theme.textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: onViewAll,
                  child: const Text('View All'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No expenses recorded yet across your groups.',
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else
              Column(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const Divider(height: 18),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => onSelectExpense(items[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color:
                                    colorScheme.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.receipt_long_outlined,
                                color: colorScheme.primary,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          items[i].expense.title,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        formatAmount(
                                          items[i].expense.amount,
                                          items[i].expense.currencyCode,
                                        ),
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                          color: colorScheme.primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${items[i].group.name} • Paid by ${memberName(items[i].expense.paidBy)}',
                                    style: theme.textTheme.bodySmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      _PillBadge(
                                        label: items[i].expense.category,
                                        color: colorScheme.secondary,
                                      ),
                                      Text(
                                        _formatShortDate(
                                          items[i].expense.createdAt ??
                                              items[i].expense.updatedAt,
                                        ),
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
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

/// "Recent Settlements" section showing up to 5 latest completed approved
/// settlements across the user's groups.
class RecentSettlementsSection extends StatelessWidget {
  const RecentSettlementsSection({
    super.key,
    required this.items,
    required this.memberName,
    required this.onViewAll,
    required this.onSelectSettlement,
  });

  final List<RecentSettlementItem> items;
  final String Function(String uid) memberName;
  final VoidCallback? onViewAll;
  final ValueChanged<RecentSettlementItem> onSelectSettlement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Recent Settlements',
                    style: theme.textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: onViewAll,
                  child: const Text('View All'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No completed settlements yet across your groups.',
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else
              Column(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const Divider(height: 18),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => onSelectSettlement(items[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color:
                                    colorScheme.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.handshake_outlined,
                                color: colorScheme.primary,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${memberName(items[i].settlement.paidBy)} paid ${memberName(items[i].settlement.receivedBy)}',
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        formatAmount(
                                          items[i].settlement.amount,
                                          items[i].settlement.currencyCode,
                                        ),
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                          color: colorScheme.primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${items[i].group.name} • ${_formatDateTime(items[i].settlement.createdAt)}',
                                    style: theme.textTheme.bodySmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  _PillBadge(
                                    label: items[i].settlement.source.label,
                                    color: colorScheme.primary,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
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

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
