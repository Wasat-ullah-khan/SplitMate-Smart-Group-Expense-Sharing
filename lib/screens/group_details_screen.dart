import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/activity_service.dart';
import '../services/auth_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../theme/app_radii.dart';
import '../theme/app_semantic_colors.dart';
import '../theme/app_text_styles.dart';
import '../utils/validators.dart';
import '../widgets/activity_timeline.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';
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
    this.activityService,
    this.hasSettlements = false,
    this.hasInvitations = false,
    this.onToggleTheme,
  });

  final String groupId;
  final Group? initialGroup;
  final AuthService authService;
  final FirestoreService firestoreService;
  final GroupService groupService;
  final ExpenseService? expenseService;
  final ActivityService? activityService;
  final bool hasSettlements;
  final bool hasInvitations;
  final VoidCallback? onToggleTheme;

  @override
  State<GroupDetailsScreen> createState() => _GroupDetailsScreenState();
}

class _GroupDetailsScreenState extends State<GroupDetailsScreen> {
  final _membersSectionKey = GlobalKey();
  Group? _group;
  Map<String, UserProfile?> _memberProfiles = {};
  double? _totalExpenses;
  bool _isLoadingExpensesTotal = false;
  bool _isLoading = true;
  bool _isLoadingMembers = false;
  bool _isDeleting = false;
  bool _showingActivity = false;
  String? _removingMemberUid;
  String? _errorMessage;
  String? _actionErrorMessage;
  String? _membersErrorMessage;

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
        _loadMemberProfiles(fetched),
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

  Future<void> _loadMemberProfiles(Group group) async {
    final uidsToLoad = _orderedMemberUids(group);
    if (uidsToLoad.isEmpty) return;

    setState(() {
      _isLoadingMembers = true;
      _membersErrorMessage = null;
    });

    final profiles = <String, UserProfile?>{};
    String? firstError;
    for (final uid in uidsToLoad) {
      try {
        profiles[uid] = await widget.firestoreService.getUserProfile(uid);
      } on FirestoreServiceException catch (e) {
        profiles[uid] = null;
        firstError ??= e.message;
      } catch (_) {
        profiles[uid] = null;
        firstError ??= 'Could not load some member profiles. Please try again.';
      }
    }

    if (!mounted) return;
    setState(() {
      _memberProfiles = profiles;
      _membersErrorMessage = firstError;
      _isLoadingMembers = false;
    });
  }

  ({String displayName, String email}) _resolveMemberIdentity({
    required String uid,
    required bool isAdmin,
  }) {
    final profile = _memberProfiles[uid];
    final currentUser = widget.authService.currentUser;
    final isCurrentUser = currentUser != null && currentUser.uid == uid;

    final profileName = profile?.displayName.trim() ?? '';
    final authName = isCurrentUser ? (currentUser.displayName?.trim() ?? '') : '';
    final displayName = profileName.isNotEmpty
        ? profileName
        : (authName.isNotEmpty
            ? authName
            : (isAdmin ? 'Name unavailable' : 'Member'));

    final profileEmail = profile?.email.trim() ?? '';
    final authEmail = isCurrentUser ? (currentUser.email?.trim() ?? '') : '';
    final email = profileEmail.isNotEmpty
        ? profileEmail
        : (authEmail.isNotEmpty ? authEmail : 'Email unavailable');

    return (displayName: displayName, email: email);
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

  Future<void> _handleViewBalances() async {
    final group = _group;
    if (group == null) return;

    await Navigator.of(context).pushNamed(
      AppRoutes.groupBalances,
      arguments: group.id,
    );
  }

  Future<void> _handleViewSettlements() async {
    final group = _group;
    if (group == null) return;

    await Navigator.of(context).pushNamed(
      AppRoutes.settlementHistory,
      arguments: group,
    );
  }

  Future<void> _handleOpenSettlementAssistant() async {
    final group = _group;
    if (group == null) return;

    await Navigator.of(context).pushNamed(
      AppRoutes.settlementAssistant,
      arguments: group,
    );
  }

  Future<void> _handleOpenInvitations() async {
    final group = _group;
    if (group == null) return;

    await Navigator.of(context).pushNamed(
      AppRoutes.groupInvitations,
      arguments: group,
    );
    if (mounted) {
      await _loadGroup();
    }
  }

  void _scrollToMembers() {
    if (_showingActivity) {
      setState(() {
        _showingActivity = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final targetContext = _membersSectionKey.currentContext;
        if (targetContext != null) {
          Scrollable.ensureVisible(
            targetContext,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOut,
          );
        }
      });
      return;
    }
    final targetContext = _membersSectionKey.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _showAddMemberDialog() async {
    final group = _group;
    if (group == null || _isDeleting || _removingMemberUid != null) return;

    final addedProfile = await showDialog<UserProfile>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddMemberDialog(
        groupId: group.id,
        groupService: widget.groupService,
      ),
    );

    if (addedProfile == null || !mounted) return;
    final label = addedProfile.displayName.trim().isNotEmpty
        ? addedProfile.displayName.trim()
        : addedProfile.email;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label was added to the group.')),
    );
    await _loadGroup();
  }

  Future<void> _confirmRemoveMember({
    required String memberUid,
    required String displayName,
  }) async {
    final group = _group;
    if (group == null ||
        memberUid == group.createdBy ||
        _isDeleting ||
        _removingMemberUid != null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Remove Member'),
          content: Text(
            'Are you sure you want to remove "$displayName" from "${group.name}"?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(foregroundColor: colorScheme.error),
              child: const Text('Remove'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _removingMemberUid = memberUid;
      _actionErrorMessage = null;
    });

    try {
      await widget.groupService.removeMember(
        groupId: group.id,
        memberUid: memberUid,
      );
      if (!mounted) return;
      setState(() {
        _removingMemberUid = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$displayName was removed from the group.')),
      );
      await _loadGroup();
    } on GroupServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _removingMemberUid = null;
        _actionErrorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _removingMemberUid = null;
        _actionErrorMessage = 'Could not remove the member. Please try again.';
      });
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
              // Group-specific navigation (implemented sections only)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Overview'),
                    selected: !_showingActivity,
                    onSelected: (_) {
                      setState(() {
                        _showingActivity = false;
                      });
                    },
                  ),
                  if (widget.expenseService != null) ...[
                    ActionChip(
                      avatar: const Icon(Icons.receipt_long_outlined, size: 18),
                      label: const Text('Expenses'),
                      onPressed: _isDeleting ? null : _handleViewExpenses,
                    ),
                    ActionChip(
                      avatar: const Icon(
                        Icons.account_balance_wallet_outlined,
                        size: 18,
                      ),
                      label: const Text('Balances'),
                      onPressed: _isDeleting ? null : _handleViewBalances,
                    ),
                  ],
                  if (widget.hasSettlements)
                    ActionChip(
                      avatar: const Icon(Icons.handshake_outlined, size: 18),
                      label: const Text('Settlements'),
                      onPressed: _isDeleting ? null : _handleViewSettlements,
                    ),
                  if (widget.hasSettlements && widget.expenseService != null)
                    ActionChip(
                      avatar: const Icon(Icons.auto_fix_high_outlined, size: 18),
                      label: const Text('Settle Up'),
                      onPressed:
                          _isDeleting ? null : _handleOpenSettlementAssistant,
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.people_outline_rounded, size: 18),
                    label: const Text('Members'),
                    onPressed: _scrollToMembers,
                  ),
                  if (isCreator && widget.hasInvitations)
                    ActionChip(
                      avatar: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('Invites'),
                      onPressed: _isDeleting ? null : _handleOpenInvitations,
                    ),
                  if (widget.activityService != null)
                    ChoiceChip(
                      avatar: const Icon(Icons.history_rounded, size: 18),
                      label: const Text('Activity'),
                      selected: _showingActivity,
                      onSelected: (_) {
                        setState(() {
                          _showingActivity = true;
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (_showingActivity && widget.activityService != null)
                GroupActivityTimeline(
                  group: group,
                  activityService: widget.activityService!,
                  isInsideGroupDetails: true,
                  hasSettlements: widget.hasSettlements,
                )
              else ...[
              // Group Information section
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: context.semanticColors.heroBackground,
                        border: Border(
                          bottom: BorderSide(
                            color: context.semanticColors.heroBorder,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Hero(
                            tag: 'group-icon-${group.id}',
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: context.semanticColors.brandTeal
                                    .withValues(alpha: 0.22),
                                borderRadius: AppRadii.mdAll,
                              ),
                              child: Icon(
                                Icons.group_outlined,
                                color: context.semanticColors.heroForeground,
                                size: 26,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  group.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      theme.textTheme.headlineMedium?.copyWith(
                                    color:
                                        context.semanticColors.heroForeground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Group Information',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: context.semanticColors.heroMuted,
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
                              color: context.semanticColors.heroForeground
                                  .withValues(alpha: 0.12),
                              borderRadius: AppRadii.pillAll,
                              border: Border.all(
                                color: context.semanticColors.heroForeground
                                    .withValues(alpha: 0.22),
                              ),
                            ),
                            child: Text(
                              group.currencyCode.toUpperCase(),
                              style: AppTextStyles.statusBadge(
                                context.semanticColors.heroForeground,
                              ),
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
                          const SizedBox(height: 14),
                          _InfoRow(
                            icon: Icons.tag_rounded,
                            label: 'Group ID',
                            value: group.id,
                            selectable: true,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Members section
              Card(
                key: _membersSectionKey,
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
                      if (_membersErrorMessage != null && !_isLoadingMembers) ...[
                        AuthStatusBanner(
                          message: _membersErrorMessage!,
                          isError: true,
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => _loadMemberProfiles(group),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry Loading Members'),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (_isLoadingMembers)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: LoadingIndicator(
                            message: 'Loading members...',
                          ),
                        )
                      else if (_orderedMemberUids(group).isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'No members found in this group.',
                            style: theme.textTheme.bodyMedium,
                          ),
                        )
                      else
                        ..._orderedMemberUids(group).map((uid) {
                          final isAdmin = uid == group.createdBy.trim();
                          final identity = _resolveMemberIdentity(
                            uid: uid,
                            isAdmin: isAdmin,
                          );
                          final isRemovingThis = _removingMemberUid == uid;
                          return _MemberTile(
                            displayName: identity.displayName,
                            email: identity.email,
                            isAdmin: isAdmin,
                            isRemoving: isRemovingThis,
                            onRemove: (isCreator && !isAdmin)
                                ? () => _confirmRemoveMember(
                                      memberUid: uid,
                                      displayName: identity.displayName,
                                    )
                                : null,
                          );
                        }),
                      if (isCreator) ...[
                        const SizedBox(height: 14),
                        CustomButton(
                          label: 'Add Member',
                          icon: Icons.person_add_outlined,
                          isOutlined: true,
                          onPressed:
                              (_isDeleting || _removingMemberUid != null)
                                  ? null
                                  : _showAddMemberDialog,
                        ),
                      ],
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
                        const SizedBox(height: 12),
                        CustomButton(
                          label: 'View Balances',
                          icon: Icons.account_balance_wallet_outlined,
                          isOutlined: true,
                          onPressed: _isDeleting ? null : _handleViewBalances,
                        ),
                        if (widget.hasSettlements) ...[
                          const SizedBox(height: 12),
                          CustomButton(
                            label: 'View Settlements',
                            icon: Icons.handshake_outlined,
                            isOutlined: true,
                            onPressed:
                                _isDeleting ? null : _handleViewSettlements,
                          ),
                        ],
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

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.displayName,
    required this.email,
    required this.isAdmin,
    this.isRemoving = false,
    this.onRemove,
  });

  final String displayName;
  final String email;
  final bool isAdmin;
  final bool isRemoving;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final initial = displayName.isNotEmpty
        ? displayName.characters.first.toUpperCase()
        : 'M';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  email,
                  style: theme.textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: (isAdmin ? colorScheme.primary : colorScheme.secondary)
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              isAdmin ? 'Group Admin' : 'Member',
              style: theme.textTheme.bodySmall?.copyWith(
                color: isAdmin ? colorScheme.primary : colorScheme.secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onRemove != null) ...[
            const SizedBox(width: 4),
            isRemoving
                ? const Padding(
                    padding: EdgeInsets.all(10),
                    child: SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: 'Remove $displayName',
                    onPressed: onRemove,
                    color: colorScheme.error,
                    icon: const Icon(Icons.person_remove_outlined, size: 20),
                  ),
          ],
        ],
      ),
    );
  }
}

class _AddMemberDialog extends StatefulWidget {
  const _AddMemberDialog({
    required this.groupId,
    required this.groupService,
  });

  final String groupId;
  final GroupService groupService;

  @override
  State<_AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends State<_AddMemberDialog> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final added = await widget.groupService.addMemberByEmail(
        groupId: widget.groupId,
        email: _emailController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(added);
    } on GroupServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'Could not add the member. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Member'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Enter the email address of an existing SplitMate user.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              CustomTextField(
                label: 'Email Address',
                hintText: 'member@example.com',
                controller: _emailController,
                validator: Validators.email,
                keyboardType: TextInputType.emailAddress,
                prefixIcon: Icons.email_outlined,
                enabled: !_isSubmitting,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                AuthStatusBanner(message: _errorMessage!, isError: true),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed:
              _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(0, 42),
            padding: const EdgeInsets.symmetric(horizontal: 18),
          ),
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Add Member'),
        ),
      ],
    );
  }
}
