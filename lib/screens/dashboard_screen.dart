import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Authenticated dashboard loading the signed-in user's Firestore profile.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    required this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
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

  @override
  void initState() {
    super.initState();
    _loadUserProfile();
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final user = widget.authService.currentUser;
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

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Dashboard',
        showBackButton: false,
        onToggleTheme: widget.onToggleTheme,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.dashboard_outlined,
                            size: 40,
                            color: colorScheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Dashboard',
                        style: theme.textTheme.headlineMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      if (_isLoadingProfile) ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: LoadingIndicator(
                            message: 'Loading your profile...',
                          ),
                        ),
                      ] else ...[
                        if (displayName != null && displayName.isNotEmpty) ...[
                          Text(
                            'Welcome, $displayName',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colorScheme.primary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                        ],
                        if (email != null && email.isNotEmpty) ...[
                          Text(
                            email,
                            style: theme.textTheme.bodyMedium,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (_profileErrorMessage != null) ...[
                          AuthStatusBanner(
                            message: _profileErrorMessage!,
                            isError: true,
                          ),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: _loadUserProfile,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry Loading Profile'),
                          ),
                          const SizedBox(height: 8),
                        ] else if (_profile == null) ...[
                          Text(
                            'Profile details are not synced yet. Showing your account information.',
                            style: theme.textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                      Text(
                        'This screen is prepared for a future development phase.',
                        style: theme.textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 16),
                        AuthStatusBanner(
                          message: _errorMessage!,
                          isError: true,
                        ),
                      ],
                      const SizedBox(height: 24),
                      CustomButton(
                        label: 'My Groups',
                        icon: Icons.group_outlined,
                        onPressed: () {
                          Navigator.of(context).pushNamed(AppRoutes.groups);
                        },
                      ),
                      const SizedBox(height: 12),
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
        ),
      ),
    );
  }
}
