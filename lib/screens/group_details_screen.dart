import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Displays detailed information, members, expenses, and creator actions for a group.
class GroupDetailsScreen extends StatefulWidget {
  const GroupDetailsScreen({
    super.key,
    required this.groupId,
    this.initialGroup,
    required this.authService,
    required this.firestoreService,
    required this.groupService,
    this.expenseService,
    this.onToggleTheme,
  });

  final String groupId;
  final Group? initialGroup;
  final AuthService authService;
  final FirestoreService firestoreService;
  final GroupService groupService;
  final ExpenseService? expenseService;
  final VoidCallback? onToggleTheme;

  @override
  State<GroupDetailsScreen> createState() => _GroupDetailsScreenState();
}

class _GroupDetailsScreenState extends State<GroupDetailsScreen> {
  Group? _group;
  Map<String, UserProfile?> _memberProfiles = {};
  double? _totalExpenses;
  bool _isLoadingExpensesTotal = false;
  bool _isLoading = true;
  bool _isLoadingMembers = false;
  bool _isDeleting = false;
  String? _errorMessage;
  String? _actionErrorMessage;

  @override
  void initState() {
    super.initState();
    _group = widget.initialGroup;
    _loadGroup();
  }

  Future<void> _loadGroup() async {
    setState(() {
      _isLoading = _group == null;
      _errorMessage = null;
      _actionErrorMessage = null;
    });

    try {
      final fetched = await widget.groupService.getGroup(widget.groupId);
      if (!mounted) return;
      if (fetched == null) {
        setState(() {
          _group = null;
          _isLoading = false;
          _errorMessage = 'This group could not be found.';
        });
        return;
      }

      setState(() {
        _group = fetched;
        _isLoading = false;
      });
      await Future.wait([
        _loadMemberProfiles(fetched.memberIds),
        _loadExpensesTotal(fetched.id),
      ]);
    } on GroupServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Could not load group details. Please try again.';
      });
    }
  }

  Future<void> _loadMemberProfiles(List<String> memberIds) async {
    if (memberIds.isEmpty) return;

    setState(() {
      _isLoadingMembers = true;
    });

    final profiles = <String, UserProfile?>{};
    for (final uid in memberIds) {
      try {
        profiles[uid] = await widget.firestoreService.getUserProfile(uid);
      } catch (_) {
        profiles[uid] = null;
      }
    }

    if (!mounted) return;
    setState(() {
      _memberProfiles = profiles;
      _isLoadingMembers = false;
    });
  }

  Future<void> _loadExpensesTotal(String groupId) async {
    final expenseService = widget.expenseService;
    if (expenseService == null) return;

    setState(() {
      _isLoadingExpensesTotal = true;
    });

    try {
      final expenses = await expenseService.getGroupExpenses(groupId);
      var totalCents = 0;
      for (final expense in expenses) {
        totalCents += amountToMinorUnits(expense.amount);
      }
      if (!mounted) return;
      setState(() {
        _totalExpenses = minorUnitsToAmount(totalCents);
        _isLoadingExpensesTotal = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _totalExpenses = null;
        _isLoadingExpensesTotal = false;
      });
    }
  }

  Future<void> _handleAddExpense() async {
    final group = _group;
    if (group == null) return;

    await Navigator.of(context).pushNamed(
      AppRoutes.addExpense,
      arguments: AddExpenseArgs(group: group),
    );
    if (mounted) {
      await _loadExpensesTotal(group.id);
    }
  }

  Future<void> _handleViewExpenses() async {
    final group = _group;
    if (group == null) return;

    await Navigator.of(context).pushNamed(
      AppRoutes.expenseHistory,
      arguments: group,
    );
    if (mounted) {
      await _loadExpensesTotal(group.id);
    }
  }

  Future<void> _handleEdit() async {
    final group = _group;
    if (group == null) return;

    final updated = await Navigator.of(context).pushNamed(
      AppRoutes.editGroup,
      arguments: group,
    );

    if (updated == true && mounted) {
      await _loadGroup();
    }
  }

  Future<void> _confirmDelete() async {
    final group = _group;
    if (group == null || _isDeleting) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Delete Group'),
          content: Text(
            'Are you sure you want to delete "${group.name}"? This group will be permanently removed.',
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
      await widget.groupService.deleteGroup(group.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Group "${group.name}" was deleted.')),
      );
      Navigator.of(context).popUntil(
        (route) => route.settings.name == AppRoutes.groups || route.isFirst,
      );
    } on GroupServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isDeleting = false;
        _actionErrorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isDeleting = false;
        _actionErrorMessage = 'Could not delete the group. Please try again.';
      });
    }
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
    final monthName = months[date.month - 1];
    return '${date.day} $monthName ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final currentUid = widget.authService.currentUser?.uid;
    final group = _group;
    final isCreator =
        group != null && currentUid != null && group.createdBy == currentUid;

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Group Details',
        onToggleTheme: widget.onToggleTheme,
      ),
      body: SafeArea(
        child: _buildBody(theme, colorScheme, group, isCreator),
      ),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    ColorScheme colorScheme,
    Group? group,
    bool isCreator,
  ) {
    if (_isLoading) {
      return const LoadingIndicator(message: 'Loading group details...');
    }

    if (_errorMessage != null && group == null) {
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
                    AuthStatusBanner(message: _errorMessage!, isError: true),
                    const SizedBox(height: 16),
                    CustomButton(
                      label: 'Retry',
                      icon: Icons.refresh_rounded,
                      isOutlined: true,
                      onPressed: _loadGroup,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (group == null) {
      return const Center(child: Text('Group not found.'));
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_errorMessage != null) ...[
                AuthStatusBanner(message: _errorMessage!, isError: true),
                const SizedBox(height: 12),
              ],
              if (_actionErrorMessage != null) ...[
                AuthStatusBanner(message: _actionErrorMessage!, isError: true),
                const SizedBox(height: 12),
              ],
              // Group Information section
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colorScheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.group_outlined,
                              color: colorScheme.primary,
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  group.name,
                                  style: theme.textTheme.headlineMedium,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Group Information',
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const Divider(height: 1),
                      const SizedBox(height: 16),
                      _InfoRow(
                        icon: Icons.notes_rounded,
                        label: 'Description',
                        value: group.description.isNotEmpty
                            ? group.description
                            : 'No description provided.',
                      ),
                      const SizedBox(height: 14),
                      _InfoRow(
                        icon: Icons.currency_exchange_rounded,
                        label: 'Currency',
                        value: currencyDisplayLabel(group.currencyCode),
                      ),
                      const SizedBox(height: 14),
                      _InfoRow(
                        icon: Icons.calendar_today_outlined,
                        label: 'Created',
                        value: _formatDate(group.createdAt),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Members section
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Members',
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                          Text(
                            '${group.memberIds.length} ${group.memberIds.length == 1 ? 'member' : 'members'}',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_isLoadingMembers)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: LoadingIndicator(
                            message: 'Loading members...',
                          ),
                        )
                      else
                        ...group.memberIds.map((uid) {
                          final profile = _memberProfiles[uid];
                          final rawName = profile?.displayName.trim() ?? '';
                          final displayName =
                              rawName.isNotEmpty ? rawName : 'Member';
                          final isAdmin = uid == group.createdBy;
                          return _MemberTile(
                            displayName: displayName,
                            isAdmin: isAdmin,
                          );
                        }),
                    ],
                  ),
                ),
              ),
              if (widget.expenseService != null) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Expenses',
                                style: theme.textTheme.titleLarge,
                              ),
                            ),
                            if (_isLoadingExpensesTotal)
                              const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            else if (_totalExpenses != null)
                              Text(
                                formatAmount(
                                  _totalExpenses!,
                                  group.currencyCode,
                                ),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: colorScheme.primary,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        CustomButton(
                          label: 'Add Expense',
                          icon: Icons.add_rounded,
                          onPressed: _isDeleting ? null : _handleAddExpense,
                        ),
                        const SizedBox(height: 12),
                        CustomButton(
                          label: 'View Expense History',
                          icon: Icons.receipt_long_outlined,
                          isOutlined: true,
                          onPressed: _isDeleting ? null : _handleViewExpenses,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (isCreator) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Group Actions',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 14),
                        CustomButton(
                          label: 'Edit Group',
                          icon: Icons.edit_outlined,
                          onPressed: _isDeleting ? null : _handleEdit,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _isDeleting ? null : _confirmDelete,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colorScheme.error,
                            side: BorderSide(
                              color: colorScheme.error,
                              width: 1.5,
                            ),
                          ),
                          icon: _isDeleting
                              ? SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colorScheme.error,
                                  ),
                                )
                              : const Icon(Icons.delete_outline_rounded),
                          label: const Text('Delete Group'),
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
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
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
              Text(value, style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      ],
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.displayName,
    required this.isAdmin,
  });

  final String displayName;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final initial = displayName.isNotEmpty
        ? displayName.characters.first.toUpperCase()
        : 'M';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: colorScheme.primary.withValues(alpha: 0.14),
            child: Text(
              initial,
              style: TextStyle(
                color: colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              displayName,
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (isAdmin)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Group Admin',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
