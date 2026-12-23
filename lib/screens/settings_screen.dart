import 'package:flutter/material.dart';

import '../models/notification_preferences.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/settings_service.dart';
import '../theme/app_text_styles.dart';
import '../theme/theme_controller.dart';
import '../utils/app_info.dart';
import '../utils/validators.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';

/// Complete Settings screen organized into Account, Security, Appearance,
/// Notifications, and About sections.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.authService,
    this.firestoreService,
    required this.themeController,
    required this.settingsService,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService? firestoreService;
  final ThemeController themeController;
  final SettingsService settingsService;
  final VoidCallback? onToggleTheme;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  NotificationPreferences _notifications = const NotificationPreferences();
  bool _isLoadingPrefs = true;
  bool _isResettingPassword = false;
  bool _isLoggingOut = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _loadNotificationPreferences();
  }

  Future<void> _loadNotificationPreferences() async {
    try {
      final prefs = await widget.settingsService.loadNotificationPreferences();
      if (!mounted) return;
      setState(() {
        _notifications = prefs;
        _isLoadingPrefs = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingPrefs = false;
      });
    }
  }

  Future<void> _updateNotification({
    bool? expenseActivity,
    bool? settlementActivity,
    bool? groupActivity,
  }) async {
    try {
      final updated = await widget.settingsService.updateNotificationPreference(
        expenseActivity: expenseActivity,
        settlementActivity: settlementActivity,
        groupActivity: groupActivity,
      );
      if (!mounted) return;
      setState(() {
        _notifications = updated;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Could not save notification preference.';
        _statusIsError = true;
      });
    }
  }

  Future<void> _handleResetPassword() async {
    if (_isResettingPassword) return;
    final email = widget.authService.currentUser?.email?.trim() ?? '';
    final emailError = Validators.email(email);
    if (emailError != null) {
      setState(() {
        _statusMessage = 'No valid email address found for password reset.';
        _statusIsError = true;
      });
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset Password'),
        content: Text(
          'Send a password reset link to $email?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 18),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Send Link'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isResettingPassword = true;
      _statusMessage = null;
    });

    try {
      await widget.authService.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      setState(() {
        _isResettingPassword = false;
        _statusMessage = 'A password reset link has been sent to $email.';
        _statusIsError = false;
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isResettingPassword = false;
        _statusMessage = e.message;
        _statusIsError = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isResettingPassword = false;
        _statusMessage = 'Could not send password reset email.';
        _statusIsError = true;
      });
    }
  }

  Future<void> _handleLogout() async {
    if (_isLoggingOut) return;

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
            ),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isLoggingOut = true;
      _statusMessage = null;
    });

    try {
      await widget.authService.signOut();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoggingOut = false;
        _statusMessage = e.message;
        _statusIsError = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoggingOut = false;
        _statusMessage = 'Could not sign out right now. Please try again.';
        _statusIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final currentEmail = widget.authService.currentUser?.email?.trim() ?? '';

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Settings',
        showBackButton: false,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
      ),
      drawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.settings,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_statusMessage != null) ...[
                    AuthStatusBanner(
                      message: _statusMessage!,
                      isError: _statusIsError,
                    ),
                    const SizedBox(height: 16),
                  ],
                  // ACCOUNT
                  _SectionCard(
                    title: 'Account',
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.edit_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Edit Profile'),
                        subtitle: const Text('Update your display name'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.of(context)
                              .pushNamed(AppRoutes.editProfile);
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.email_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Change Email'),
                        subtitle: Text(
                          currentEmail.isNotEmpty
                              ? currentEmail
                              : 'Update your sign-in email',
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          await Navigator.of(context)
                              .pushNamed(AppRoutes.changeEmail);
                          if (mounted) {
                            setState(() {});
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // SECURITY
                  _SectionCard(
                    title: 'Security',
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.lock_outline_rounded,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Change Password'),
                        subtitle:
                            const Text('Update password with reauthentication'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.of(context)
                              .pushNamed(AppRoutes.changePassword);
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.mark_email_read_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Reset Password'),
                        subtitle: Text(
                          currentEmail.isNotEmpty
                              ? 'Send reset link to $currentEmail'
                              : 'Send a password reset email',
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: _isResettingPassword
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.chevron_right_rounded),
                        onTap:
                            _isResettingPassword ? null : _handleResetPassword,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.logout_rounded,
                          color: colorScheme.error,
                        ),
                        title: Text(
                          'Logout',
                          style: TextStyle(color: colorScheme.error),
                        ),
                        subtitle: const Text('Sign out of this device'),
                        trailing: _isLoggingOut
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : null,
                        onTap: _isLoggingOut ? null : _handleLogout,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // APPEARANCE
                  _SectionCard(
                    title: 'Appearance',
                    children: [
                      ValueListenableBuilder<ThemeMode>(
                        valueListenable: widget.themeController,
                        builder: (context, activeMode, _) {
                          return Column(
                            children: [
                              _ThemeOptionTile(
                                icon: Icons.light_mode_outlined,
                                title: 'Light Mode',
                                subtitle: 'Use bright surfaces and dark text',
                                isSelected: activeMode == ThemeMode.light,
                                onTap: () => widget.themeController
                                    .setThemeMode(ThemeMode.light),
                              ),
                              const Divider(height: 1),
                              _ThemeOptionTile(
                                icon: Icons.dark_mode_outlined,
                                title: 'Dark Mode',
                                subtitle: 'Use dark surfaces to reduce glare',
                                isSelected: activeMode == ThemeMode.dark,
                                onTap: () => widget.themeController
                                    .setThemeMode(ThemeMode.dark),
                              ),
                              const Divider(height: 1),
                              _ThemeOptionTile(
                                icon: Icons.brightness_auto_outlined,
                                title: 'System Default',
                                subtitle: 'Match your device appearance',
                                isSelected: activeMode == ThemeMode.system,
                                onTap: () => widget.themeController
                                    .setThemeMode(ThemeMode.system),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // NOTIFICATIONS
                  _SectionCard(
                    title: 'Notifications',
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(
                          Icons.receipt_long_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Expense Activity'),
                        subtitle: const Text('New, edited, or deleted expenses'),
                        value: _notifications.expenseActivity,
                        onChanged: _isLoadingPrefs
                            ? null
                            : (v) => _updateNotification(expenseActivity: v),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(
                          Icons.handshake_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Settlement Activity'),
                        subtitle: const Text(
                          'Requests, approvals, and recorded payments',
                        ),
                        value: _notifications.settlementActivity,
                        onChanged: _isLoadingPrefs
                            ? null
                            : (v) => _updateNotification(settlementActivity: v),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(
                          Icons.group_outlined,
                          color: colorScheme.primary,
                        ),
                        title: const Text('Group Activity'),
                        subtitle: const Text('Group updates and member changes'),
                        value: _notifications.groupActivity,
                        onChanged: _isLoadingPrefs
                            ? null
                            : (v) => _updateNotification(groupActivity: v),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'These preferences are saved locally on this device. Push notifications are not enabled.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // ABOUT
                  _SectionCard(
                    title: 'About SplitMate',
                    children: [
                      Text(
                        AppInfo.appName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        AppInfo.appType,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        AppInfo.description,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        AppInfo.versionLabel,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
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

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: AppTextStyles.sectionLabel(
              theme.textTheme.bodySmall?.color ??
                  theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeOptionTile extends StatelessWidget {
  const _ThemeOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        icon,
        color: isSelected ? colorScheme.primary : null,
      ),
      title: Text(
        title,
        style: isSelected
            ? TextStyle(
                color: colorScheme.primary,
                fontWeight: FontWeight.w700,
              )
            : null,
      ),
      subtitle: Text(subtitle),
      trailing: Icon(
        isSelected
            ? Icons.radio_button_checked_rounded
            : Icons.radio_button_unchecked_rounded,
        color: isSelected ? colorScheme.primary : null,
      ),
      onTap: onTap,
    );
  }
}
