import 'package:flutter/material.dart';

import '../models/app_notification.dart';
import '../models/dashboard_summary.dart';
import '../models/expense.dart';
import '../models/group.dart';
import '../models/group_activity.dart';
import '../models/group_balance.dart';
import '../models/join_request.dart';
import '../models/settlement_request.dart';
import '../theme/app_radii.dart';
import '../theme/app_semantic_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'auth_status_banner.dart';
import 'custom_button.dart';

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
    this.onOpenProfile,
    this.onOpenNotifications,
    this.unreadNotificationCount = 0,
  });

  final String? displayName;
  final String? email;
  final bool isLoadingProfile;
  final String? profileErrorMessage;
  final bool hasSyncedProfile;
  final VoidCallback onRetryProfile;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenProfile;
  final VoidCallback? onOpenNotifications;
  final int unreadNotificationCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.semanticColors;
    final hasName = displayName != null && displayName!.trim().isNotEmpty;
    final hasEmail = email != null && email!.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: onOpenProfile,
                child: Hero(
                  tag: 'user-profile-avatar',
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: semantic.heroBackground,
                    child: Text(
                      _initialsFrom(displayName, email),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _dashboardGreeting(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 1),
                    if (isLoadingProfile)
                      Text(
                        'Loading your profile...',
                        style: theme.textTheme.titleMedium,
                      )
                    else
                      Text(
                        hasName ? 'Welcome, ${displayName!.trim()}' : 'Welcome back',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    if (!isLoadingProfile && hasEmail)
                      Text(
                        email!.trim(),
                        style: theme.textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                  ],
                ),
              ),
              if (onOpenNotifications != null)
                IconButton(
                  tooltip: 'Notifications',
                  onPressed: onOpenNotifications,
                  style: IconButton.styleFrom(
                    backgroundColor: colorScheme.surface,
                    side: BorderSide(color: semantic.border),
                  ),
                  icon: Badge.count(
                    count: unreadNotificationCount,
                    isLabelVisible: unreadNotificationCount > 0,
                    child: const Icon(Icons.notifications_outlined, size: 20),
                  ),
                ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Settings',
                onPressed: onOpenSettings,
                style: IconButton.styleFrom(
                  backgroundColor: colorScheme.surface,
                  side: BorderSide(color: semantic.border),
                ),
                icon: const Icon(Icons.settings_outlined, size: 20),
              ),
            ],
          ),
          if (!isLoadingProfile && profileErrorMessage != null) ...[
            const SizedBox(height: AppSpacing.md),
            AuthStatusBanner(message: profileErrorMessage!, isError: true),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onRetryProfile,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry Loading Profile'),
              ),
            ),
          ] else if (!isLoadingProfile && !hasSyncedProfile) ...[
            const SizedBox(height: 6),
            Text(
              'Profile details are not synced yet. Showing your account information.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// Prominent fintech hero card displaying per-currency Net Balance, You Owe,
/// You Are Owed, and Total Expenses separately with tabular numerals.
class FinancialOverviewCard extends StatelessWidget {
  const FinancialOverviewCard({
    super.key,
    required this.isLoading,
    required this.summary,
    required this.errorMessage,
    required this.onRetry,
    this.onViewBalances,
  });

  final bool isLoading;
  final DashboardSummary? summary;
  final String? errorMessage;
  final VoidCallback onRetry;
  final VoidCallback? onViewBalances;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final fg = semantic.heroForeground;
    final muted = semantic.heroMuted;

    return Container(
      decoration: BoxDecoration(
        color: semantic.heroBackground,
        borderRadius: AppRadii.xlAll,
        border: Border.all(color: semantic.heroBorder),
      ),
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: AppRadii.smAll,
                ),
                child: Icon(
                  Icons.account_balance_wallet_outlined,
                  color: semantic.brandTeal,
                  size: 18,
                ),
              ),
              const SizedBox(width: AppSpacing.sm + 2),
              Expanded(
                child: Text(
                  'Financial Overview',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (onViewBalances != null &&
                  summary != null &&
                  summary!.groups.isNotEmpty)
                TextButton(
                  onPressed: onViewBalances,
                  style: TextButton.styleFrom(
                    foregroundColor: semantic.brandTeal,
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Details'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          if (isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: semantic.brandTeal,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Calculating overview...',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            )
          else if (errorMessage != null) ...[
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: AppRadii.mdAll,
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    errorMessage!,
                    style: theme.textTheme.bodyMedium?.copyWith(color: fg),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  OutlinedButton.icon(
                    onPressed: onRetry,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: fg,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                      minimumSize: const Size.fromHeight(42),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ] else if (summary == null || !summary!.hasFinancialActivity)
            Container(
              padding: const EdgeInsets.all(AppSpacing.md + 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: AppRadii.mdAll,
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: Text(
                'No financial activity yet. Create a group and add an expense to see your totals.',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            )
          else ...[
            if (summary!.hasAccountingInconsistency) ...[
              Container(
                margin: const EdgeInsets.only(bottom: AppSpacing.md),
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: semantic.brandGold.withValues(alpha: 0.16),
                  borderRadius: AppRadii.mdAll,
                  border: Border.all(
                    color: semantic.brandGold.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: semantic.brandGold,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Accounting review needed in ${summary!.inconsistentGroupNames.join(', ')}. Totals may reflect an expense change after prior settlements.',
                        style: theme.textTheme.bodySmall?.copyWith(color: fg),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            for (var i = 0; i < summary!.currencySummaries.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Divider(color: Colors.white.withValues(alpha: 0.12)),
                ),
              _HeroCurrencyPanel(summary: summary!.currencySummaries[i]),
            ],
          ],
        ],
      ),
    );
  }
}

class _HeroCurrencyPanel extends StatelessWidget {
  const _HeroCurrencyPanel({required this.summary});

  final CurrencyFinancialSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final net = summary.netBalanceMinor;
    final prefix = net > 0 ? '+' : '';
    final statusLabel = net > 0
        ? 'Others owe you'
        : (net < 0 ? 'You owe others' : 'Settled');
    final statusColor = net > 0
        ? const Color(0xFF4CE0B3)
        : (net < 0 ? const Color(0xFFFF8F8F) : semantic.heroMuted);
    final statusIcon = net > 0
        ? Icons.arrow_downward_rounded
        : (net < 0 ? Icons.arrow_upward_rounded : Icons.check_circle_outline_rounded);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: AppRadii.pillAll,
              ),
              child: Text(
                summary.currencyCode,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Net Balance',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: semantic.heroMuted,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(statusIcon, size: 13, color: statusColor),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      statusLabel,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '$prefix${formatAmount(summary.netBalance, summary.currencyCode)}',
          style: AppTextStyles.amountHero(statusColor),
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: AppRadii.mdAll,
            border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
          ),
          child: Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              _HeroMiniMetric(
                label: 'Total Expenses',
                value: formatAmount(summary.totalExpenses, summary.currencyCode),
                valueColor: Colors.white,
              ),
              _HeroMiniMetric(
                label: 'You Are Owed',
                value: formatAmount(summary.youAreOwed, summary.currencyCode),
                valueColor: summary.youAreOwedMinor > 0
                    ? const Color(0xFF4CE0B3)
                    : semantic.heroMuted,
              ),
              _HeroMiniMetric(
                label: 'You Owe',
                value: formatAmount(summary.youOwe, summary.currencyCode),
                valueColor: summary.youOweMinor > 0
                    ? const Color(0xFFFF8F8F)
                    : semantic.heroMuted,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeroMiniMetric extends StatelessWidget {
  const _HeroMiniMetric({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: semantic.heroMuted,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTextStyles.amountMedium(valueColor).copyWith(fontSize: 13.5),
        ),
      ],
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

/// "Quick Actions" card exposing core SplitMate workflows.
class QuickActionsSection extends StatelessWidget {
  const QuickActionsSection({
    super.key,
    required this.onMyGroups,
    this.onCreateGroup,
    this.onJoinGroup,
    required this.onAddExpense,
    required this.onViewBalances,
    required this.onSettlements,
    this.onSettleUp,
    this.onReports,
    this.onCurrencyConverter,
    required this.onProfile,
    required this.onSettings,
  });

  final VoidCallback onMyGroups;
  final VoidCallback? onCreateGroup;
  final VoidCallback? onJoinGroup;
  final VoidCallback onAddExpense;
  final VoidCallback onViewBalances;
  final VoidCallback onSettlements;
  final VoidCallback? onSettleUp;
  final VoidCallback? onReports;
  final VoidCallback? onCurrencyConverter;
  final VoidCallback onProfile;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final primaryActions = [
      (
        label: 'Add Expense',
        icon: Icons.add_rounded,
        color: semantic.brandTeal,
        onTap: onAddExpense,
      ),
      if (onCreateGroup != null)
        (
          label: 'Create Group',
          icon: Icons.group_add_outlined,
          color: theme.colorScheme.primary,
          onTap: onCreateGroup!,
        ),
      if (onSettleUp != null)
        (
          label: 'Settle Up',
          icon: Icons.auto_fix_high_outlined,
          color: semantic.brandGold,
          onTap: onSettleUp!,
        ),
      if (onJoinGroup != null)
        (
          label: 'Join Group',
          icon: Icons.qr_code_2_rounded,
          color: theme.colorScheme.primary,
          onTap: onJoinGroup!,
        ),
    ];

    final secondaryActions = [
      (label: 'My Groups', icon: Icons.group_outlined, onTap: onMyGroups),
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
      if (onReports != null)
        (label: 'Reports', icon: Icons.bar_chart_rounded, onTap: onReports!),
      if (onCurrencyConverter != null)
        (
          label: 'Currency Converter',
          icon: Icons.currency_exchange_rounded,
          onTap: onCurrencyConverter!,
        ),
      (label: 'Profile', icon: Icons.person_outline_rounded, onTap: onProfile),
      (label: 'Settings', icon: Icons.settings_outlined, onTap: onSettings),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10, left: 2),
          child: Text(
            'Quick Actions',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 520
                ? primaryActions.length
                : (primaryActions.length >= 4 ? 4 : primaryActions.length);
            const spacing = 8.0;
            final itemWidth =
                (constraints.maxWidth - spacing * (columns - 1)) / columns;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final item in primaryActions)
                  SizedBox(
                    width: itemWidth < 72
                        ? (constraints.maxWidth - spacing) / 2
                        : itemWidth,
                    child: _PrimaryQuickActionButton(
                      label: item.label,
                      icon: item.icon,
                      accentColor: item.color,
                      onTap: item.onTap,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in secondaryActions)
              ActionChip(
                avatar: Icon(item.icon, size: 16, color: theme.colorScheme.primary),
                label: Text(item.label),
                onPressed: item.onTap,
              ),
          ],
        ),
      ],
    );
  }
}

class _PrimaryQuickActionButton extends StatelessWidget {
  const _PrimaryQuickActionButton({
    required this.label,
    required this.icon,
    required this.accentColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: AppRadii.mdAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: AppRadii.mdAll,
            border: Border.all(color: semantic.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.13),
                  borderRadius: AppRadii.smAll,
                ),
                child: Icon(icon, color: accentColor, size: 19),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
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
    this.groupSummaries = const <String, GroupBalanceSummary>{},
    required this.onViewAll,
    required this.onCreateGroup,
    required this.onSelectGroup,
  });

  final String currentUid;
  final List<Group> groups;
  final Map<String, GroupBalanceSummary> groupSummaries;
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
                      currentUid: currentUid,
                      balanceSummary: groupSummaries[latest[i].id],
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
    required this.currentUid,
    this.balanceSummary,
    required this.onTap,
  });

  final Group group;
  final bool isAdmin;
  final String currentUid;
  final GroupBalanceSummary? balanceSummary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final memberCount = group.memberIds.length;
    final currency = group.currencyCode.toUpperCase();
    MemberBalance? myBalance;
    if (balanceSummary != null && currentUid.isNotEmpty) {
      for (final b in balanceSummary!.memberBalances) {
        if (b.uid == currentUid) {
          myBalance = b;
          break;
        }
      }
    }
    String? balanceLabel;
    Color balanceColor = colorScheme.primary;
    if (myBalance != null) {
      if (myBalance.netBalanceMinor > 0) {
        balanceLabel =
            'Owed ${formatAmount(minorUnitsToAmount(myBalance.netBalanceMinor), currency)}';
        balanceColor = const Color(0xFF2E7D32);
      } else if (myBalance.netBalanceMinor < 0) {
        balanceLabel =
            'You owe ${formatAmount(minorUnitsToAmount(-myBalance.netBalanceMinor), currency)}';
        balanceColor = colorScheme.error;
      } else {
        balanceLabel = 'Settled';
        balanceColor = colorScheme.secondary;
      }
    }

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
                      if (balanceLabel != null)
                        _PillBadge(
                          label: balanceLabel,
                          color: balanceColor,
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

String _relativeTime(DateTime? date) {
  if (date == null) return 'Just now';
  final diff = DateTime.now().difference(date);
  if (diff.inSeconds < 60) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return _formatShortDate(date);
}

/// Compact overview statistics grid showing live role-aware counts without
/// mixing currencies.
class DashboardOverviewStatsGrid extends StatelessWidget {
  const DashboardOverviewStatsGrid({
    super.key,
    required this.groupCount,
    required this.unreadNotifications,
    required this.pendingSettlementRequests,
    required this.pendingJoinRequests,
    required this.suggestedSettlements,
    required this.isAdminOfAnyGroup,
    this.onTapGroups,
    this.onTapNotifications,
    this.onTapSettlementRequests,
    this.onTapJoinRequests,
    this.onTapSuggestions,
  });

  final int groupCount;
  final int unreadNotifications;
  final int pendingSettlementRequests;
  final int pendingJoinRequests;
  final int suggestedSettlements;
  final bool isAdminOfAnyGroup;
  final VoidCallback? onTapGroups;
  final VoidCallback? onTapNotifications;
  final VoidCallback? onTapSettlementRequests;
  final VoidCallback? onTapJoinRequests;
  final VoidCallback? onTapSuggestions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final stats = [
      (
        label: 'Groups',
        value: '$groupCount',
        icon: Icons.group_outlined,
        color: cs.primary,
        onTap: onTapGroups,
      ),
      (
        label: 'Unread Alerts',
        value: '$unreadNotifications',
        icon: Icons.notifications_outlined,
        color: unreadNotifications > 0 ? cs.error : cs.secondary,
        onTap: onTapNotifications,
      ),
      (
        label: isAdminOfAnyGroup ? 'Settlement Reviews' : 'My Requests',
        value: '$pendingSettlementRequests',
        icon: Icons.handshake_outlined,
        color: pendingSettlementRequests > 0
            ? const Color(0xFFEF6C00)
            : cs.secondary,
        onTap: onTapSettlementRequests,
      ),
      if (isAdminOfAnyGroup)
        (
          label: 'Join Requests',
          value: '$pendingJoinRequests',
          icon: Icons.person_add_outlined,
          color: pendingJoinRequests > 0 ? cs.primary : cs.secondary,
          onTap: onTapJoinRequests,
        ),
      (
        label: 'Suggested',
        value: '$suggestedSettlements',
        icon: Icons.auto_fix_high_outlined,
        color: cs.primary,
        onTap: onTapSuggestions,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 520 ? 3 : 2;
        const spacing = 10.0;
        final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final stat in stats)
              SizedBox(
                width: width,
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: stat.onTap,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: stat.color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(stat.icon, color: stat.color, size: 18),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  stat.value,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  stat.label,
                                  style: theme.textTheme.bodySmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Pair of a [JoinRequest] and its owning [Group].
class DashboardJoinRequestItem {
  const DashboardJoinRequestItem({required this.group, required this.request});
  final Group group;
  final JoinRequest request;
}

/// Admin-only preview card showing pending join requests across admin groups.
class PendingJoinRequestsCard extends StatelessWidget {
  const PendingJoinRequestsCard({
    super.key,
    required this.items,
    required this.onReview,
  });

  final List<DashboardJoinRequestItem> items;
  final ValueChanged<DashboardJoinRequestItem> onReview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final preview = items.length <= 3 ? items : items.sublist(0, 3);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.person_add_outlined, color: cs.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Pending Join Requests',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _PillBadge(label: '${items.length}', color: cs.primary),
              ],
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < preview.length; i++) ...[
              if (i > 0) const Divider(height: 14),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onReview(preview[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              preview[i].request.requesterName,
                              style: theme.textTheme.titleSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${preview[i].group.name} • ${_relativeTime(preview[i].request.requestedAt)}',
                              style: theme.textTheme.bodySmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => onReview(preview[i]),
                        child: const Text('Review'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Pair of a [SettlementRequest] and its owning [Group].
class DashboardSettlementRequestItem {
  const DashboardSettlementRequestItem({
    required this.group,
    required this.request,
  });
  final Group group;
  final SettlementRequest request;
}

/// Role-aware preview card for pending settlement requests.
class PendingSettlementRequestsCard extends StatelessWidget {
  const PendingSettlementRequestsCard({
    super.key,
    required this.items,
    required this.isAdminView,
    required this.memberName,
    required this.onReview,
  });

  final List<DashboardSettlementRequestItem> items;
  final bool isAdminView;
  final String Function(String uid) memberName;
  final ValueChanged<DashboardSettlementRequestItem> onReview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = items.length <= 3 ? items : items.sublist(0, 3);
    const accent = Color(0xFFEF6C00);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.pending_actions_outlined, color: accent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isAdminView
                        ? 'Pending Settlement Reviews'
                        : 'My Pending Settlements',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _PillBadge(label: '${items.length}', color: accent),
              ],
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < preview.length; i++) ...[
              if (i > 0) const Divider(height: 14),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onReview(preview[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${memberName(preview[i].request.paidBy)} → ${memberName(preview[i].request.receivedBy)}',
                              style: theme.textTheme.titleSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${preview[i].group.name} • ${formatAmount(preview[i].request.amount, preview[i].group.currencyCode)}',
                              style: theme.textTheme.bodySmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => onReview(preview[i]),
                        child: Text(isAdminView ? 'Review' : 'View'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Preview card for Smart Settlement Assistant suggestions (multi-currency safe).
class SmartSettlementPreviewCard extends StatelessWidget {
  const SmartSettlementPreviewCard({
    super.key,
    required this.items,
    required this.memberName,
    required this.onViewAll,
    required this.onSelectSuggestion,
  });

  final List<DashboardSuggestedPayment> items;
  final String Function(String uid) memberName;
  final VoidCallback onViewAll;
  final ValueChanged<DashboardSuggestedPayment> onSelectSuggestion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.auto_fix_high_outlined, color: cs.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Suggested Settlements',
                    style: theme.textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(onPressed: onViewAll, child: const Text('View All')),
              ],
            ),
            const SizedBox(height: 8),
            if (items.isEmpty)
              Text(
                'All groups are settled up.',
                style: theme.textTheme.bodyMedium,
              )
            else
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onSelectSuggestion(items[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${memberName(items[i].payment.fromUid)} → ${memberName(items[i].payment.toUid)}',
                                style: theme.textTheme.titleSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                items[i].group.name,
                                style: theme.textTheme.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _PillBadge(
                          label: formatAmount(
                            items[i].payment.amount,
                            items[i].group.currencyCode,
                          ),
                          color: cs.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

/// Pair of a [GroupActivity] record and its owning [Group].
class DashboardActivityItem {
  const DashboardActivityItem({required this.group, required this.activity});
  final Group group;
  final GroupActivity activity;
}

/// Preview card displaying the latest group activity events.
class RecentActivityPreviewCard extends StatelessWidget {
  const RecentActivityPreviewCard({
    super.key,
    required this.items,
    required this.onViewAll,
    required this.onSelectActivity,
  });

  final List<DashboardActivityItem> items;
  final VoidCallback onViewAll;
  final ValueChanged<DashboardActivityItem> onSelectActivity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.history_rounded, color: cs.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Recent Activity',
                    style: theme.textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(onPressed: onViewAll, child: const Text('View All')),
              ],
            ),
            const SizedBox(height: 8),
            if (items.isEmpty)
              Text(
                'No recent activity yet.',
                style: theme.textTheme.bodyMedium,
              )
            else
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onSelectActivity(items[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items[i].activity.description,
                          style: theme.textTheme.bodyMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${items[i].group.name} • ${_relativeTime(items[i].activity.createdAt)}',
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

/// Preview card displaying the latest in-app notifications with read/unread
/// distinction.
class RecentNotificationsPreviewCard extends StatelessWidget {
  const RecentNotificationsPreviewCard({
    super.key,
    required this.notifications,
    required this.unreadCount,
    required this.onViewAll,
    required this.onSelectNotification,
  });

  final List<AppNotification> notifications;
  final int unreadCount;
  final VoidCallback onViewAll;
  final ValueChanged<AppNotification> onSelectNotification;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.notifications_outlined, color: cs.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Recent Notifications',
                          style: theme.textTheme.titleLarge,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (unreadCount > 0) ...[
                        const SizedBox(width: 6),
                        _PillBadge(label: '$unreadCount', color: cs.error),
                      ],
                    ],
                  ),
                ),
                TextButton(onPressed: onViewAll, child: const Text('View All')),
              ],
            ),
            const SizedBox(height: 8),
            if (notifications.isEmpty)
              Text(
                'You are all caught up.',
                style: theme.textTheme.bodyMedium,
              )
            else
              for (var i = 0; i < notifications.length; i++) ...[
                if (i > 0) const Divider(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onSelectNotification(notifications[i]),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: notifications[i].isRead
                          ? Colors.transparent
                          : cs.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                notifications[i].title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: notifications[i].isRead
                                      ? FontWeight.w500
                                      : FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (!notifications[i].isRead)
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: cs.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          notifications[i].message,
                          style: theme.textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${notifications[i].groupName} • ${_relativeTime(notifications[i].createdAt)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.textTheme.bodySmall?.color
                                ?.withValues(alpha: 0.8),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}
