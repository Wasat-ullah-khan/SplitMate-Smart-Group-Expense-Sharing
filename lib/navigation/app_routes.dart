import 'package:flutter/material.dart';

import '../screens/placeholder_screen.dart';
import '../screens/welcome_screen.dart';

/// Centralized named route definitions and route generator for SplitMate.
class AppRoutes {
  AppRoutes._();

  static const String welcome = '/';
  static const String login = '/login';
  static const String register = '/register';
  static const String dashboard = '/dashboard';
  static const String groups = '/groups';
  static const String expenses = '/expenses';
  static const String settlements = '/settlements';
  static const String reports = '/reports';
  static const String profile = '/profile';
  static const String settings = '/settings';

  static final Map<String, ({String title, IconData icon})> _placeholders = {
    login: (title: 'Login', icon: Icons.login_rounded),
    register: (title: 'Create Account', icon: Icons.person_add_alt_1_rounded),
    dashboard: (title: 'Dashboard', icon: Icons.dashboard_outlined),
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
    required VoidCallback onToggleTheme,
  }) {
    if (settings.name == welcome) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => WelcomeScreen(onToggleTheme: onToggleTheme),
      );
    }

    final placeholder = _placeholders[settings.name];
    if (placeholder != null) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => PlaceholderScreen(
          title: placeholder.title,
          icon: placeholder.icon,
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
