import 'dart:async';

import 'package:flutter/material.dart';

import '../models/dashboard_summary.dart';
import '../models/group.dart';
import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/dashboard_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../services/settlement_service.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/dashboard_widgets.dart';

/// Central authenticated SplitMate dashboard displaying live financial overview,
/// personal balances, quick actions, groups, recent expenses, and completed
/// settlements across all groups the signed-in user belongs to.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    this.groupService,
    this.expenseService,
    this.settlementService,
    this.dashboardService = const DashboardService(),
    required this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final GroupService? groupService;
  final ExpenseService? expenseService;
  final SettlementService? settlementService;
  final DashboardService dashboardService;
  final VoidCallback onToggleTheme;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  UserProfile? _profile;
  bool _isLoadingProfile = true;
  bool _isSigningOut = false;
  String? _profileErrorMessage;
  String? _errorMessage;

  final Map<String, UserProfile?> _memberProfiles = {};
  final Set<String> _requestedProfileUids = {};

  StreamSubscription<DashboardStreamState>? _dashboardSub;
  DashboardStreamState _dashboardState =
      const DashboardStreamState(isLoading: true);

  @override
  void initState() {
    super.initState();
    _loadUserProfile();
    _subscribeDashboard();
  }

  @override
  void dispose() {
    _dashboardSub?.cancel();
    super.dispose();
  }

  void _subscribeDashboard() {
    _dashboardSub?.cancel();
    _dashboardSub = null;

    final user = widget.authService.currentUser;
    final groupService = widget.groupService;
    final expenseService = widget.expenseService;
    final settlementService = widget.settlementService;

    if (user == null) {
      setState(() {
        _dashboardState = const DashboardStreamState(
          isLoading: false,
          groupsError: 'Please sign in to view your dashboard.',
        );
      });
      return;
    }

    if (groupService == null ||
        expenseService == null ||
        settlementService == null) {
      setState(() {
        _dashboardState = const DashboardStreamState(
          isLoading: false,
          summary: DashboardSummary(
            userUid: '',
            groups: <Group>[],
            currencySummaries: <CurrencyFinancialSummary>[],
            recentExpenses: <RecentExpenseItem>[],
            recentSettlements: <RecentSettlementItem>[],
            groupSummaries: {},
          ),
        );
      });
      return;
    }

    setState(() {
      _dashboardState = const DashboardStreamState(isLoading: true);
    });

    _dashboardSub = widget.dashboardService
        .watchDashboard(
          currentUid: user.uid,
          groupService: groupService,
          expenseService: expenseService,
          settlementService: settlementService,
        )
        .listen(
          (state) {
            if (!mounted) return;
            setState(() {
              _dashboardState = state;
            });
            final summary = state.summary;
            if (summary != null) {
              _ensureProfilesLoaded(summary);
            }
          },
          onError: (Object _) {
            if (!mounted) return;
            setState(() {
              _dashboardState = const DashboardStreamState(
                isLoading: false,
                groupsError: 'Could not load dashboard data. Please try again.',
              );
            });
          },
        );
  }

  Future<void> _loadUserProfile() async {
    final user = widget.authService.currentUser;
    if (user == null) {
      if (!mounted) return;
      setState(() {
        _isLoadingProfile = false;
        _profileErrorMessage = 'No signed-in user found.';
      });
      return;
    }

    setState(() {
      _isLoadingProfile = true;
      _profileErrorMessage = null;
    });

    try {
      final profile = await widget.firestoreService.getUserProfile(user.uid);
      if (!mounted) return;
      _memberProfiles[user.uid] = profile;
      _requestedProfileUids.add(user.uid);
      setState(() {
        _profile = profile;
        _isLoadingProfile = false;
      });
    } on FirestoreServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingProfile = false;
        _profileErrorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingProfile = false;
        _profileErrorMessage =
            'Could not load your profile details. Showing account information instead.';
      });
    }
  }

  void _ensureProfilesLoaded(DashboardSummary summary) {
    final uids = <String>{};
    for (final item in summary.recentExpenses) {
      if (item.expense.paidBy.trim().isNotEmpty) {
        uids.add(item.expense.paidBy.trim());
      }
    }
    for (final item in summary.recentSettlements) {
      if (item.settlement.paidBy.trim().isNotEmpty) {
        uids.add(item.settlement.paidBy.trim());
      }
      if (item.settlement.receivedBy.trim().isNotEmpty) {
        uids.add(item.settlement.receivedBy.trim());
      }
    }

    final missing = uids
        .where((uid) => !_requestedProfileUids.contains(uid))
        .toList(growable: false);
    if (missing.isEmpty) return;

    _requestedProfileUids.addAll(missing);
    Future<void>(() async {
      var updated = false;
      for (final uid in missing) {
        try {
          _memberProfiles[uid] =
              await widget.firestoreService.getUserProfile(uid);
          updated = true;
        } catch (_) {
          _memberProfiles[uid] = null;
        }
      }
      if (updated && mounted) {
        setState(() {});
      }
    });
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

    final profileEmail = profile?.email.trim() ?? '';
    if (profileEmail.isNotEmpty) return profileEmail;
    return 'Member';
  }

  Future<void> _selectGroupAndNavigate({
    required String title,
    required void Function(Group group) onSelected,
  }) async {
    final groups = _dashboardState.summary?.groups ?? const <Group>[];
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Create or join a group first to use this feature.'),
        ),
      );
      return;
    }

    if (groups.length == 1) {
      onSelected(groups.first);
      return;
    }

    final selected = await showDialog<Group>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: groups.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, index) {
              final group = groups[index];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.group_outlined),
                title: Text(group.name),
                subtitle: Text(
                  '${group.currencyCode} • ${group.memberIds.length} ${group.memberIds.length == 1 ? 'member' : 'members'}',
                ),
                onTap: () => Navigator.of(dialogContext).pop(group),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (selected != null && mounted) {
      onSelected(selected);
    }
  }

  Future<void> _handleLogout() async {
    if (_isSigningOut) return;

    setState(() {
      _isSigningOut = true;
      _errorMessage = null;
    });

    try {
      await widget.authService.signOut();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSigningOut = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSigningOut = false;
        _errorMessage = 'Could not sign out right now. Please try again.';
      });
    }
  }

  void _openAddExpense() {
    _selectGroupAndNavigate(
      title: 'Select Group for Expense',
      onSelected: (group) {
        Navigator.of(context).pushNamed(
          AppRoutes.addExpense,
          arguments: AddExpenseArgs(group: group),
        );
      },
    );
  }

  void _openBalances() {
    _selectGroupAndNavigate(
      title: 'Select Group for Balances',
      onSelected: (group) {
        Navigator.of(context).pushNamed(
          AppRoutes.groupBalances,
          arguments: group,
        );
      },
    );
  }

  void _openSettlements() {
    _selectGroupAndNavigate(
      title: 'Select Group for Settlements',
      onSelected: (group) {
        Navigator.of(context).pushNamed(
          AppRoutes.settlementHistory,
          arguments: group,
        );
      },
    );
  }

  void _openExpenseHistory() {
    _selectGroupAndNavigate(
      title: 'Select Group Expenses',
      onSelected: (group) {
        Navigator.of(context).pushNamed(
          AppRoutes.expenseHistory,
          arguments: group,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.authService.currentUser;
    final currentUid = user?.uid.trim() ?? '';

    final profileName = _profile?.displayName.trim();
    final authName = user?.displayName?.trim();
    final displayName = (profileName != null && profileName.isNotEmpty)
        ? profileName
        : authName;

    final profileEmail = _profile?.email.trim();
    final authEmail = user?.email?.trim();
    final email = (profileEmail != null && profileEmail.isNotEmpty)
        ? profileEmail
        : authEmail;

    final summary = _dashboardState.summary;

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Dashboard',
        showBackButton: false,
        onToggleTheme: widget.onToggleTheme,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DashboardHeaderCard(
                    displayName: displayName,
                    email: email,
                    isLoadingProfile: _isLoadingProfile,
                    profileErrorMessage: _profileErrorMessage,
                    hasSyncedProfile: _profile != null,
                    onRetryProfile: _loadUserProfile,
                    onOpenSettings: () {
                      Navigator.of(context).pushNamed(AppRoutes.settings);
                    },
                  ),
                  const SizedBox(height: 16),
                  if (_dashboardState.sectionWarnings.isNotEmpty) ...[
                    for (final warning in _dashboardState.sectionWarnings) ...[
                      AuthStatusBanner(message: warning, isError: true),
                      const SizedBox(height: 8),
                    ],
                    const SizedBox(height: 8),
                  ],
                  FinancialOverviewCard(
                    isLoading: _dashboardState.isLoading,
                    summary: summary,
                    errorMessage: _dashboardState.groupsError,
                    onRetry: _subscribeDashboard,
                  ),
                  if (!_dashboardState.isLoading &&
                      _dashboardState.groupsError == null &&
                      summary != null) ...[
                    const SizedBox(height: 16),
                    PersonalBalancesCard(
                      summary: summary,
                      onViewBalances: _openBalances,
                    ),
                    const SizedBox(height: 16),
                    QuickActionsSection(
                      onMyGroups: () {
                        Navigator.of(context).pushNamed(AppRoutes.groups);
                      },
                      onAddExpense: _openAddExpense,
                      onViewBalances: _openBalances,
                      onSettlements: _openSettlements,
                      onProfile: () {
                        Navigator.of(context).pushNamed(AppRoutes.profile);
                      },
                      onSettings: () {
                        Navigator.of(context).pushNamed(AppRoutes.settings);
                      },
                    ),
                    const SizedBox(height: 16),
                    MyGroupsSection(
                      currentUid: currentUid,
                      groups: summary.groups,
                      onViewAll: () {
                        Navigator.of(context).pushNamed(AppRoutes.groups);
                      },
                      onCreateGroup: () {
                        Navigator.of(context).pushNamed(AppRoutes.createGroup);
                      },
                      onSelectGroup: (group) {
                        Navigator.of(context).pushNamed(
                          AppRoutes.groupDetails,
                          arguments: group,
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    RecentExpensesSection(
                      items: summary.recentExpenses,
                      memberName: _memberName,
                      onViewAll: summary.groups.isEmpty
                          ? null
                          : _openExpenseHistory,
                      onSelectExpense: (item) {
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
                    const SizedBox(height: 16),
                    RecentSettlementsSection(
                      items: summary.recentSettlements,
                      memberName: _memberName,
                      onViewAll:
                          summary.groups.isEmpty ? null : _openSettlements,
                      onSelectSettlement: (item) {
                        Navigator.of(context).pushNamed(
                          AppRoutes.settlementHistory,
                          arguments: item.group,
                        );
                      },
                    ),
                  ],
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    AuthStatusBanner(message: _errorMessage!, isError: true),
                  ],
                  const SizedBox(height: 20),
                  CustomButton(
                    label: 'Logout',
                    icon: Icons.logout_rounded,
                    isOutlined: true,
                    isLoading: _isSigningOut,
                    onPressed: _handleLogout,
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
