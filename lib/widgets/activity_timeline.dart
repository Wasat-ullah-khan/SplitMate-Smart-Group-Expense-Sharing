import 'package:flutter/material.dart';

import '../models/group.dart';
import '../models/group_activity.dart';
import '../navigation/app_routes.dart';
import '../services/activity_service.dart';
import 'auth_status_banner.dart';
import 'custom_button.dart';
import 'loading_indicator.dart';

/// Read-only, real-time chronological activity timeline for a SplitMate [group].
///
/// Supports live stream updates for the newest page, cursor-based loading of
/// older entries, pull-to-refresh, empty/loading/error states, and safe tap
/// navigation to related records.
class GroupActivityTimeline extends StatefulWidget {
  const GroupActivityTimeline({
    super.key,
    required this.group,
    required this.activityService,
    this.isInsideGroupDetails = false,
    this.hasSettlements = true,
    this.pageSize = ActivityService.defaultPageSize,
    this.now,
  });

  final Group group;
  final ActivityService activityService;
  final bool isInsideGroupDetails;
  final bool hasSettlements;
  final int pageSize;
  final DateTime Function()? now;

  @override
  State<GroupActivityTimeline> createState() => _GroupActivityTimelineState();
}

class _GroupActivityTimelineState extends State<GroupActivityTimeline> {
  late Stream<List<GroupActivity>> _activityStream;
  final List<GroupActivity> _olderActivities = [];
  bool _isLoadingMore = false;
  bool _hasMore = false;
  String? _loadMoreError;
  DateTime? _lastCursor;
  int _lastLiveCount = 0;

  @override
  void initState() {
    super.initState();
    _initStream();
  }

  @override
  void didUpdateWidget(covariant GroupActivityTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.group.id != widget.group.id) {
      _olderActivities.clear();
      _hasMore = false;
      _loadMoreError = null;
      _lastCursor = null;
      _lastLiveCount = 0;
      _initStream();
    }
  }

  void _initStream() {
    _activityStream = widget.activityService.watchGroupActivities(
      widget.group.id,
      limit: widget.pageSize,
    );
  }

  Future<void> _refresh() async {
    setState(() {
      _olderActivities.clear();
      _loadMoreError = null;
      _lastCursor = null;
      _hasMore = false;
      _initStream();
    });
  }

  List<GroupActivity> _mergeActivities(List<GroupActivity> liveItems) {
    final seen = <String>{};
    final merged = <GroupActivity>[];
    for (final item in liveItems) {
      if (seen.add(item.activityId)) {
        merged.add(item);
      }
    }
    for (final item in _olderActivities) {
      if (seen.add(item.activityId)) {
        merged.add(item);
      }
    }
    return merged;
  }

  Future<void> _loadOlder(List<GroupActivity> currentMerged) async {
    if (_isLoadingMore || currentMerged.isEmpty) return;

    final cursor = currentMerged.last.createdAt ?? _lastCursor;
    if (cursor == null) {
      setState(() {
        _hasMore = false;
      });
      return;
    }

    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });

    try {
      final page = await widget.activityService.getGroupActivities(
        widget.group.id,
        limit: widget.pageSize,
        startAfterCreatedAt: cursor,
      );
      if (!mounted) return;
      final existingIds = {
        ...currentMerged.map((a) => a.activityId),
        ..._olderActivities.map((a) => a.activityId),
      };
      final additions = page
          .where((a) => !existingIds.contains(a.activityId))
          .toList(growable: false);
      setState(() {
        _olderActivities.addAll(additions);
        _lastCursor = page.isNotEmpty ? page.last.createdAt : cursor;
        _hasMore = page.length >= widget.pageSize && additions.isNotEmpty;
        _isLoadingMore = false;
      });
    } on ActivityServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingMore = false;
        _loadMoreError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingMore = false;
        _loadMoreError = 'Could not load older activities. Please try again.';
      });
    }
  }

  void _handleActivityTap(GroupActivity activity) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    switch (activity.actionType) {
      case ActivityActionType.expenseAdded:
      case ActivityActionType.expenseUpdated:
        if (activity.targetId.trim().isEmpty) return;
        Navigator.of(context).pushNamed(
          AppRoutes.expenseDetails,
          arguments: ExpenseDetailsArgs(
            group: widget.group,
            expenseId: activity.targetId,
          ),
        );
      case ActivityActionType.expenseDeleted:
        messenger?.showSnackBar(
          const SnackBar(
            content: Text('This expense was deleted and can no longer be opened.'),
          ),
        );
      case ActivityActionType.settlementRequested:
      case ActivityActionType.settlementApproved:
      case ActivityActionType.settlementRejected:
      case ActivityActionType.settlementRecorded:
        if (!widget.hasSettlements) return;
        Navigator.of(context).pushNamed(
          AppRoutes.settlementHistory,
          arguments: widget.group,
        );
      case ActivityActionType.groupCreated:
      case ActivityActionType.memberAdded:
      case ActivityActionType.memberRemoved:
      case ActivityActionType.joinRequested:
      case ActivityActionType.joinRequestApproved:
      case ActivityActionType.joinRequestRejected:
        if (widget.isInsideGroupDetails) return;
        Navigator.of(context).pushNamed(
          AppRoutes.groupDetails,
          arguments: widget.group,
        );
    }
  }

  bool _canTap(GroupActivity activity) {
    return switch (activity.actionType) {
      ActivityActionType.expenseAdded ||
      ActivityActionType.expenseUpdated =>
        activity.targetId.trim().isNotEmpty,
      ActivityActionType.expenseDeleted => true,
      ActivityActionType.settlementRequested ||
      ActivityActionType.settlementApproved ||
      ActivityActionType.settlementRejected ||
      ActivityActionType.settlementRecorded =>
        widget.hasSettlements,
      ActivityActionType.groupCreated ||
      ActivityActionType.memberAdded ||
      ActivityActionType.memberRemoved ||
      ActivityActionType.joinRequested ||
      ActivityActionType.joinRequestApproved ||
      ActivityActionType.joinRequestRejected =>
        !widget.isInsideGroupDetails,
    };
  }

  String _formatRelativeTime(DateTime? createdAt) {
    if (createdAt == null) return 'Just now';
    final reference = (widget.now ?? DateTime.now)();
    final diff = reference.difference(createdAt);
    if (diff.isNegative || diff.inSeconds < 45) return 'Just now';
    if (diff.inMinutes < 2) return '1 minute ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes} minutes ago';
    if (diff.inHours < 2) return '1 hour ago';
    if (diff.inHours < 24) return '${diff.inHours} hours ago';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays} days ago';
    return _formatExactDate(createdAt);
  }

  String _formatExactDate(DateTime? date) {
    if (date == null) return 'Syncing timestamp...';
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
    final hour12 = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';
    return '${date.day} ${months[date.month - 1]} ${date.year} • $hour12:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return StreamBuilder<List<GroupActivity>>(
      stream: _activityStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData &&
            !snapshot.hasError) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: LoadingIndicator(message: 'Loading activity timeline...'),
          );
        }

        if (snapshot.hasError) {
          final error = snapshot.error;
          final message = error is ActivityServiceException
              ? error.message
              : 'Could not load group activity. Please try again.';
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AuthStatusBanner(message: message, isError: true),
                  const SizedBox(height: 14),
                  CustomButton(
                    label: 'Retry',
                    icon: Icons.refresh_rounded,
                    isOutlined: true,
                    onPressed: _refresh,
                  ),
                ],
              ),
            ),
          );
        }

        final liveItems = snapshot.data ?? const <GroupActivity>[];
        if (liveItems.length != _lastLiveCount) {
          _lastLiveCount = liveItems.length;
          if (_olderActivities.isEmpty) {
            _hasMore = liveItems.length >= widget.pageSize;
          }
        }
        final items = _mergeActivities(liveItems);

        if (items.isEmpty) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.history_rounded,
                      size: 36,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No Activity Yet',
                    style: theme.textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Actions like new expenses, member changes, and settlements will appear here chronologically.',
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }

        final canLoadMore =
            _hasMore || (liveItems.length >= widget.pageSize && _olderActivities.isEmpty);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Activity Timeline',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh Activity',
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh_rounded, size: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (var i = 0; i < items.length; i++)
                      _ActivityTimelineTile(
                        activity: items[i],
                        relativeTime: _formatRelativeTime(items[i].createdAt),
                        exactDateTime: _formatExactDate(items[i].createdAt),
                        isLast: i == items.length - 1,
                        onTap: _canTap(items[i])
                            ? () => _handleActivityTap(items[i])
                            : null,
                      ),
                  ],
                ),
              ),
            ),
            if (_loadMoreError != null) ...[
              const SizedBox(height: 12),
              AuthStatusBanner(message: _loadMoreError!, isError: true),
            ],
            if (canLoadMore) ...[
              const SizedBox(height: 12),
              CustomButton(
                label: 'Load Older Activities',
                icon: Icons.expand_more_rounded,
                isOutlined: true,
                isLoading: _isLoadingMore,
                onPressed: _isLoadingMore ? null : () => _loadOlder(items),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ActivityTimelineTile extends StatelessWidget {
  const _ActivityTimelineTile({
    required this.activity,
    required this.relativeTime,
    required this.exactDateTime,
    required this.isLast,
    this.onTap,
  });

  final GroupActivity activity;
  final String relativeTime;
  final String exactDateTime;
  final bool isLast;
  final VoidCallback? onTap;

  IconData _iconFor(ActivityActionType type) {
    return switch (type) {
      ActivityActionType.groupCreated => Icons.group_add_outlined,
      ActivityActionType.memberAdded => Icons.person_add_outlined,
      ActivityActionType.memberRemoved => Icons.person_remove_outlined,
      ActivityActionType.expenseAdded => Icons.receipt_long_outlined,
      ActivityActionType.expenseUpdated => Icons.edit_note_rounded,
      ActivityActionType.expenseDeleted => Icons.delete_outline_rounded,
      ActivityActionType.settlementRequested => Icons.send_rounded,
      ActivityActionType.settlementApproved => Icons.check_circle_outline_rounded,
      ActivityActionType.settlementRejected => Icons.cancel_outlined,
      ActivityActionType.settlementRecorded => Icons.handshake_outlined,
      ActivityActionType.joinRequested => Icons.person_search_outlined,
      ActivityActionType.joinRequestApproved => Icons.how_to_reg_rounded,
      ActivityActionType.joinRequestRejected => Icons.person_off_outlined,
    };
  }

  Color _colorFor(ActivityActionType type, ColorScheme scheme) {
    return switch (type) {
      ActivityActionType.expenseDeleted ||
      ActivityActionType.memberRemoved ||
      ActivityActionType.settlementRejected ||
      ActivityActionType.joinRequestRejected =>
        scheme.error,
      ActivityActionType.settlementRequested ||
      ActivityActionType.expenseUpdated ||
      ActivityActionType.joinRequested =>
        scheme.secondary,
      _ => scheme.primary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final accent = _colorFor(activity.actionType, colorScheme);
    final borderColor = colorScheme.outline.withValues(alpha: 0.35);

    final content = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 38,
            child: Column(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _iconFor(activity.actionType),
                    size: 18,
                    color: accent,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: borderColor,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        activity.actionType.label,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        relativeTime,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    activity.description,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.textTheme.bodyLarge?.color,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'By ${activity.actorDisplayName} • $exactDateTime',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          if (onTap != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: theme.textTheme.bodySmall?.color,
              ),
            ),
        ],
      ),
    );

    if (onTap == null) {
      return content;
    }

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: content,
      ),
    );
  }
}
