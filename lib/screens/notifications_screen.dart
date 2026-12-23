import 'package:flutter/material.dart';

import '../models/app_notification.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../services/notification_service.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Top-level Notification Center displaying the signed-in user's personal
/// in-app notifications stored at `users/{uid}/notifications`.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    required this.notificationService,
    required this.groupService,
    required this.expenseService,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final NotificationService notificationService;
  final GroupService groupService;
  final ExpenseService expenseService;
  final VoidCallback? onToggleTheme;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late Stream<List<AppNotification>> _notificationsStream;
  bool _isMarkingAll = false;
  final Set<String> _busyIds = {};

  @override
  void initState() {
    super.initState();
    _notificationsStream =
        widget.notificationService.watchCurrentUserNotifications();
  }

  void _retry() {
    setState(() {
      _notificationsStream =
          widget.notificationService.watchCurrentUserNotifications();
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _markAllAsRead() async {
    if (_isMarkingAll) return;
    setState(() {
      _isMarkingAll = true;
    });
    try {
      await widget.notificationService.markAllAsRead();
    } on NotificationServiceException catch (e) {
      _showMessage(e.message);
    } catch (_) {
      _showMessage('Could not mark all notifications as read.');
    } finally {
      if (mounted) {
        setState(() {
          _isMarkingAll = false;
        });
      }
    }
  }

  Future<void> _deleteNotification(AppNotification notification) async {
    if (_busyIds.contains(notification.notificationId)) return;
    setState(() {
      _busyIds.add(notification.notificationId);
    });
    try {
      await widget.notificationService
          .deleteNotification(notification.notificationId);
    } on NotificationServiceException catch (e) {
      _showMessage(e.message);
    } catch (_) {
      _showMessage('Could not delete notification.');
    } finally {
      if (mounted) {
        setState(() {
          _busyIds.remove(notification.notificationId);
        });
      }
    }
  }

  Future<void> _handleNotificationTap(AppNotification notification) async {
    if (_busyIds.contains(notification.notificationId)) return;
    setState(() {
      _busyIds.add(notification.notificationId);
    });

    try {
      if (!notification.isRead) {
        try {
          await widget.notificationService
              .markAsRead(notification.notificationId);
        } catch (_) {
          // Proceed with navigation even if marking read briefly fails.
        }
      }

      if (!mounted) return;

      if (notification.notificationType == NotificationType.joinRequestRejected) {
        final label = notification.groupName.isNotEmpty
            ? '"${notification.groupName}"'
            : 'this group';
        _showMessage('Your request to join $label was declined.');
        return;
      }

      final groupId = notification.groupId.trim();
      if (groupId.isEmpty) {
        _showMessage('This item is no longer available.');
        return;
      }

      final group = await widget.groupService.getGroup(groupId);
      if (!mounted) return;
      if (group == null) {
        _showMessage('This group is no longer available.');
        return;
      }

      final currentUid = widget.authService.currentUser?.uid.trim() ?? '';
      if (currentUid.isEmpty || !group.memberIds.contains(currentUid)) {
        _showMessage('You are no longer a member of "${group.name}".');
        return;
      }

      switch (notification.notificationType) {
        case NotificationType.expenseDeleted:
          _showMessage('This expense was deleted.');
          await Navigator.of(context).pushNamed(
            AppRoutes.expenseHistory,
            arguments: group,
          );
        case NotificationType.expenseAdded:
        case NotificationType.expenseUpdated:
          final expenseId = notification.targetId.trim();
          if (expenseId.isEmpty) {
            await Navigator.of(context).pushNamed(
              AppRoutes.expenseHistory,
              arguments: group,
            );
            return;
          }
          final expense = await widget.expenseService.getExpense(
            groupId: group.id,
            expenseId: expenseId,
          );
          if (!mounted) return;
          if (expense == null) {
            _showMessage('This expense is no longer available.');
            return;
          }
          await Navigator.of(context).pushNamed(
            AppRoutes.expenseDetails,
            arguments: ExpenseDetailsArgs(
              group: group,
              expenseId: expense.id,
              initialExpense: expense,
            ),
          );
        case NotificationType.settlementRequested:
        case NotificationType.settlementApproved:
        case NotificationType.settlementRejected:
        case NotificationType.settlementRecorded:
          await Navigator.of(context).pushNamed(
            AppRoutes.settlementHistory,
            arguments: group,
          );
        case NotificationType.memberAdded:
        case NotificationType.memberRemoved:
        case NotificationType.joinRequestApproved:
          await Navigator.of(context).pushNamed(
            AppRoutes.groupDetails,
            arguments: group,
          );
        case NotificationType.joinRequested:
          if (group.createdBy.trim() == currentUid) {
            await Navigator.of(context).pushNamed(
              AppRoutes.groupInvitations,
              arguments: group,
            );
          } else {
            await Navigator.of(context).pushNamed(
              AppRoutes.groupDetails,
              arguments: group,
            );
          }
        case NotificationType.joinRequestRejected:
          break;
      }
    } catch (_) {
      _showMessage('Could not open this notification target right now.');
    } finally {
      if (mounted) {
        setState(() {
          _busyIds.remove(notification.notificationId);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Notifications',
        showBackButton: false,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
      ),
      drawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.notifications,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
        notificationService: widget.notificationService,
      ),
      body: SafeArea(
        child: StreamBuilder<List<AppNotification>>(
          stream: _notificationsStream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData &&
                !snapshot.hasError) {
              return const LoadingIndicator(
                message: 'Loading notifications...',
              );
            }

            if (snapshot.hasError) {
              final error = snapshot.error;
              final message = error is NotificationServiceException
                  ? error.message
                  : 'Could not load notifications. Please try again.';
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

            final notifications =
                snapshot.data ?? const <AppNotification>[];
            if (notifications.isEmpty) {
              return RefreshIndicator(
                onRefresh: () async => _retry(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(24),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.notifications_none_rounded,
                                  size: 46,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'No Notifications Yet',
                                  style: theme.textTheme.headlineMedium,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Updates about expenses, settlements, and group members will appear here in real time.',
                                  style: theme.textTheme.bodyMedium,
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            final unreadCount =
                notifications.where((item) => !item.isRead).length;

            return RefreshIndicator(
              onRefresh: () async => _retry(),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    itemCount: notifications.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return _buildSummaryHeader(theme, unreadCount);
                      }
                      final item = notifications[index - 1];
                      return _NotificationCard(
                        notification: item,
                        isBusy: _busyIds.contains(item.notificationId),
                        onTap: () => _handleNotificationTap(item),
                        onDelete: () => _deleteNotification(item),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSummaryHeader(ThemeData theme, int unreadCount) {
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              unreadCount > 0
                  ? Icons.notifications_active_rounded
                  : Icons.done_all_rounded,
              size: 18,
              color: unreadCount > 0
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              unreadCount > 0 ? '$unreadCount unread' : 'All caught up',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: unreadCount > 0
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        if (unreadCount > 0)
          TextButton.icon(
            onPressed: _isMarkingAll ? null : _markAllAsRead,
            icon: _isMarkingAll
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.done_all_rounded, size: 18),
            label: const Text('Mark All as Read'),
          ),
      ],
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.notification,
    required this.isBusy,
    required this.onTap,
    required this.onDelete,
  });

  final AppNotification notification;
  final bool isBusy;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  static const List<String> _months = [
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

  (IconData, Color) _visualsFor(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final positive =
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final warning =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
    final error = theme.colorScheme.error;
    final primary = theme.colorScheme.primary;
    final secondary = theme.colorScheme.secondary;

    return switch (notification.notificationType) {
      NotificationType.expenseAdded => (Icons.receipt_long_rounded, primary),
      NotificationType.expenseUpdated => (Icons.edit_note_rounded, warning),
      NotificationType.expenseDeleted => (Icons.delete_outline_rounded, error),
      NotificationType.settlementRequested => (Icons.schedule_send_rounded, warning),
      NotificationType.settlementApproved => (Icons.check_circle_rounded, positive),
      NotificationType.settlementRejected => (Icons.cancel_outlined, error),
      NotificationType.settlementRecorded => (Icons.payments_rounded, positive),
      NotificationType.memberAdded => (Icons.person_add_alt_1_rounded, secondary),
      NotificationType.memberRemoved => (Icons.person_remove_rounded, error),
      NotificationType.joinRequested => (Icons.person_search_rounded, warning),
      NotificationType.joinRequestApproved => (Icons.how_to_reg_rounded, positive),
      NotificationType.joinRequestRejected => (Icons.person_off_rounded, error),
    };
  }

  String _relativeTime(DateTime? dateTime) {
    if (dateTime == null) return 'Just now';
    final diff = DateTime.now().difference(dateTime);
    if (diff.isNegative || diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    final weeks = diff.inDays ~/ 7;
    if (weeks < 5) return '${weeks}w ago';
    return _exactDateTime(dateTime);
  }

  String _exactDateTime(DateTime dateTime) {
    final local = dateTime.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = _months[local.month - 1];
    final year = local.year;
    final hour12 = local.hour == 0
        ? 12
        : (local.hour > 12 ? local.hour - 12 : local.hour);
    final minute = local.minute.toString().padLeft(2, '0');
    final suffix = local.hour >= 12 ? 'PM' : 'AM';
    return '$day $month $year, $hour12:$minute $suffix';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final (icon, accentColor) = _visualsFor(context);
    final isUnread = !notification.isRead;
    final cardColor = isUnread
        ? colorScheme.primaryContainer.withValues(
            alpha: theme.brightness == Brightness.dark ? 0.28 : 0.35,
          )
        : theme.cardTheme.color ?? colorScheme.surface;

    return Card(
      color: cardColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isUnread
              ? colorScheme.primary.withValues(alpha: 0.45)
              : colorScheme.outlineVariant.withValues(alpha: 0.5),
          width: isUnread ? 1.2 : 1,
        ),
      ),
      child: InkWell(
        onTap: isBusy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: isUnread ? 0.18 : 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: isUnread
                      ? accentColor
                      : accentColor.withValues(alpha: 0.7),
                  size: 20,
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
                            notification.title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight:
                                  isUnread ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (isUnread) ...[
                          const SizedBox(width: 6),
                          Container(
                            key: ValueKey(
                              'unread_dot_${notification.notificationId}',
                            ),
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(top: 5),
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      notification.message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight:
                            isUnread ? FontWeight.w500 : FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (notification.groupName.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              notification.groupName,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        Text(
                          _relativeTime(notification.createdAt),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (notification.createdAt != null)
                          Text(
                            _exactDateTime(notification.createdAt!),
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete notification',
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
                visualDensity: VisualDensity.compact,
                onPressed: isBusy ? null : onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
