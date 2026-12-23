import 'package:flutter/material.dart';

import '../models/group.dart';
import '../navigation/app_routes.dart';
import '../services/activity_service.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../widgets/activity_timeline.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Top-level Activity screen displaying the user's groups and allowing them
/// to inspect any member group's chronological activity timeline.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({
    super.key,
    required this.authService,
    this.firestoreService,
    required this.groupService,
    required this.activityService,
    this.hasSettlements = true,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService? firestoreService;
  final GroupService groupService;
  final ActivityService activityService;
  final bool hasSettlements;
  final VoidCallback? onToggleTheme;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  late Stream<List<Group>> _groupsStream;
  String? _selectedGroupId;

  @override
  void initState() {
    super.initState();
    _groupsStream = widget.groupService.watchUserGroups();
  }

  void _retry() {
    setState(() {
      _groupsStream = widget.groupService.watchUserGroups();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Activity',
        showBackButton: false,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
      ),
      drawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.activity,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
      body: SafeArea(
        child: StreamBuilder<List<Group>>(
          stream: _groupsStream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData &&
                !snapshot.hasError) {
              return const LoadingIndicator(message: 'Loading your groups...');
            }

            if (snapshot.hasError) {
              final error = snapshot.error;
              final message = error is GroupServiceException
                  ? error.message
                  : 'Could not load your groups. Please try again.';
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

            final groups = snapshot.data ?? const <Group>[];
            if (groups.isEmpty) {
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
                              Icons.history_rounded,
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
                              'Create or join a group to start seeing its activity timeline here.',
                              style: theme.textTheme.bodyMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 20),
                            CustomButton(
                              label: 'Create Group',
                              icon: Icons.add_rounded,
                              onPressed: () {
                                Navigator.of(context)
                                    .pushNamed(AppRoutes.createGroup);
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

            final selectedGroup = groups.firstWhere(
              (g) => g.id == _selectedGroupId,
              orElse: () => groups.first,
            );

            return RefreshIndicator(
              onRefresh: () async => _retry(),
              child: Align(
                alignment: Alignment.topCenter,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                DropdownButtonFormField<String>(
                                  key: ValueKey('activity_group_${selectedGroup.id}'),
                                  initialValue: selectedGroup.id,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Select Group',
                                    prefixIcon: Icon(Icons.group_outlined),
                                  ),
                                  items: groups
                                      .map(
                                        (group) => DropdownMenuItem<String>(
                                          value: group.id,
                                          child: Text(
                                            '${group.name} (${group.currencyCode})',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      )
                                      .toList(growable: false),
                                  onChanged: (value) {
                                    if (value != null) {
                                      setState(() {
                                        _selectedGroupId = value;
                                      });
                                    }
                                  },
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '${selectedGroup.memberIds.length} ${selectedGroup.memberIds.length == 1 ? 'member' : 'members'} • ${currencyDisplayLabel(selectedGroup.currencyCode)}',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        GroupActivityTimeline(
                          group: selectedGroup,
                          activityService: widget.activityService,
                          isInsideGroupDetails: false,
                          hasSettlements: widget.hasSettlements,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
