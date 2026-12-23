import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Displays real-time expense history for a SplitMate group, newest first.
class ExpenseHistoryScreen extends StatefulWidget {
  const ExpenseHistoryScreen({
    super.key,
    required this.group,
    required this.firestoreService,
    required this.expenseService,
    this.authService,
    this.onToggleTheme,
  });

  final Group group;
  final FirestoreService firestoreService;
  final ExpenseService expenseService;
  final AuthService? authService;
  final VoidCallback? onToggleTheme;

  @override
  State<ExpenseHistoryScreen> createState() => _ExpenseHistoryScreenState();
}

class _ExpenseHistoryScreenState extends State<ExpenseHistoryScreen> {
  late Stream<List<Expense>> _expensesStream;
  Map<String, UserProfile?> _memberProfiles = {};

  @override
  void initState() {
    super.initState();
    _expensesStream = widget.expenseService.watchGroupExpenses(widget.group.id);
    _loadMemberProfiles();
  }

  Future<void> _loadMemberProfiles() async {
    final profiles = <String, UserProfile?>{};
    for (final uid in widget.group.memberIds) {
      try {
        profiles[uid] = await widget.firestoreService.getUserProfile(uid);
      } catch (_) {
        profiles[uid] = null;
      }
    }
    if (!mounted) return;
    setState(() {
      _memberProfiles = profiles;
    });
  }

  void _retry() {
    setState(() {
      _expensesStream =
          widget.expenseService.watchGroupExpenses(widget.group.id);
    });
  }

  String _memberName(String uid) {
    final raw = _memberProfiles[uid]?.displayName.trim() ?? '';
    return raw.isNotEmpty ? raw : 'Member';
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

  void _openAddExpense() {
    Navigator.of(context).pushNamed(
      AppRoutes.addExpense,
      arguments: AddExpenseArgs(group: widget.group),
    );
  }

  void _openExpenseDetails(Expense expense) {
    Navigator.of(context).pushNamed(
      AppRoutes.expenseDetails,
      arguments: ExpenseDetailsArgs(
        group: widget.group,
        expenseId: expense.id,
        initialExpense: expense,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CommonAppBar(
        title: 'Expense History',
        showBackButton: true,
        showDrawerButton: widget.authService != null,
        onToggleTheme: widget.onToggleTheme,
        actions: [
          IconButton(
            tooltip: 'Add Expense',
            onPressed: _openAddExpense,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      endDrawer: widget.authService == null
          ? null
          : AppNavigationDrawer(
              currentDestination: AppDrawerDestination.groups,
              isChildScreen: true,
              authService: widget.authService!,
              firestoreService: widget.firestoreService,
            ),
      body: SafeArea(
        child: StreamBuilder<List<Expense>>(
          stream: _expensesStream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData &&
                !snapshot.hasError) {
              return const LoadingIndicator(message: 'Loading expenses...');
            }

            if (snapshot.hasError) {
              final error = snapshot.error;
              final message = error is ExpenseServiceException
                  ? error.message
                  : 'Could not load expenses. Please try again.';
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
                              onPressed: _retry,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            final expenses = snapshot.data ?? const <Expense>[];
            if (expenses.isEmpty) {
              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.receipt_long_outlined,
                                size: 40,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              'No Expenses Yet',
                              style:
                                  Theme.of(context).textTheme.headlineMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Add the first expense for ${widget.group.name} to start tracking shared spending.',
                              style: Theme.of(context).textTheme.bodyMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 24),
                            CustomButton(
                              label: 'Add First Expense',
                              icon: Icons.add_rounded,
                              onPressed: _openAddExpense,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${expenses.length} ${expenses.length == 1 ? 'expense' : 'expenses'}',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          SizedBox(
                            height: 40,
                            child: ElevatedButton.icon(
                              onPressed: _openAddExpense,
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('Add Expense'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                        itemCount: expenses.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final expense = expenses[index];
                          return _ExpenseCard(
                            expense: expense,
                            payerName: _memberName(expense.paidBy),
                            dateLabel: _formatDate(
                              expense.createdAt ?? expense.updatedAt,
                            ),
                            onTap: () => _openExpenseDetails(expense),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({
    required this.expense,
    required this.payerName,
    required this.dateLabel,
    required this.onTap,
  });

  final Expense expense;
  final String payerName;
  final String dateLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.receipt_long_outlined,
                  color: colorScheme.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            expense.title,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatAmount(expense.amount, expense.currencyCode),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Paid by $payerName • $dateLabel',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _MiniBadge(
                          label: expense.category,
                          color: colorScheme.secondary,
                        ),
                        _MiniBadge(
                          label: expense.splitType.label,
                          color: colorScheme.primary,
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
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}
