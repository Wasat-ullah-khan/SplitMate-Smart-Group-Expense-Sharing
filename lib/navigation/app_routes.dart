import 'package:flutter/material.dart';

import '../screens/auth_gate.dart';
import '../screens/dashboard_screen.dart';
import '../screens/forgot_password_screen.dart';
import '../screens/login_screen.dart';
import '../screens/placeholder_screen.dart';
import '../screens/register_screen.dart';
import '../services/auth_service.dart';

/// Centralized named route definitions and route generator for SplitMate.
class AppRoutes {
  AppRoutes._();

  static const String welcome = '/';
  static const String login = '/login';
  static const String register = '/register';
  static const String forgotPassword = '/forgot-password';
  static const String dashboard = '/dashboard';
  static const String groups = '/groups';
  static const String expenses = '/expenses';
  static const String settlements = '/settlements';
  static const String reports = '/reports';
  static const String profile = '/profile';
  static const String settings = '/settings';

  static final Map<String, ({String title, IconData icon})>
      _protectedPlaceholders = {
    groups: (title: 'Groups', icon: Icons.group_outlined),
    expenses: (title: 'Expenses', icon: Icons.receipt_long_outlined),
    settlements: (title: 'Settlements', icon: Icons.handshake_outlined),
    reports: (title: 'Reports', icon: Icons.bar_chart_rounded),
    profile: (title: 'Profile', icon: Icons.person_outline_rounded),
    settings: (title: 'Settings', icon: Icons.settings_outlined),
  };

  /// Builds the route for the requested [RouteSettings].
  static Route<dynamic> onGenerateRoute(
    RouteSettings settings, {
    required AuthService authService,
    required VoidCallback onToggleTheme,
  }) {
    if (settings.name == welcome || settings.name == dashboard) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => DashboardScreen(
            authService: authService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == login) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => LoginScreen(
          authService: authService,
          onToggleTheme: onToggleTheme,
        ),
      );
    }

    if (settings.name == register) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => RegisterScreen(
          authService: authService,
          onToggleTheme: onToggleTheme,
        ),
      );
    }

    if (settings.name == forgotPassword) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => ForgotPasswordScreen(
          authService: authService,
          onToggleTheme: onToggleTheme,
        ),
      );
    }

    final placeholder = _protectedPlaceholders[settings.name];
    if (placeholder != null) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => PlaceholderScreen(
            title: placeholder.title,
            icon: placeholder.icon,
          ),
        ),
      );
    }

    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => const PlaceholderScreen(
        title: 'Page Not Found',
        icon: Icons.error_outline_rounded,
        subtitle: 'The requested route does not exist.',
      ),
    );
  }
}
