import 'dart:async';

import 'package:flutter/material.dart';

import '../models/dashboard_summary.dart';
import '../models/group.dart';
import '../models/join_request.dart';
import '../models/settlement_request.dart';
import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/activity_service.dart';
import '../services/auth_service.dart';
import '../services/dashboard_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../services/invitation_service.dart';
import '../services/notification_service.dart';
import '../services/settlement_service.dart';
import '../theme/app_spacing.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/dashboard_widgets.dart';

/// Focused authenticated SplitMate dashboard presenting:
/// 1. Compact welcome header (greeting, avatar, notification bell + badge, settings)
/// 2. Hero multi-currency Financial Overview
/// 3. Priority Quick Actions (preserved design)
/// 4. Role-aware Pending Actions (shown only when pending items exist)
/// 5. Compact My Groups preview
///
/// Detailed Activity, Notifications, Expenses, Settlements, Reports, and
/// Settlement Assistant live on their own dedicated screens.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    this.groupService,
    this.expenseService,
    this.settlementService,
    this.activityService,
    this.notificationService,
    this.invitationService,
    this.dashboardService = const DashboardService(),
    required this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final GroupService? groupService;
  final ExpenseService? expenseService;
  final SettlementService? settlementService;
  final ActivityService? activityService;
  final NotificationService? notificationService;
  final InvitationService? invitationService;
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
  String _activeUid = '';

  final Map<String, UserProfile?> _memberProfiles = {};
  final Set<String> _requestedProfileUids = {};

  StreamSubscription<DashboardStreamState>? _dashboardSub;
  StreamSubscription<int>? _unreadCountSub;
  final Map<String, StreamSubscription<List<JoinRequest>>> _joinRequestSubs =
      {};
  final Map<String, StreamSubscription<List<SettlementRequest>>>
      _settlementRequestSubs = {};

  final Map<String, List<JoinRequest>> _joinRequestsByGroup = {};
  final Map<String, List<SettlementRequest>> _settlementRequestsByGroup = {};

  NotificationService? _boundNotificationService;
  int _unreadNotificationCount = 0;

  DashboardStreamState _dashboardState =
      const DashboardStreamState(isLoading: true);

  @override
  void initState() {
    super.initState();
    _activeUid = widget.authService.currentUser?.uid.trim() ?? '';
    _loadUserProfile();
    _subscribeDashboard();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final resolvedNotificationService =
        widget.notificationService ?? NotificationServiceScope.maybeOf(context);
    if (resolvedNotificationService != _boundNotificationService) {
      _boundNotificationService = resolvedNotificationService;
      _subscribeNotifications(resolvedNotificationService);
    }
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newUid = widget.authService.currentUser?.uid.trim() ?? '';
    if (newUid != _activeUid) {
      _activeUid = newUid;
      _memberProfiles.clear();
      _requestedProfileUids.clear();
      _profile = null;
      _cancelGroupScopedSubscriptions();
      _loadUserProfile();
      _subscribeDashboard();
      _subscribeNotifications(_boundNotificationService);
    } else if (oldWidget.notificationService != widget.notificationService) {
      final resolved = widget.notificationService ??
          NotificationServiceScope.maybeOf(context);
      if (resolved != _boundNotificationService) {
        _boundNotificationService = resolved;
        _subscribeNotifications(resolved);
      }
    }
  }

  @override
  void dispose() {
    _dashboardSub?.cancel();
    _unreadCountSub?.cancel();
    _cancelGroupScopedSubscriptions();
    super.dispose();
  }

  void _cancelGroupScopedSubscriptions() {
    for (final sub in _joinRequestSubs.values) {
      sub.cancel();
    }
    _joinRequestSubs.clear();
    _joinRequestsByGroup.clear();

    for (final sub in _settlementRequestSubs.values) {
      sub.cancel();
    }
    _settlementRequestSubs.clear();
    _settlementRequestsByGroup.clear();
  }

  void _subscribeNotifications(NotificationService? service) {
    _unreadCountSub?.cancel();
    _unreadCountSub = null;

    if (service == null || widget.authService.currentUser == null) {
      if (mounted && _unreadNotificationCount != 0) {
        setState(() {
          _unreadNotificationCount = 0;
        });
      }
      return;
    }

    _unreadCountSub = service.watchUnreadCount().listen(
      (count) {
        if (!mounted) return;
        setState(() {
          _unreadNotificationCount = count;
        });
      },
      onError: (Object _) {},
    );
  }

  void _syncGroupScopedSubscriptions(List<Group> groups, String currentUid) {
    final activeIds = groups.map((g) => g.id).toSet();
    final adminIds = groups
        .where((g) =>
            currentUid.isNotEmpty && g.createdBy.trim() == currentUid.trim())
        .map((g) => g.id)
        .toSet();

    // Remove subscriptions for groups the user no longer belongs to.
    for (final id in _joinRequestSubs.keys
        .where((id) => !adminIds.contains(id))
        .toList(growable: false)) {
      _joinRequestSubs.remove(id)?.cancel();
      _joinRequestsByGroup.remove(id);
    }
    for (final id in _settlementRequestSubs.keys
        .where((id) => !activeIds.contains(id))
        .toList(growable: false)) {
      _settlementRequestSubs.remove(id)?.cancel();
      _settlementRequestsByGroup.remove(id);
    }

    final invitationService = widget.invitationService;
    final settlementService = widget.settlementService;

    for (final group in groups) {
      final groupId = group.id;

      if (invitationService != null &&
          adminIds.contains(groupId) &&
          !_joinRequestSubs.containsKey(groupId)) {
        try {
          _joinRequestSubs[groupId] =
              invitationService.watchGroupJoinRequests(groupId).listen(
            (items) {
              if (!mounted) return;
              setState(() {
                _joinRequestsByGroup[groupId] = items;
              });
            },
            onError: (Object _) {},
          );
        } catch (_) {}
      }

      if (settlementService != null &&
          !_settlementRequestSubs.containsKey(groupId)) {
        try {
          _settlementRequestSubs[groupId] =
              settlementService.watchGroupSettlementRequests(groupId).listen(
            (items) {
              if (!mounted) return;
              setState(() {
                _settlementRequestsByGroup[groupId] = items;
              });
            },
            onError: (Object _) {},
          );
        } catch (_) {}
      }
    }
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
              _syncGroupScopedSubscriptions(summary.groups, user.uid);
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
    for (final entry in summary.groupSummaries.values) {
      for (final p in entry.suggestions) {
        if (p.fromUid.trim().isNotEmpty) uids.add(p.fromUid.trim());
        if (p.toUid.trim().isNotEmpty) uids.add(p.toUid.trim());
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

  List<DashboardJoinRequestItem> _buildPendingJoinRequests(
    List<Group> groups,
    String currentUid,
  ) {
    final items = <DashboardJoinRequestItem>[];
    for (final group in groups) {
      if (currentUid.isEmpty || group.createdBy.trim() != currentUid.trim()) {
        continue;
      }
      final list = _joinRequestsByGroup[group.id] ?? const <JoinRequest>[];
      for (final req in list) {
        if (req.status == JoinRequestStatus.pending) {
          items.add(DashboardJoinRequestItem(group: group, request: req));
        }
      }
    }
    items.sort((a, b) {
      final ad = a.request.requestedAt;
      final bd = b.request.requestedAt;
      if (ad != null && bd != null) return bd.compareTo(ad);
      if (ad != null) return -1;
      if (bd != null) return 1;
      return b.request.requestId.compareTo(a.request.requestId);
    });
    return items;
  }

  List<DashboardSettlementRequestItem> _buildPendingSettlementRequests(
    List<Group> groups,
    String currentUid,
  ) {
    final items = <DashboardSettlementRequestItem>[];
    for (final group in groups) {
      final isAdmin =
          currentUid.isNotEmpty && group.createdBy.trim() == currentUid.trim();
      final list =
          _settlementRequestsByGroup[group.id] ?? const <SettlementRequest>[];
      for (final req in list) {
        if (req.status != SettlementRequestStatus.pending) continue;
        if (isAdmin || req.requestedBy.trim() == currentUid.trim()) {
          items.add(DashboardSettlementRequestItem(group: group, request: req));
        }
      }
    }
    items.sort((a, b) {
      final ad = a.request.requestedAt;
      final bd = b.request.requestedAt;
      if (ad != null && bd != null) return bd.compareTo(ad);
      if (ad != null) return -1;
      if (bd != null) return 1;
      return b.request.id.compareTo(a.request.id);
    });
    return items;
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
    final groups = summary?.groups ?? const <Group>[];
    final isAdminOfAnyGroup = summary != null && summary.adminGroupCount > 0;
    final pendingJoinRequests = _buildPendingJoinRequests(groups, currentUid);
    final pendingSettlementRequests =
        _buildPendingSettlementRequests(groups, currentUid);
    final hasPendingActions =
        (isAdminOfAnyGroup && pendingJoinRequests.isNotEmpty) ||
            pendingSettlementRequests.isNotEmpty;

    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: CommonAppBar(
          title: 'Dashboard',
          showBackButton: false,
          showDrawerButton: true,
          isRootScreen: true,
          onToggleTheme: widget.onToggleTheme,
        ),
        drawer: AppNavigationDrawer(
          currentDestination: AppDrawerDestination.dashboard,
          authService: widget.authService,
          firestoreService: widget.firestoreService,
          notificationService: _boundNotificationService,
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // A. Compact Welcome Header
                    DashboardHeaderCard(
                      displayName: displayName,
                      email: email,
                      isLoadingProfile: _isLoadingProfile,
                      profileErrorMessage: _profileErrorMessage,
                      hasSyncedProfile: _profile != null,
                      unreadNotificationCount: _unreadNotificationCount,
                      onRetryProfile: _loadUserProfile,
                      onOpenProfile: () async {
                        await Navigator.of(context)
                            .pushNamed(AppRoutes.profile);
                        if (mounted) {
                          _loadUserProfile();
                        }
                      },
                      onOpenNotifications: _boundNotificationService == null
                          ? null
                          : () {
                              Navigator.of(context)
                                  .pushNamed(AppRoutes.notifications);
                            },
                      onOpenSettings: () async {
                        await Navigator.of(context)
                            .pushNamed(AppRoutes.settings);
                        if (mounted) {
                          _loadUserProfile();
                        }
                      },
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (_dashboardState.sectionWarnings.isNotEmpty) ...[
                      for (final warning in _dashboardState.sectionWarnings) ...[
                        AuthStatusBanner(message: warning, isError: true),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    if (_dashboardState.isLoading ||
                        _dashboardState.groupsError != null ||
                        summary == null) ...[
                      // B. Main Financial Overview (loading / error state)
                      FinancialOverviewCard(
                        isLoading: _dashboardState.isLoading,
                        summary: summary,
                        errorMessage: _dashboardState.groupsError,
                        onRetry: _subscribeDashboard,
                      ),
                    ] else ...[
                      // B. Main Financial Overview
                      FinancialOverviewCard(
                        isLoading: _dashboardState.isLoading,
                        summary: summary,
                        errorMessage: _dashboardState.groupsError,
                        onRetry: _subscribeDashboard,
                        onViewBalances: _openBalances,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      // C. Existing Quick Actions (preserved unchanged)
                      QuickActionsSection(
                        onCreateGroup: () {
                          Navigator.of(context)
                              .pushNamed(AppRoutes.createGroup);
                        },
                        onJoinGroup: widget.invitationService == null
                            ? null
                            : () {
                                Navigator.of(context)
                                    .pushNamed(AppRoutes.joinGroup);
                              },
                        onMyGroups: () {
                          Navigator.of(context).pushNamed(AppRoutes.groups);
                        },
                        onAddExpense: _openAddExpense,
                        onSettleUp: () {
                          Navigator.of(context)
                              .pushNamed(AppRoutes.settlementAssistant);
                        },
                        onViewBalances: _openBalances,
                        onSettlements: _openSettlements,
                        onReports: () {
                          Navigator.of(context).pushNamed(AppRoutes.reports);
                        },
                        onCurrencyConverter: () {
                          Navigator.of(context)
                              .pushNamed(AppRoutes.currencyConverter);
                        },
                        onProfile: () async {
                          await Navigator.of(context)
                              .pushNamed(AppRoutes.profile);
                          if (mounted) {
                            _loadUserProfile();
                          }
                        },
                        onSettings: () async {
                          await Navigator.of(context)
                              .pushNamed(AppRoutes.settings);
                          if (mounted) {
                            _loadUserProfile();
                          }
                        },
                      ),
                      // D. Role-Aware Pending Actions (hidden when empty)
                      if (hasPendingActions) ...[
                        const SizedBox(height: AppSpacing.lg),
                        if (isAdminOfAnyGroup &&
                            pendingJoinRequests.isNotEmpty) ...[
                          PendingJoinRequestsCard(
                            items: pendingJoinRequests,
                            onReview: (item) {
                              Navigator.of(context).pushNamed(
                                AppRoutes.groupInvitations,
                                arguments: item.group,
                              );
                            },
                          ),
                          if (pendingSettlementRequests.isNotEmpty)
                            const SizedBox(height: AppSpacing.md),
                        ],
                        if (pendingSettlementRequests.isNotEmpty)
                          PendingSettlementRequestsCard(
                            items: pendingSettlementRequests,
                            isAdminView: isAdminOfAnyGroup,
                            memberName: _memberName,
                            onReview: (item) {
                              Navigator.of(context).pushNamed(
                                AppRoutes.settlementHistory,
                                arguments: item.group,
                              );
                            },
                          ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      // E. Compact My Groups Preview
                      MyGroupsSection(
                        currentUid: currentUid,
                        groups: summary.groups,
                        groupSummaries: summary.groupSummaries,
                        onViewAll: () {
                          Navigator.of(context).pushNamed(AppRoutes.groups);
                        },
                        onCreateGroup: () {
                          Navigator.of(context)
                              .pushNamed(AppRoutes.createGroup);
                        },
                        onSelectGroup: (group) {
                          Navigator.of(context).pushNamed(
                            AppRoutes.groupDetails,
                            arguments: group,
                          );
                        },
                      ),
                    ],
                    if (_errorMessage != null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      AuthStatusBanner(message: _errorMessage!, isError: true),
                    ],
                    const SizedBox(height: AppSpacing.xl),
                    CustomButton(
                      label: 'Logout',
                      icon: Icons.logout_rounded,
                      isOutlined: true,
                      isLoading: _isSigningOut,
                      onPressed: _handleLogout,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
