import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/loading_indicator.dart';
import 'welcome_screen.dart';

/// Listens to Firebase authentication state changes and renders either
/// [authenticatedBuilder] when signed in or [WelcomeScreen] when signed out.
class AuthGate extends StatelessWidget {
  const AuthGate({
    super.key,
    required this.authService,
    required this.onToggleTheme,
    required this.authenticatedBuilder,
  });

  final AuthService authService;
  final VoidCallback onToggleTheme;
  final WidgetBuilder authenticatedBuilder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: authService.authStateChanges,
      initialData: authService.currentUser,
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

        if (snapshot.data != null) {
          return authenticatedBuilder(context);
        }

        return WelcomeScreen(onToggleTheme: onToggleTheme);
      },
    );
  }
}
