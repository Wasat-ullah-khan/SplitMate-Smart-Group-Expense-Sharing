import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/report_models.dart';
import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../services/report_service.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';
import '../widgets/report_charts.dart';

/// Read-only Reports & Analytics screen displaying period-filtered,
/// currency-separated spending summaries, category donut charts, monthly trend
/// bar charts, group comparisons, and detailed expense lists.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    required this.groupService,
    required this.expenseService,
    this.reportService = const ReportService(),
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final GroupService groupService;
  final ExpenseService expenseService;
  final ReportService reportService;
  final VoidCallback? onToggleTheme;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  List<Group> _groups = const <Group>[];
  Map<String, List<Expense>> _expensesByGroup = const {};
  final Map<String, UserProfile?> _memberProfiles = {};
  final Set<String> _requestedProfileUids = {};

  ReportPeriod _selectedPeriod = ReportPeriod.thisMonth;
  DateTime? _customStart;
  DateTime? _customEnd;
  String? _selectedCurrency; // null = All Currencies

  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final result = await widget.reportService.fetchUserReportInputs(
        groupService: widget.groupService,
        expenseService: widget.expenseService,
      );
      if (!mounted) return;
      setState(() {
        _groups = result.groups;
        _expensesByGroup = result.expensesByGroup;
        _isLoading = false;
      });
      _loadProfilesForExpenses(result.expensesByGroup);
    } on GroupServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } on ExpenseServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Could not load report data. Please try again.';
      });
    }
  }

  Future<void> _loadProfilesForExpenses(
    Map<String, List<Expense>> expensesByGroup,
  ) async {
    final missing = <String>{};
    for (final list in expensesByGroup.values) {
      for (final expense in list) {
        final uid = expense.paidBy.trim();
        if (uid.isNotEmpty && !_requestedProfileUids.contains(uid)) {
          missing.add(uid);
        }
      }
    }
    if (missing.isEmpty) return;

    _requestedProfileUids.addAll(missing);
    var changed = false;
    for (final uid in missing) {
      try {
        _memberProfiles[uid] =
            await widget.firestoreService.getUserProfile(uid);
        changed = true;
      } catch (_) {
        _memberProfiles[uid] = null;
      }
    }
    if (changed && mounted) {
      setState(() {});
    }
  }

  String _memberName(String uid) {
    final trimmed = uid.trim();
    final profile = _memberProfiles[trimmed];
    final profileName = profile?.displayName.trim() ?? '';
    if (profileName.isNotEmpty) return profileName;
    final currentUser = widget.authService.currentUser;
    if (currentUser != null && currentUser.uid == trimmed) {
      final authName = currentUser.displayName?.trim() ?? '';
      if (authName.isNotEmpty) return authName;
    }
    final email = profile?.email.trim() ?? '';
    if (email.isNotEmpty) return email;
    return 'Member';
  }

  String _formatDate(DateTime? date) {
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

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final initialStart = _customStart ?? DateTime(now.year, now.month, 1);
    final initialEnd = _customEnd ?? now;

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: DateTimeRange(start: initialStart, end: initialEnd),
    );
    if (picked == null || !mounted) return;
    if (picked.start.isAfter(picked.end)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Start date cannot be after end date.')),
      );
      return;
    }
    setState(() {
      _selectedPeriod = ReportPeriod.custom;
      _customStart = picked.start;
      _customEnd = picked.end;
    });
  }

  void _showCategoryDetails(
    CategorySpending category,
    ExpenseReportData report,
  ) {
    final items = report.detailedExpenses
        .where(
          (item) =>
              item.expense.currencyCode.toUpperCase() ==
                  category.currencyCode &&
              (item.expense.category.trim().isNotEmpty
                      ? item.expense.category.trim()
                      : 'Other') ==
                  category.category,
        )
        .toList(growable: false);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Row(
                    children: [
                      Icon(
                        iconForExpenseCategory(category.category),
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${category.category} (${category.currencyCode})',
                          style: theme.textTheme.titleLarge,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        formatAmount(category.total, category.currencyCode),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No expenses in this category.'),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(16),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 16),
                      itemBuilder: (_, index) {
                        final item = items[index];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(item.expense.title),
                          subtitle: Text(
                            '${item.group.name} • Paid by ${_memberName(item.expense.paidBy)} • ${_formatDate(item.expense.createdAt ?? item.expense.updatedAt)}',
                          ),
                          trailing: Text(
                            formatAmount(
                              item.expense.amount,
                              item.expense.currencyCode,
                            ),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            Navigator.of(context).pushNamed(
                              AppRoutes.expenseDetails,
                              arguments: ExpenseDetailsArgs(
                                group: item.group,
                                expenseId: item.expense.id,
                                initialExpense: item.expense,
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUid = widget.authService.currentUser?.uid.trim() ?? '';

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Reports & Analytics',
        showBackButton: false,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
        actions: [
          IconButton(
            tooltip: 'Refresh Reports',
            onPressed: _isLoading ? null : _loadData,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      drawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.reports,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
      body: SafeArea(
        child: _isLoading
            ? const LoadingIndicator(message: 'Loading reports...')
            : (_errorMessage != null
                ? Center(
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
                                AuthStatusBanner(
                                  message: _errorMessage!,
                                  isError: true,
                                ),
                                const SizedBox(height: 16),
                                CustomButton(
                                  label: 'Retry',
                                  icon: Icons.refresh_rounded,
                                  isOutlined: true,
                                  onPressed: _loadData,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : _buildReportContent(theme, currentUid)),
      ),
    );
  }

  Widget _buildReportContent(ThemeData theme, String currentUid) {
    final report = widget.reportService.buildReport(
      currentUid: currentUid,
      groups: _groups,
      expensesByGroup: _expensesByGroup,
      period: _selectedPeriod,
      selectedCurrency: _selectedCurrency,
      customStart: _customStart,
      customEnd: _customEnd,
    );

    final periodLabel = _selectedPeriod == ReportPeriod.custom &&
            _customStart != null &&
            _customEnd != null
        ? '${_formatDate(_customStart)} – ${_formatDate(_customEnd)}'
        : '${_formatDate(report.dateRange.start)} – ${_formatDate(report.dateRange.end)}';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FiltersCard(
                selectedPeriod: _selectedPeriod,
                selectedCurrency: _selectedCurrency,
                periodRangeLabel: periodLabel,
                onPeriodChanged: (period) {
                  if (period == ReportPeriod.custom) {
                    _pickCustomRange();
                  } else {
                    setState(() {
                      _selectedPeriod = period;
                    });
                  }
                },
                onCurrencyChanged: (currency) {
                  setState(() {
                    _selectedCurrency = currency;
                  });
                },
              ),
              const SizedBox(height: 16),
              if (report.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      children: [
                        Icon(
                          Icons.bar_chart_rounded,
                          size: 44,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No Expenses Found',
                          style: theme.textTheme.headlineMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'No expenses match the selected period and currency filter.',
                          style: theme.textTheme.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                _OverviewCard(report: report),
                const SizedBox(height: 16),
                for (final currencySummary in report.currencySummaries) ...[
                  if (currencySummary.expenseCount > 0) ...[
                    _CategoryBreakdownCard(
                      summary: currencySummary,
                      onTapCategory: (category) =>
                          _showCategoryDetails(category, report),
                    ),
                    const SizedBox(height: 16),
                    _MonthlyTrendsCard(summary: currencySummary),
                    const SizedBox(height: 16),
                  ],
                  if (currencySummary.groupComparison.isNotEmpty) ...[
                    _GroupComparisonCard(
                      summary: currencySummary,
                      periodLabel: periodLabel,
                      onTapGroup: (group) {
                        Navigator.of(context).pushNamed(
                          AppRoutes.groupDetails,
                          arguments: group,
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                  ],
                ],
                _DetailedExpensesCard(
                  items: report.detailedExpenses,
                  memberName: _memberName,
                  formatDate: _formatDate,
                  onTapItem: (item) {
                    Navigator.of(context).pushNamed(
                      AppRoutes.expenseDetails,
                      arguments: ExpenseDetailsArgs(
                        group: item.group,
                        expenseId: item.expense.id,
                        initialExpense: item.expense,
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FiltersCard extends StatelessWidget {
  const _FiltersCard({
    required this.selectedPeriod,
    required this.selectedCurrency,
    required this.periodRangeLabel,
    required this.onPeriodChanged,
    required this.onCurrencyChanged,
  });

  final ReportPeriod selectedPeriod;
  final String? selectedCurrency;
  final String periodRangeLabel;
  final ValueChanged<ReportPeriod> onPeriodChanged;
  final ValueChanged<String?> onCurrencyChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currencyOptions = <String?>[
      null,
      ...kSupportedCurrencies.map((c) => c.code),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Filters', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final period in ReportPeriod.values)
                  ChoiceChip(
                    label: Text(period.label),
                    selected: selectedPeriod == period,
                    onSelected: (_) => onPeriodChanged(period),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Period: $periodRangeLabel',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String?>(
              key: ValueKey('currency_$selectedCurrency'),
              initialValue: selectedCurrency,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Currency Filter',
                prefixIcon: Icon(Icons.currency_exchange_rounded),
              ),
              items: currencyOptions
                  .map(
                    (code) => DropdownMenuItem<String?>(
                      value: code,
                      child: Text(
                        code == null
                            ? 'All Currencies'
                            : currencyDisplayLabel(code),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(growable: false),
              onChanged: onCurrencyChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.report});

  final ExpenseReportData report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final activeSummaries = report.currencySummaries
        .where((s) => s.expenseCount > 0)
        .toList(growable: false);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Expense Overview', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(
              'Number of Expenses: ${report.totalExpenseCount}',
              style: theme.textTheme.titleMedium?.copyWith(
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < activeSummaries.length; i++) ...[
              if (i > 0) const Divider(height: 20),
              Builder(
                builder: (context) {
                  final s = activeSummaries[i];
                  final highest = s.highestExpense;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.currencyCode,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 20,
                        runSpacing: 10,
                        children: [
                          _OverviewStat(
                            label: 'Total Expenses',
                            value: formatAmount(s.totalExpenses, s.currencyCode),
                          ),
                          _OverviewStat(
                            label: 'Average Expense',
                            value: formatAmount(
                              s.averageExpense,
                              s.currencyCode,
                            ),
                          ),
                        ],
                      ),
                      if (highest != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Highest: ${highest.expense.title} — ${formatAmount(highest.expense.amount, highest.expense.currencyCode)} (${highest.group.name})',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OverviewStat extends StatelessWidget {
  const _OverviewStat({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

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
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _CategoryBreakdownCard extends StatelessWidget {
  const _CategoryBreakdownCard({
    required this.summary,
    required this.onTapCategory,
  });

  final CurrencyReportSummary summary;
  final ValueChanged<CategorySpending> onTapCategory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = buildCategoryChartPalette(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Expense Breakdown by Category (${summary.currencyCode})',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Center(
              child: CategoryDonutChart(
                categories: summary.categoryBreakdown,
                currencyCode: summary.currencyCode,
                totalExpenses: summary.totalExpenses,
              ),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < summary.categoryBreakdown.length; i++) ...[
              if (i > 0) const Divider(height: 12),
              Builder(
                builder: (context) {
                  final cat = summary.categoryBreakdown[i];
                  final color = palette[i % palette.length];
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onTapCategory(cat),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              iconForExpenseCategory(cat.category),
                              color: color,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cat.category,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${cat.expenseCount} ${cat.expenseCount == 1 ? 'expense' : 'expenses'} • ${cat.percentage.toStringAsFixed(1)}%',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Text(
                            formatAmount(cat.total, cat.currencyCode),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MonthlyTrendsCard extends StatelessWidget {
  const _MonthlyTrendsCard({required this.summary});

  final CurrencyReportSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Monthly Spending Trends (${summary.currencyCode})',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            MonthlyTrendBarChart(
              points: summary.monthlyTrends,
              currencyCode: summary.currencyCode,
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupComparisonCard extends StatelessWidget {
  const _GroupComparisonCard({
    required this.summary,
    required this.periodLabel,
    required this.onTapGroup,
  });

  final CurrencyReportSummary summary;
  final String periodLabel;
  final ValueChanged<Group> onTapGroup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Spending by Group (${summary.currencyCode})',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(periodLabel, style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            for (var i = 0; i < summary.groupComparison.length; i++) ...[
              if (i > 0) const Divider(height: 16),
              Builder(
                builder: (context) {
                  final entry = summary.groupComparison[i];
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onTapGroup(entry.group),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.group.name,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${entry.expenseCount} ${entry.expenseCount == 1 ? 'expense' : 'expenses'}'
                                  '${entry.highestExpense != null ? ' • High: ${formatAmount(entry.highestExpense!.amount, entry.currencyCode)}' : ''}',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatAmount(entry.total, entry.currencyCode),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailedExpensesCard extends StatelessWidget {
  const _DetailedExpensesCard({
    required this.items,
    required this.memberName,
    required this.formatDate,
    required this.onTapItem,
  });

  final List<ReportExpenseItem> items;
  final String Function(String uid) memberName;
  final String Function(DateTime? date) formatDate;
  final ValueChanged<ReportExpenseItem> onTapItem;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Detailed Expense Report (${items.length})',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 16),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onTapItem(items[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              items[i].expense.title,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${items[i].group.name} • ${items[i].expense.category} • Paid by ${memberName(items[i].expense.paidBy)}',
                              style: theme.textTheme.bodySmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              formatDate(
                                items[i].expense.createdAt ??
                                    items[i].expense.updatedAt,
                              ),
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatAmount(
                          items[i].expense.amount,
                          items[i].expense.currencyCode,
                        ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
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
