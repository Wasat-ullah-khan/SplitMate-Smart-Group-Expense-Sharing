import 'dart:async';

import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/notification_service.dart';
import '../theme/app_radii.dart';
import '../theme/app_semantic_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import 'splitmate_logo.dart';

/// Top-level destinations exposed in the global Material 3 navigation drawer.
///
/// Only currently implemented SplitMate modules are included (no placeholders).
enum AppDrawerDestination {
  dashboard,
  groups,
  joinGroup,
  activity,
  settlementAssistant,
  notifications,
  reports,
  currencyConverter,
  profile,
  settings,
  about,
}

/// Reusable Material 3 global [NavigationDrawer] allowing direct switching
/// between major SplitMate sections without stacking duplicate routes.
class AppNavigationDrawer extends StatefulWidget {
  const AppNavigationDrawer({
    super.key,
    this.currentDestination,
    this.isChildScreen = false,
    required this.authService,
    this.firestoreService,
    this.notificationService,
  });

  final AppDrawerDestination? currentDestination;
  final bool isChildScreen;
  final AuthService authService;
  final FirestoreService? firestoreService;
  final NotificationService? notificationService;

  @override
  State<AppNavigationDrawer> createState() => _AppNavigationDrawerState();
}

class _AppNavigationDrawerState extends State<AppNavigationDrawer> {
  UserProfile? _profile;
  NotificationService? _boundNotificationService;
  StreamSubscription<int>? _unreadSub;
  int _unreadCount = 0;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final resolvedService =
        widget.notificationService ?? NotificationServiceScope.maybeOf(context);
    if (resolvedService != _boundNotificationService) {
      _boundNotificationService = resolvedService;
      _subscribeUnreadCount(resolvedService);
    }
  }

  @override
  void didUpdateWidget(covariant AppNavigationDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notificationService != widget.notificationService) {
      final resolvedService = widget.notificationService ??
          NotificationServiceScope.maybeOf(context);
      if (resolvedService != _boundNotificationService) {
        _boundNotificationService = resolvedService;
        _subscribeUnreadCount(resolvedService);
      }
    }
  }

  void _subscribeUnreadCount(NotificationService? service) {
    _unreadSub?.cancel();
    _unreadSub = null;
    if (service == null) {
      if (_unreadCount != 0) {
        setState(() {
          _unreadCount = 0;
        });
      }
      return;
    }

    _unreadSub = service.watchUnreadCount().listen(
      (count) {
        if (!mounted) return;
        setState(() {
          _unreadCount = count;
        });
      },
      onError: (Object _) {
        // Keep drawer usable even if unread count stream encounters an error.
      },
    );
  }

  @override
  void dispose() {
    _unreadSub?.cancel();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final user = widget.authService.currentUser;
    final firestore = widget.firestoreService;
    if (user == null || firestore == null) return;

    try {
      final profile = await firestore.getUserProfile(user.uid);
      if (!mounted) return;
      setState(() {
        _profile = profile;
      });
    } catch (_) {
      // Keep Firebase Auth fallback if Firestore is unavailable.
    }
  }

  String _initialFor(String displayName, String email) {
    final name = displayName.trim();
    if (name.isNotEmpty) return name[0].toUpperCase();
    final mail = email.trim();
    if (mail.isNotEmpty) return mail[0].toUpperCase();
    return 'U';
  }

  String _routeFor(AppDrawerDestination destination) {
    return switch (destination) {
      AppDrawerDestination.dashboard => AppRoutes.dashboard,
      AppDrawerDestination.groups => AppRoutes.groups,
      AppDrawerDestination.joinGroup => AppRoutes.joinGroup,
      AppDrawerDestination.activity => AppRoutes.activity,
      AppDrawerDestination.settlementAssistant => AppRoutes.settlementAssistant,
      AppDrawerDestination.notifications => AppRoutes.notifications,
      AppDrawerDestination.reports => AppRoutes.reports,
      AppDrawerDestination.currencyConverter => AppRoutes.currencyConverter,
      AppDrawerDestination.profile => AppRoutes.profile,
      AppDrawerDestination.settings => AppRoutes.settings,
      AppDrawerDestination.about => AppRoutes.about,
    };
  }

  void _onDestinationSelected(int index) {
    if (index < 0 || index >= AppDrawerDestination.values.length) return;
    final target = AppDrawerDestination.values[index];
    final navigator = Navigator.of(context);

    // Always close the drawer first.
    navigator.pop();

    // Selecting the active top-level section simply closes the drawer.
    if (!widget.isChildScreen && target == widget.currentDestination) {
      return;
    }

    if (target == AppDrawerDestination.dashboard) {
      navigator.popUntil((route) => route.isFirst);
      return;
    }

    final targetRoute = _routeFor(target);
    if (!widget.isChildScreen &&
        widget.currentDestination == AppDrawerDestination.dashboard) {
      navigator.pushNamed(targetRoute);
    } else {
      navigator.pushNamedAndRemoveUntil(
        targetRoute,
        (route) => route.isFirst,
      );
    }
  }

  Future<void> _confirmAndLogout() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Logout'),
        content: const Text(
          'Are you sure you want to sign out of SplitMate?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            child: const Text('Logout'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    // Close the drawer before signing out.
    if (navigator.canPop()) {
      navigator.pop();
    }

    try {
      await widget.authService.signOut();
      navigator.popUntil((route) => route.isFirst);
    } on AuthException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text('Could not sign out right now. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final user = widget.authService.currentUser;

    final profileName = _profile?.displayName.trim() ?? '';
    final authName = user?.displayName?.trim() ?? '';
    final displayName = profileName.isNotEmpty
        ? profileName
        : (authName.isNotEmpty ? authName : 'SplitMate User');

    final profileEmail = _profile?.email.trim() ?? '';
    final authEmail = user?.email?.trim() ?? '';
    final email = profileEmail.isNotEmpty ? profileEmail : authEmail;

    final selectedIndex = widget.currentDestination == null
        ? null
        : AppDrawerDestination.values.indexOf(widget.currentDestination!);

    final semantic = context.semanticColors;

    return NavigationDrawer(
      selectedIndex: selectedIndex,
      onDestinationSelected: _onDestinationSelected,
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: semantic.heroBackground,
            borderRadius: AppRadii.lgAll,
            border: Border.all(color: semantic.heroBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SplitMateLogo(
                size: 32,
                showWordmark: true,
                onDark: true,
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor:
                        semantic.brandTeal.withValues(alpha: 0.24),
                    child: Text(
                      _initialFor(displayName, email),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: semantic.heroForeground,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (email.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            email,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: semantic.heroMuted,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 16, 6),
          child: Text(
            'MAIN NAVIGATION',
            style: AppTextStyles.sectionLabel(
              theme.textTheme.bodySmall?.color ?? colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard_rounded),
          label: Text('Dashboard'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.group_outlined),
          selectedIcon: Icon(Icons.group_rounded),
          label: Text('My Groups'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.group_add_outlined),
          selectedIcon: Icon(Icons.group_add_rounded),
          label: Text('Join Group'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.history_outlined),
          selectedIcon: Icon(Icons.history_rounded),
          label: Text('Activity'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.auto_fix_high_outlined),
          selectedIcon: Icon(Icons.auto_fix_high_rounded),
          label: Text('Settle Up'),
        ),
        NavigationDrawerDestination(
          icon: Badge.count(
            count: _unreadCount,
            isLabelVisible: _unreadCount > 0,
            child: const Icon(Icons.notifications_outlined),
          ),
          selectedIcon: Badge.count(
            count: _unreadCount,
            isLabelVisible: _unreadCount > 0,
            child: const Icon(Icons.notifications_rounded),
          ),
          label: const Text('Notifications'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.bar_chart_outlined),
          selectedIcon: Icon(Icons.bar_chart_rounded),
          label: Text('Reports'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.currency_exchange_outlined),
          selectedIcon: Icon(Icons.currency_exchange_rounded),
          label: Text('Converter'),
        ),
        const Divider(indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 16, 6),
          child: Text(
            'PERSONAL',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.textTheme.bodyMedium?.color,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.person_outline_rounded),
          selectedIcon: Icon(Icons.person_rounded),
          label: Text('My Profile'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings_rounded),
          label: Text('Settings'),
        ),
        const NavigationDrawerDestination(
          icon: Icon(Icons.info_outline_rounded),
          selectedIcon: Icon(Icons.info_rounded),
          label: Text('About SplitMate'),
        ),
        const Divider(indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
          child: ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            leading: Icon(Icons.logout_rounded, color: colorScheme.error),
            title: Text(
              'Logout',
              style: TextStyle(
                color: colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
            onTap: _confirmAndLogout,
          ),
        ),
      ],
    );
  }
}
