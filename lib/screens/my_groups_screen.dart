import 'package:flutter/material.dart';

import '../models/group.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Displays the authenticated user's groups with real-time Firestore updates.
class MyGroupsScreen extends StatefulWidget {
  const MyGroupsScreen({
    super.key,
    required this.authService,
    this.firestoreService,
    required this.groupService,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService? firestoreService;
  final GroupService groupService;
  final VoidCallback? onToggleTheme;

  @override
  State<MyGroupsScreen> createState() => _MyGroupsScreenState();
}

class _MyGroupsScreenState extends State<MyGroupsScreen> {
  late Stream<List<Group>> _groupsStream;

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

  void _openCreateGroup() {
    Navigator.of(context).pushNamed(AppRoutes.createGroup);
  }

  void _openGroupDetails(Group group) {
    Navigator.of(context).pushNamed(
      AppRoutes.groupDetails,
      arguments: group,
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = widget.authService.currentUser?.uid;

    return Scaffold(
      appBar: CommonAppBar(
        title: 'My Groups',
        showBackButton: false,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
        actions: [
          IconButton(
            tooltip: 'Create Group',
            onPressed: _openCreateGroup,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      drawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.groups,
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
              return _ErrorView(message: message, onRetry: _retry);
            }

            final groups = snapshot.data ?? const <Group>[];
            if (groups.isEmpty) {
              return _EmptyGroupsView(onCreateFirstGroup: _openCreateGroup);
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
                              '${groups.length} ${groups.length == 1 ? 'group' : 'groups'}',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          SizedBox(
                            height: 40,
                            child: ElevatedButton.icon(
                              onPressed: _openCreateGroup,
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('Create Group'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                        itemCount: groups.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final group = groups[index];
                          final isCreator =
                              currentUid != null && group.createdBy == currentUid;
                          return _GroupCard(
                            group: group,
                            isCreator: isCreator,
                            onTap: () => _openGroupDetails(group),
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

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    required this.isCreator,
    required this.onTap,
  });

  final Group group;
  final bool isCreator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final memberCount = group.memberIds.length;
    final memberLabel = memberCount == 1 ? '1 member' : '$memberCount members';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Hero(
                tag: 'group-icon-${group.id}',
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.group_outlined,
                    color: colorScheme.primary,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            group.name,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _Badge(
                          label: group.currencyCode,
                          color: colorScheme.secondary,
                        ),
                      ],
                    ),
                    if (group.description.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        group.description,
                        style: theme.textTheme.bodyMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.people_outline_rounded,
                              size: 16,
                              color: theme.textTheme.bodyMedium?.color,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              memberLabel,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ],
                        ),
                        if (isCreator)
                          _Badge(
                            label: 'Creator',
                            color: colorScheme.primary,
                            icon: Icons.verified_user_outlined,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.textTheme.bodyMedium?.color,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

class _EmptyGroupsView extends StatelessWidget {
  const _EmptyGroupsView({required this.onCreateFirstGroup});

  final VoidCallback onCreateFirstGroup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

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
                      color: colorScheme.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.group_add_outlined,
                      size: 40,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'No Groups Yet',
                    style: theme.textTheme.headlineMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Create a group to start organizing shared expenses with friends, family, or roommates.',
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  CustomButton(
                    label: 'Create Your First Group',
                    icon: Icons.add_rounded,
                    onPressed: onCreateFirstGroup,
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

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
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
                    onPressed: onRetry,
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
