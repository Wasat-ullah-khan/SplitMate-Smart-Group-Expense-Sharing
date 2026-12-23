import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../theme/app_radii.dart';
import '../theme/app_semantic_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Displays complete details, participants, shares, and creator actions for an expense.
class ExpenseDetailsScreen extends StatefulWidget {
  const ExpenseDetailsScreen({
    super.key,
    required this.group,
    required this.expenseId,
    this.initialExpense,
    required this.authService,
    required this.firestoreService,
    required this.expenseService,
    this.onToggleTheme,
  });

  final Group group;
  final String expenseId;
  final Expense? initialExpense;
  final AuthService authService;
  final FirestoreService firestoreService;
  final ExpenseService expenseService;
  final VoidCallback? onToggleTheme;

  @override
  State<ExpenseDetailsScreen> createState() => _ExpenseDetailsScreenState();
}

class _ExpenseDetailsScreenState extends State<ExpenseDetailsScreen> {
  Expense? _expense;
  Map<String, UserProfile?> _memberProfiles = {};
  bool _isLoading = true;
  bool _isDeleting = false;
  String? _errorMessage;
  String? _actionErrorMessage;

  @override
  void initState() {
    super.initState();
    _expense = widget.initialExpense;
    _loadExpense();
  }

  Future<void> _loadExpense() async {
    setState(() {
      _isLoading = _expense == null;
      _errorMessage = null;
      _actionErrorMessage = null;
    });

    try {
      final fetched = await widget.expenseService.getExpense(
        groupId: widget.group.id,
        expenseId: widget.expenseId,
      );
      if (!mounted) return;
      if (fetched == null) {
        setState(() {
          _expense = null;
          _isLoading = false;
          _errorMessage = 'This expense could not be found.';
        });
        return;
      }

      setState(() {
        _expense = fetched;
        _isLoading = false;
      });
      await _loadMemberProfiles({
        fetched.paidBy,
        ...fetched.participantIds,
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
        _errorMessage = 'Could not load expense details. Please try again.';
      });
    }
  }

  Future<void> _loadMemberProfiles(Set<String> uids) async {
    final profiles = <String, UserProfile?>{};
    for (final uid in uids) {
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

  Future<void> _handleEdit() async {
    final expense = _expense;
    if (expense == null) return;

    final updated = await Navigator.of(context).pushNamed(
      AppRoutes.editExpense,
      arguments: AddExpenseArgs(
        group: widget.group,
        existingExpense: expense,
      ),
    );

    if (updated is Expense && mounted) {
      setState(() {
        _expense = updated;
      });
      await _loadExpense();
    }
  }

  Future<void> _confirmDelete() async {
    final expense = _expense;
    if (expense == null || _isDeleting) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Delete Expense'),
          content: Text(
            'Are you sure you want to delete "${expense.title}"? This expense will be permanently removed.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(foregroundColor: colorScheme.error),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isDeleting = true;
      _actionErrorMessage = null;
    });

    try {
      await widget.expenseService.deleteExpense(
        groupId: widget.group.id,
        expenseId: expense.id,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Expense "${expense.title}" deleted.')),
      );
      Navigator.of(context).pop(true);
    } on ExpenseServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isDeleting = false;
        _actionErrorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isDeleting = false;
        _actionErrorMessage = 'Could not delete the expense. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.semanticColors;
    final currentUid = widget.authService.currentUser?.uid;
    final expense = _expense;
    final isCreator =
        expense != null && currentUid != null && expense.createdBy == currentUid;

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Expense Details',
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
        child: _isLoading
            ? const LoadingIndicator(message: 'Loading expense details...')
            : _errorMessage != null && expense == null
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
                                  onPressed: _loadExpense,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : expense == null
                    ? const Center(child: Text('Expense not found.'))
                    : Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_actionErrorMessage != null) ...[
                                  AuthStatusBanner(
                                    message: _actionErrorMessage!,
                                    isError: true,
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                Card(
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(20),
                                        decoration: BoxDecoration(
                                          color: semantic.heroBackground,
                                          border: Border(
                                            bottom: BorderSide(
                                              color: semantic.heroBorder,
                                            ),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    expense.title,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: theme
                                                        .textTheme.headlineMedium
                                                        ?.copyWith(
                                                      color: semantic
                                                          .heroForeground,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 10,
                                                    vertical: 4,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: semantic.brandTeal
                                                        .withValues(alpha: 0.22),
                                                    borderRadius:
                                                        AppRadii.pillAll,
                                                    border: Border.all(
                                                      color: semantic.brandTeal
                                                          .withValues(
                                                        alpha: 0.45,
                                                      ),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    expense.category,
                                                    style: AppTextStyles
                                                        .statusBadge(
                                                      semantic.heroForeground,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                            Text(
                                              'EXPENSE AMOUNT',
                                              style: AppTextStyles.sectionLabel(
                                                semantic.heroMuted,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerLeft,
                                              child: Text(
                                                formatAmount(
                                                  expense.amount,
                                                  expense.currencyCode,
                                                ),
                                                style: AppTextStyles.amountHero(
                                                  semantic.heroForeground,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(20),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _DetailRow(
                                              icon: Icons.notes_rounded,
                                              label: 'Description',
                                              value: expense.description.isNotEmpty
                                                  ? expense.description
                                                  : 'No description provided.',
                                            ),
                                            const SizedBox(height: 12),
                                            _DetailRow(
                                              icon: Icons.category_outlined,
                                              label: 'Category',
                                              value: expense.category,
                                            ),
                                            const SizedBox(height: 12),
                                            _DetailRow(
                                              icon: Icons.person_outline_rounded,
                                              label: 'Paid By',
                                              value: _memberName(expense.paidBy),
                                            ),
                                            const SizedBox(height: 12),
                                            _DetailRow(
                                              icon: Icons.balance_outlined,
                                              label: 'Split Type',
                                              value: expense.splitType.label,
                                            ),
                                            const SizedBox(height: 12),
                                            _DetailRow(
                                              icon: Icons
                                                  .calendar_today_outlined,
                                              label: 'Created',
                                              value: _formatDate(
                                                expense.createdAt,
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                            _DetailRow(
                                              icon: Icons.tag_rounded,
                                              label: 'Expense ID',
                                              value: expense.id,
                                              selectable: true,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                'Participants & Shares',
                                                style:
                                                    theme.textTheme.titleLarge,
                                              ),
                                            ),
                                            Text(
                                              '${expense.participantIds.length} ${expense.participantIds.length == 1 ? 'person' : 'people'}',
                                              style: theme.textTheme.bodyMedium,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 12),
                                        ...expense.participantIds.map((uid) {
                                          final share =
                                              expense.splits[uid] ?? 0.0;
                                          return Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 6,
                                            ),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    _memberName(uid),
                                                    style: theme
                                                        .textTheme.titleMedium,
                                                  ),
                                                ),
                                                Text(
                                                  formatAmount(
                                                    share,
                                                    expense.currencyCode,
                                                  ),
                                                  style: theme
                                                      .textTheme.titleMedium
                                                      ?.copyWith(
                                                    color: colorScheme.primary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        }),
                                      ],
                                    ),
                                  ),
                                ),
                                if (isCreator) ...[
                                  const SizedBox(height: 16),
                                  Card(
                                    child: Padding(
                                      padding: const EdgeInsets.all(20),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Text(
                                            'Expense Actions',
                                            style: theme.textTheme.titleLarge,
                                          ),
                                          const SizedBox(height: 14),
                                          CustomButton(
                                            label: 'Edit Expense',
                                            icon: Icons.edit_outlined,
                                            onPressed:
                                                _isDeleting ? null : _handleEdit,
                                          ),
                                          const SizedBox(height: 12),
                                          OutlinedButton.icon(
                                            onPressed: _isDeleting
                                                ? null
                                                : _confirmDelete,
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor:
                                                  colorScheme.error,
                                              side: BorderSide(
                                                color: colorScheme.error,
                                                width: 1.5,
                                              ),
                                            ),
                                            icon: _isDeleting
                                                ? SizedBox(
                                                    height: 18,
                                                    width: 18,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: colorScheme.error,
                                                    ),
                                                  )
                                                : const Icon(
                                                    Icons
                                                        .delete_outline_rounded,
                                                  ),
                                            label: const Text('Delete Expense'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.selectable = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 2),
              selectable
                  ? SelectableText(value, style: theme.textTheme.bodyLarge)
                  : Text(value, style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      ],
    );
  }
}
