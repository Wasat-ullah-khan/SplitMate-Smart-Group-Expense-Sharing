import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';
import 'welcome_screen.dart';

/// Listens to Firebase authentication state changes, ensures the authenticated
/// user's Firestore profile exists (recovering legacy Auth-only accounts on
/// login or session restore), and renders either [authenticatedBuilder] when
/// ready or [WelcomeScreen] when signed out.
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.authService,
    this.firestoreService,
    required this.onToggleTheme,
    required this.authenticatedBuilder,
  });

  final AuthService authService;
  final FirestoreService? firestoreService;
  final VoidCallback onToggleTheme;
  final WidgetBuilder authenticatedBuilder;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  String? _syncedUid;
  String? _syncingUid;
  String? _syncError;

  void _ensureSyncedIfNeeded(User user) {
    final service = widget.firestoreService;
    if (service == null) return;

    final uid = user.uid.trim();
    if (uid.isEmpty) return;
    if (_syncedUid == uid || _syncingUid == uid || _syncError != null) {
      return;
    }

    _syncingUid = uid;
    _runSync(user, uid, service);
  }

  Future<void> _runSync(
    User user,
    String uid,
    FirestoreService service,
  ) async {
    try {
      await service.ensureUserProfileExists(user: user);
      if (!mounted) return;
      if (_syncingUid != uid) return;
      setState(() {
        _syncedUid = uid;
        _syncingUid = null;
        _syncError = null;
      });
    } on FirestoreServiceException catch (e) {
      if (!mounted) return;
      if (_syncingUid != uid) return;
      setState(() {
        _syncingUid = null;
        _syncError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      if (_syncingUid != uid) return;
      setState(() {
        _syncingUid = null;
        _syncError =
            'Could not synchronize your user profile. Please try again.';
      });
    }
  }

  void _retrySync(User user) {
    final service = widget.firestoreService;
    if (service == null) return;
    setState(() {
      _syncError = null;
      _syncingUid = null;
      _syncedUid = null;
    });
    _ensureSyncedIfNeeded(user);
  }

  void _resetSyncState() {
    _syncedUid = null;
    _syncingUid = null;
    _syncError = null;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: widget.authService.authStateChanges,
      initialData: widget.authService.currentUser,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Scaffold(
            body: SafeArea(
              child: LoadingIndicator(message: 'Checking authentication...'),
            ),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Unable to verify authentication state. Please restart the app.',
                    style: Theme.of(context).textTheme.bodyLarge,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          );
        }

        final user = snapshot.data;
        if (user == null) {
          _resetSyncState();
          return WelcomeScreen(onToggleTheme: widget.onToggleTheme);
        }

        final service = widget.firestoreService;
        if (service == null) {
          return widget.authenticatedBuilder(context);
        }

        final uid = user.uid.trim();
        if (_syncedUid != uid) {
          if (_syncError != null) {
            return Scaffold(
              body: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AuthStatusBanner(
                                message: _syncError!,
                                isError: true,
                              ),
                              const SizedBox(height: 16),
                              CustomButton(
                                label: 'Retry',
                                icon: Icons.refresh_rounded,
                                onPressed: () => _retrySync(user),
                              ),
                              const SizedBox(height: 12),
                              CustomButton(
                                label: 'Sign Out',
                                icon: Icons.logout_rounded,
                                isOutlined: true,
                                onPressed: () async {
                                  await widget.authService.signOut();
                                },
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

          if (_syncingUid != uid) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _ensureSyncedIfNeeded(user);
              }
            });
          }

          return const Scaffold(
            body: SafeArea(
              child: LoadingIndicator(message: 'Syncing your profile...'),
            ),
          );
        }

        return widget.authenticatedBuilder(context);
      },
    );
  }
}
