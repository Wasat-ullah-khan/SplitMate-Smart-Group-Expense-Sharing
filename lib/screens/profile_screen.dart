import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../theme/app_radii.dart';
import '../theme/app_semantic_colors.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Displays the authenticated user's real Firestore profile with Firebase Auth
/// fallback, circular initial avatar, account details, and navigation to
/// Edit Profile and Settings.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final VoidCallback? onToggleTheme;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserProfile? _profile;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final user = widget.authService.currentUser;
    if (user == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Please sign in to view your profile.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final profile = await widget.firestoreService.getUserProfile(user.uid);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _isLoading = false;
      });
    } on FirestoreServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage =
            'Could not load your profile details. Showing account information instead.';
      });
    }
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'Not available';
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
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  String _avatarInitial(String? displayName, String? email) {
    final name = displayName?.trim() ?? '';
    if (name.isNotEmpty) return name[0].toUpperCase();
    final mail = email?.trim() ?? '';
    if (mail.isNotEmpty) return mail[0].toUpperCase();
    return 'U';
  }

  Future<void> _openEditProfile(String? currentName) async {
    final updated = await Navigator.of(context).pushNamed(
      AppRoutes.editProfile,
      arguments: currentName,
    );
    if (updated == true && mounted) {
      await _loadProfile();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = widget.authService.currentUser;

    final profileName = _profile?.displayName.trim() ?? '';
    final authName = user?.displayName?.trim() ?? '';
    final displayName = profileName.isNotEmpty ? profileName : authName;

    final profileEmail = _profile?.email.trim() ?? '';
    final authEmail = user?.email?.trim() ?? '';
    final email = profileEmail.isNotEmpty ? profileEmail : authEmail;

    DateTime? createdAt = _profile?.createdAt;
    if (createdAt == null && user != null) {
      try {
        createdAt = user.metadata.creationTime;
      } catch (_) {
        createdAt = null;
      }
    }

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Profile',
        showBackButton: false,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () async {
              await Navigator.of(context).pushNamed(AppRoutes.settings);
              if (mounted) {
                _loadProfile();
              }
            },
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      drawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.profile,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
      body: SafeArea(
        child: _isLoading
            ? const LoadingIndicator(message: 'Loading your profile...')
            : Align(
                alignment: Alignment.topCenter,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_errorMessage != null) ...[
                          AuthStatusBanner(
                            message: _errorMessage!,
                            isError: true,
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _loadProfile,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Retry'),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: context.semanticColors.heroBackground,
                            borderRadius: AppRadii.xlAll,
                            border: Border.all(
                              color: context.semanticColors.heroBorder,
                            ),
                          ),
                          child: Column(
                            children: [
                              Hero(
                                tag: 'user-profile-avatar',
                                child: CircleAvatar(
                                  radius: 38,
                                  backgroundColor: context
                                      .semanticColors.brandTeal
                                      .withValues(alpha: 0.24),
                                  child: Text(
                                    _avatarInitial(displayName, email),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                displayName.isNotEmpty
                                    ? displayName
                                    : 'Name unavailable',
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  color: context.semanticColors.heroForeground,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 4),
                              SelectableText(
                                email.isNotEmpty
                                    ? email
                                    : 'Email unavailable',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: context.semanticColors.heroMuted,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 20),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  onPressed: () =>
                                      _openEditProfile(displayName),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor:
                                        context.semanticColors.brandTeal,
                                    foregroundColor: Colors.white,
                                  ),
                                  icon:
                                      const Icon(Icons.edit_outlined, size: 18),
                                  label: const Text('Edit Profile'),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Account Information',
                                  style: theme.textTheme.titleLarge,
                                ),
                                const SizedBox(height: 14),
                                _AccountDetailRow(
                                  icon: Icons.calendar_today_outlined,
                                  label: 'Account Created',
                                  value: _formatDate(createdAt),
                                ),
                                const SizedBox(height: 12),
                                _AccountDetailRow(
                                  icon: Icons.badge_outlined,
                                  label: 'User ID',
                                  value: user?.uid ?? 'Unavailable',
                                  selectable: true,
                                ),
                                const SizedBox(height: 12),
                                _AccountDetailRow(
                                  icon: Icons.cloud_done_outlined,
                                  label: 'Profile Sync',
                                  value: _profile != null
                                      ? 'Synced with Firestore'
                                      : 'Using account fallback',
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        CustomButton(
                          label: 'Settings',
                          icon: Icons.settings_outlined,
                          isOutlined: true,
                          onPressed: () async {
                            await Navigator.of(context)
                                .pushNamed(AppRoutes.settings);
                            if (mounted) {
                              _loadProfile();
                            }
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
}

class _AccountDetailRow extends StatelessWidget {
  const _AccountDetailRow({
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
              Text(label, style: theme.textTheme.bodySmall),
              const SizedBox(height: 2),
              selectable
                  ? SelectableText(
                      value,
                      style: theme.textTheme.bodyLarge,
                    )
                  : Text(
                      value,
                      style: theme.textTheme.bodyLarge,
                      overflow: TextOverflow.ellipsis,
                    ),
            ],
          ),
        ),
      ],
    );
  }
}
