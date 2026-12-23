import 'dart:async';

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
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Smart Settlement Assistant screen displaying live-calculated member net
/// balances, multi-currency outstanding overviews, and simplified payment
/// suggestions with guided navigation to [RecordSettlementScreen].
///
/// Reuses [BalanceService] directly; never stores calculated balances or
/// suggestions in Firestore and never auto-creates settlement records.
class SettlementAssistantScreen extends StatefulWidget {
  const SettlementAssistantScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    required this.groupService,
    required this.expenseService,
    this.settlementService,
    this.balanceService = const BalanceService(),
    this.initialGroup,
    this.isChildScreen = false,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final GroupService groupService;
  final ExpenseService expenseService;
  final SettlementService? settlementService;
  final BalanceService balanceService;
  final Group? initialGroup;
  final bool isChildScreen;
  final VoidCallback? onToggleTheme;

  @override
  State<SettlementAssistantScreen> createState() =>
      _SettlementAssistantScreenState();
}

class _CurrencyOverview {
  _CurrencyOverview({required this.currencyCode});

  final String currencyCode;
  int totalOutstandingMinor = 0;
  int suggestionCount = 0;
  int groupCount = 0;
}

class _SettlementAssistantScreenState extends State<SettlementAssistantScreen> {
  StreamSubscription<List<Group>>? _groupsSub;
  final Map<String, StreamSubscription<List<Expense>>> _expenseSubs = {};
  final Map<String, StreamSubscription<List<Settlement>>> _settlementSubs = {};

  final Map<String, List<Expense>> _expensesByGroup = {};
  final Map<String, List<Settlement>> _settlementsByGroup = {};
  final Map<String, bool> _expensesLoaded = {};
  final Map<String, bool> _settlementsLoaded = {};
  final Map<String, String?> _groupStreamErrors = {};

  final Map<String, UserProfile?> _memberProfiles = {};
  final Set<String> _requestedProfileUids = {};

  List<Group> _groups = const <Group>[];
  bool _isLoadingGroups = true;
  String? _groupsErrorMessage;
  String _selectedGroupId = '';

  @override
  void initState() {
    super.initState();
    _selectedGroupId = widget.initialGroup?.id ?? '';
    _subscribeToGroups();
  }

  @override
  void dispose() {
    _cancelAllSubscriptions();
    super.dispose();
  }

  void _cancelAllSubscriptions() {
    _groupsSub?.cancel();
    _groupsSub = null;
    for (final sub in _expenseSubs.values) {
      sub.cancel();
    }
    _expenseSubs.clear();
    for (final sub in _settlementSubs.values) {
      sub.cancel();
    }
    _settlementSubs.clear();
  }

  void _subscribeToGroups() {
    _groupsSub?.cancel();
    setState(() {
      _isLoadingGroups = true;
      _groupsErrorMessage = null;
    });

    _groupsSub = widget.groupService.watchUserGroups().listen(
      (groups) {
        if (!mounted) return;
        _syncGroupSubscriptions(groups);
        setState(() {
          _groups = groups;
          _isLoadingGroups = false;
          _groupsErrorMessage = null;
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _isLoadingGroups = false;
          _groupsErrorMessage = error is GroupServiceException
              ? error.message
              : 'Could not load your groups. Please try again.';
        });
      },
    );
  }

  void _syncGroupSubscriptions(List<Group> groups) {
    final activeIds = groups.map((g) => g.id).toSet();

    final removedIds =
        _expenseSubs.keys.where((id) => !activeIds.contains(id)).toList();
    for (final id in removedIds) {
      _expenseSubs.remove(id)?.cancel();
      _settlementSubs.remove(id)?.cancel();
      _expensesByGroup.remove(id);
      _settlementsByGroup.remove(id);
      _expensesLoaded.remove(id);
      _settlementsLoaded.remove(id);
      _groupStreamErrors.remove(id);
    }

    for (final group in groups) {
      if (!_expenseSubs.containsKey(group.id)) {
        _subscribeToGroupData(group.id);
      }
      _loadProfilesForGroup(group);
    }
  }

  void _subscribeToGroupData(String groupId) {
    _expenseSubs[groupId]?.cancel();
    _settlementSubs[groupId]?.cancel();
    _groupStreamErrors.remove(groupId);
    _expensesLoaded[groupId] = false;

    _expenseSubs[groupId] =
        widget.expenseService.watchGroupExpenses(groupId).listen(
      (expenses) {
        if (!mounted) return;
        setState(() {
          _expensesByGroup[groupId] = expenses;
          _expensesLoaded[groupId] = true;
          _groupStreamErrors.remove(groupId);
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _expensesLoaded[groupId] = true;
          _groupStreamErrors[groupId] = error is ExpenseServiceException
              ? error.message
              : 'Could not load expenses for this group.';
        });
      },
    );

    final settlementService = widget.settlementService;
    if (settlementService == null) {
      _settlementsByGroup[groupId] = const <Settlement>[];
      _settlementsLoaded[groupId] = true;
      return;
    }

    _settlementsLoaded[groupId] = false;
    _settlementSubs[groupId] =
        settlementService.watchGroupSettlements(groupId).listen(
      (settlements) {
        if (!mounted) return;
        setState(() {
          _settlementsByGroup[groupId] = settlements;
          _settlementsLoaded[groupId] = true;
          _groupStreamErrors.remove(groupId);
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _settlementsLoaded[groupId] = true;
          _groupStreamErrors[groupId] = error is SettlementServiceException
              ? error.message
              : 'Could not load settlements for this group.';
        });
      },
    );
  }

  void _retryGroup(String groupId) {
    setState(() {
      _subscribeToGroupData(groupId);
    });
  }

  void _retryAll() {
    _cancelAllSubscriptions();
    _expensesByGroup.clear();
    _settlementsByGroup.clear();
    _expensesLoaded.clear();
    _settlementsLoaded.clear();
    _groupStreamErrors.clear();
    _subscribeToGroups();
  }

  Future<void> _loadProfilesForGroup(Group group) async {
    final uids = <String>{
      if (group.createdBy.trim().isNotEmpty) group.createdBy.trim(),
      ...group.memberIds.map((u) => u.trim()).where((u) => u.isNotEmpty),
    };

    final missing = uids.where((u) => !_requestedProfileUids.contains(u)).toList();
    if (missing.isEmpty) return;

    _requestedProfileUids.addAll(missing);
    for (final uid in missing) {
      try {
        final profile = await widget.firestoreService.getUserProfile(uid);
        if (!mounted) return;
        setState(() {
          _memberProfiles[uid] = profile;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _memberProfiles[uid] = null;
        });
      }
    }
  }

  String _memberLabel(String uid) {
    final profile = _memberProfiles[uid];
    final currentUser = widget.authService.currentUser;
    final profileName = profile?.displayName.trim() ?? '';
    if (profileName.isNotEmpty) return profileName;
    if (currentUser != null && currentUser.uid == uid) {
      final authName = currentUser.displayName?.trim() ?? '';
      if (authName.isNotEmpty) return authName;
    }
    final profileEmail = profile?.email.trim() ?? '';
    if (profileEmail.isNotEmpty) return profileEmail;
    if (currentUser != null && currentUser.uid == uid) {
      final authEmail = currentUser.email?.trim() ?? '';
      if (authEmail.isNotEmpty) return authEmail;
    }
    return 'Member';
  }

  bool _isAdminFor(Group group) {
    final creatorUid = group.createdBy.trim();
    final currentUid = widget.authService.currentUser?.uid.trim() ?? '';
    return creatorUid.isNotEmpty && currentUid == creatorUid;
  }

  bool _isGroupLoaded(String groupId) {
    final expDone = _expensesLoaded[groupId] ?? false;
    final setDone = widget.settlementService == null
        ? true
        : (_settlementsLoaded[groupId] ?? false);
    return expDone && setDone;
  }

  GroupBalanceSummary _computeSummary(Group group) {
    return widget.balanceService.calculateGroupBalances(
      group: group,
      expenses: _expensesByGroup[group.id] ?? const <Expense>[],
      settlements: _settlementsByGroup[group.id] ?? const <Settlement>[],
    );
  }

  List<_CurrencyOverview> _buildCurrencyOverviews(
    List<Group> visibleGroups,
    Map<String, GroupBalanceSummary> summaries,
  ) {
    final byCurrency = <String, _CurrencyOverview>{};
    for (final group in visibleGroups) {
      if (!_isGroupLoaded(group.id) || _groupStreamErrors[group.id] != null) {
        continue;
      }
      final summary = summaries[group.id];
      if (summary == null) continue;
      final code = group.currencyCode.trim().toUpperCase();
      final entry = byCurrency.putIfAbsent(
        code,
        () => _CurrencyOverview(currencyCode: code),
      );
      entry.totalOutstandingMinor += summary.totalPositiveMinor;
      entry.suggestionCount += summary.suggestions.length;
      entry.groupCount += 1;
    }

    final supportedOrder = <String>[
      for (final option in kSupportedCurrencies) option.code,
    ];
    final result = byCurrency.values.toList();
    result.sort((a, b) {
      final idxA = supportedOrder.indexOf(a.currencyCode);
      final idxB = supportedOrder.indexOf(b.currencyCode);
      if (idxA != -1 && idxB != -1) return idxA.compareTo(idxB);
      if (idxA != -1) return -1;
      if (idxB != -1) return 1;
      return a.currencyCode.compareTo(b.currencyCode);
    });
    return result;
  }

  Future<void> _openGuidedSettlement({
    required Group group,
    required DebtSuggestion suggestion,
  }) async {
    await Navigator.of(context).pushNamed(
      AppRoutes.recordSettlement,
      arguments: RecordSettlementArgs(
        group: group,
        initialPaidBy: suggestion.fromUid,
        initialReceivedBy: suggestion.toUid,
        initialAmount: suggestion.amount,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final positiveColor =
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final negativeColor = theme.colorScheme.error;
    final warningColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Settle Up',
        showBackButton: widget.isChildScreen,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
      ),
      drawer: widget.isChildScreen
          ? null
          : AppNavigationDrawer(
              currentDestination: AppDrawerDestination.settlementAssistant,
              authService: widget.authService,
              firestoreService: widget.firestoreService,
            ),
      endDrawer: widget.isChildScreen
          ? AppNavigationDrawer(
              currentDestination: AppDrawerDestination.groups,
              isChildScreen: true,
              authService: widget.authService,
              firestoreService: widget.firestoreService,
            )
          : null,
      body: SafeArea(
        child: _buildBody(
          theme: theme,
          positiveColor: positiveColor,
          negativeColor: negativeColor,
          warningColor: warningColor,
        ),
      ),
    );
  }

  Widget _buildBody({
    required ThemeData theme,
    required Color positiveColor,
    required Color negativeColor,
    required Color warningColor,
  }) {
    if (_isLoadingGroups) {
      return const LoadingIndicator(
        message: 'Loading settlement assistant...',
      );
    }

    if (_groupsErrorMessage != null) {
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
                    AuthStatusBanner(
                      message: _groupsErrorMessage!,
                      isError: true,
                    ),
                    const SizedBox(height: 16),
                    CustomButton(
                      label: 'Retry',
                      icon: Icons.refresh_rounded,
                      isOutlined: true,
                      onPressed: _retryAll,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (_groups.isEmpty) {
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
                    Icon(
                      Icons.auto_fix_high_rounded,
                      size: 44,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No Groups Yet',
                      style: theme.textTheme.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Create or join a group to get simplified payment suggestions and settle balances easily.',
                      style: theme.textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    CustomButton(
                      label: 'Create Group',
                      icon: Icons.add_rounded,
                      onPressed: () {
                        Navigator.of(context).pushNamed(AppRoutes.createGroup);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final effectiveSelectedId = (_selectedGroupId.isNotEmpty &&
            _groups.any((g) => g.id == _selectedGroupId))
        ? _selectedGroupId
        : '';

    final visibleGroups = effectiveSelectedId.isEmpty
        ? _groups
        : _groups.where((g) => g.id == effectiveSelectedId).toList();

    final summaries = <String, GroupBalanceSummary>{};
    for (final group in visibleGroups) {
      if (_isGroupLoaded(group.id) && _groupStreamErrors[group.id] == null) {
        summaries[group.id] = _computeSummary(group);
      }
    }

    final currencyOverviews = _buildCurrencyOverviews(visibleGroups, summaries);

    return RefreshIndicator(
      onRefresh: () async => _retryAll(),
      child: Center(
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildGroupFilterCard(theme, effectiveSelectedId),
                const SizedBox(height: 14),
                _buildOverviewCard(
                  theme: theme,
                  overviews: currencyOverviews,
                  positiveColor: positiveColor,
                  negativeColor: negativeColor,
                ),
                const SizedBox(height: 14),
                for (final group in visibleGroups) ...[
                  _buildGroupCard(
                    theme: theme,
                    group: group,
                    summary: summaries[group.id],
                    positiveColor: positiveColor,
                    negativeColor: negativeColor,
                    warningColor: warningColor,
                  ),
                  const SizedBox(height: 14),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGroupFilterCard(ThemeData theme, String effectiveSelectedId) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DropdownButtonFormField<String>(
          key: ValueKey('assistant_group_$effectiveSelectedId'),
          initialValue: effectiveSelectedId,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Filter by Group',
            prefixIcon: Icon(Icons.group_outlined),
          ),
          items: [
            const DropdownMenuItem<String>(
              value: '',
              child: Text(
                'All Groups',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ..._groups.map(
              (group) => DropdownMenuItem<String>(
                value: group.id,
                child: Text(
                  '${group.name} (${group.currencyCode})',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          onChanged: (value) {
            setState(() {
              _selectedGroupId = value ?? '';
            });
          },
        ),
      ),
    );
  }

  Widget _buildOverviewCard({
    required ThemeData theme,
    required List<_CurrencyOverview> overviews,
    required Color positiveColor,
    required Color negativeColor,
  }) {
    final colorScheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_fix_high_rounded,
                  color: colorScheme.primary,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Settlement Overview',
                    style: theme.textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Totals are calculated separately for each currency and never combined.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            if (overviews.isEmpty)
              Text(
                'Calculating group balances...',
                style: theme.textTheme.bodyMedium,
              )
            else
              Column(
                children: [
                  for (var i = 0; i < overviews.length; i++) ...[
                    _buildCurrencySummaryTile(
                      theme: theme,
                      overview: overviews[i],
                      positiveColor: positiveColor,
                    ),
                    if (i != overviews.length - 1) const SizedBox(height: 10),
                  ],
                ],
              ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Text(
              'How to read balances',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                _LegendItem(
                  color: positiveColor,
                  icon: Icons.arrow_downward_rounded,
                  text: 'Positive (+) means gets money back',
                ),
                _LegendItem(
                  color: negativeColor,
                  icon: Icons.arrow_upward_rounded,
                  text: 'Negative (-) means owes money',
                ),
                _LegendItem(
                  color: theme.textTheme.bodyMedium?.color ??
                      colorScheme.onSurfaceVariant,
                  icon: Icons.check_circle_outline_rounded,
                  text: 'Zero (0.00) means settled',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrencySummaryTile({
    required ThemeData theme,
    required _CurrencyOverview overview,
    required Color positiveColor,
  }) {
    final isSettled =
        overview.totalOutstandingMinor == 0 && overview.suggestionCount == 0;
    final suggestionText = isSettled
        ? 'All settled'
        : '${overview.suggestionCount} suggested '
            '${overview.suggestionCount == 1 ? 'payment' : 'payments'}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                currencyDisplayLabel(overview.currencyCode),
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$suggestionText • ${overview.groupCount} '
                '${overview.groupCount == 1 ? 'group' : 'groups'}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          Text(
            formatAmount(
              minorUnitsToAmount(overview.totalOutstandingMinor),
              overview.currencyCode,
            ),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: isSettled ? positiveColor : theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupCard({
    required ThemeData theme,
    required Group group,
    required GroupBalanceSummary? summary,
    required Color positiveColor,
    required Color negativeColor,
    required Color warningColor,
  }) {
    final isAdmin = _isAdminFor(group);
    final isLoaded = _isGroupLoaded(group.id);
    final streamError = _groupStreamErrors[group.id];
    final memberCount = <String>{
      if (group.createdBy.trim().isNotEmpty) group.createdBy.trim(),
      ...group.memberIds.map((u) => u.trim()).where((u) => u.isNotEmpty),
    }.length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  group.name,
                  style: theme.textTheme.titleLarge,
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _StatusChip(
                      label: group.currencyCode,
                      color: theme.colorScheme.primary,
                    ),
                    _StatusChip(
                      label: isAdmin ? 'Admin' : 'Member',
                      color: isAdmin
                          ? theme.colorScheme.tertiary
                          : theme.colorScheme.secondary,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '$memberCount ${memberCount == 1 ? 'member' : 'members'} • '
              '${isAdmin ? 'You can record payments directly' : 'Payments require admin approval'}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            if (!isLoaded)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LoadingIndicator(message: 'Loading group balances...'),
              )
            else if (streamError != null) ...[
              AuthStatusBanner(message: streamError, isError: true),
              const SizedBox(height: 10),
              CustomButton(
                label: 'Retry',
                icon: Icons.refresh_rounded,
                isOutlined: true,
                onPressed: () => _retryGroup(group.id),
              ),
            ] else if (summary != null) ...[
              if (summary.hasSettlementInconsistency) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: warningColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: warningColor.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: warningColor,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Accounting review required: approved settlements exceed current expense balances. Verify recent expense edits before settling.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: warningColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              _buildSuggestionsSection(
                theme: theme,
                group: group,
                summary: summary,
                isAdmin: isAdmin,
                positiveColor: positiveColor,
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 14),
              _buildMemberBalancesSection(
                theme: theme,
                group: group,
                summary: summary,
                positiveColor: positiveColor,
                negativeColor: negativeColor,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionsSection({
    required ThemeData theme,
    required Group group,
    required GroupBalanceSummary summary,
    required bool isAdmin,
    required Color positiveColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Suggested Payments',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (summary.suggestions.isNotEmpty)
              _StatusChip(
                label: '${summary.suggestions.length}',
                color: theme.colorScheme.primary,
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (summary.isSettled || summary.suggestions.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: positiveColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.check_circle_rounded, color: positiveColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'All settled! No payments are needed in this group.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: positiveColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Column(
            children: [
              for (var i = 0; i < summary.suggestions.length; i++) ...[
                _buildSuggestionCard(
                  theme: theme,
                  group: group,
                  suggestion: summary.suggestions[i],
                  isAdmin: isAdmin,
                ),
                if (i != summary.suggestions.length - 1)
                  const SizedBox(height: 10),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildSuggestionCard({
    required ThemeData theme,
    required Group group,
    required DebtSuggestion suggestion,
    required bool isAdmin,
  }) {
    final fromName = _memberLabel(suggestion.fromUid);
    final toName = _memberLabel(suggestion.toUid);
    final amountText = formatAmount(suggestion.amount, group.currencyCode);
    final buttonLabel = isAdmin ? 'Record Payment' : 'Request Settlement';
    final helperText = isAdmin
        ? 'Records directly as admin'
        : 'Sends request for admin approval';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '$fromName pays $toName',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                amountText,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (widget.settlementService != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  helperText,
                  style: theme.textTheme.bodySmall,
                ),
                ElevatedButton.icon(
                  onPressed: () => _openGuidedSettlement(
                    group: group,
                    suggestion: suggestion,
                  ),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                  ),
                  icon: Icon(
                    isAdmin
                        ? Icons.check_circle_outline_rounded
                        : Icons.send_outlined,
                    size: 18,
                  ),
                  label: Text(buttonLabel),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMemberBalancesSection({
    required ThemeData theme,
    required Group group,
    required GroupBalanceSummary summary,
    required Color positiveColor,
    required Color negativeColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Member Net Balances',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < summary.memberBalances.length; i++) ...[
          _buildMemberBalanceRow(
            theme: theme,
            group: group,
            balance: summary.memberBalances[i],
            positiveColor: positiveColor,
            negativeColor: negativeColor,
          ),
          if (i != summary.memberBalances.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildMemberBalanceRow({
    required ThemeData theme,
    required Group group,
    required MemberBalance balance,
    required Color positiveColor,
    required Color negativeColor,
  }) {
    final color = switch (balance.status) {
      BalanceStatus.getsBack => positiveColor,
      BalanceStatus.owes => negativeColor,
      BalanceStatus.settled => theme.colorScheme.onSurfaceVariant,
    };
    final signPrefix = balance.netBalanceMinor > 0
        ? '+'
        : (balance.netBalanceMinor < 0 ? '-' : '');
    final formatted =
        '$signPrefix${formatAmount(balance.netBalance.abs(), group.currencyCode)}';

    return Row(
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: color.withValues(alpha: 0.14),
          child: Text(
            _initialFor(_memberLabel(balance.uid)),
            style: theme.textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _memberLabel(balance.uid),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                balance.status.label,
                style: theme.textTheme.bodySmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          formatted,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  String _initialFor(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'M';
    return trimmed[0].toUpperCase();
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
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
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: color,
                ),
          ),
        ),
      ],
    );
  }
}
