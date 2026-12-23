import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../screens/add_expense_screen.dart';
import '../screens/auth_gate.dart';
import '../screens/create_group_screen.dart';
import '../screens/dashboard_screen.dart';
import '../screens/edit_group_screen.dart';
import '../screens/expense_details_screen.dart';
import '../screens/expense_history_screen.dart';
import '../screens/forgot_password_screen.dart';
import '../screens/group_balances_screen.dart';
import '../screens/group_details_screen.dart';
import '../screens/login_screen.dart';
import '../screens/my_groups_screen.dart';
import '../screens/placeholder_screen.dart';
import '../screens/record_settlement_screen.dart';
import '../screens/register_screen.dart';
import '../screens/settlement_history_screen.dart';
import '../services/auth_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../services/settlement_service.dart';

/// Route arguments for [AddExpenseScreen] (used for both add and edit modes).
class AddExpenseArgs {
  const AddExpenseArgs({
    required this.group,
    this.existingExpense,
  });

  final Group group;
  final Expense? existingExpense;
}

/// Route arguments for [ExpenseDetailsScreen].
class ExpenseDetailsArgs {
  const ExpenseDetailsArgs({
    required this.group,
    required this.expenseId,
    this.initialExpense,
  });

  final Group group;
  final String expenseId;
  final Expense? initialExpense;
}

/// Centralized named route definitions and route generator for SplitMate.
class AppRoutes {
  AppRoutes._();

  static const String welcome = '/';
  static const String login = '/login';
  static const String register = '/register';
  static const String forgotPassword = '/forgot-password';
  static const String dashboard = '/dashboard';
  static const String groups = '/groups';
  static const String createGroup = '/groups/create';
  static const String groupDetails = '/groups/details';
  static const String editGroup = '/groups/edit';
  static const String expenseHistory = '/groups/expenses';
  static const String addExpense = '/groups/expenses/add';
  static const String expenseDetails = '/groups/expenses/details';
  static const String editExpense = '/groups/expenses/edit';
  static const String groupBalances = '/groups/balances';
  static const String settlementHistory = '/groups/settlements';
  static const String recordSettlement = '/groups/settlements/record';
  static const String expenses = '/expenses';
  static const String settlements = '/settlements';
  static const String reports = '/reports';
  static const String profile = '/profile';
  static const String settings = '/settings';

  static final Map<String, ({String title, IconData icon})>
      _protectedPlaceholders = {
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
    required FirestoreService firestoreService,
    required GroupService groupService,
    required ExpenseService expenseService,
    SettlementService? settlementService,
    required VoidCallback onToggleTheme,
  }) {
    if (settings.name == welcome || settings.name == dashboard) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => DashboardScreen(
            authService: authService,
            firestoreService: firestoreService,
            groupService: groupService,
            expenseService: expenseService,
            settlementService: settlementService,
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
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
        ),
      );
    }

    if (settings.name == register) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => RegisterScreen(
          authService: authService,
          firestoreService: firestoreService,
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

    if (settings.name == groups) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => MyGroupsScreen(
            authService: authService,
            groupService: groupService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == createGroup) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => CreateGroupScreen(
            groupService: groupService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == groupDetails) {
      final args = settings.arguments;
      final group = args is Group ? args : null;
      final groupId = args is Group ? args.id : (args is String ? args : '');
      if (groupId.trim().isEmpty) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const PlaceholderScreen(
            title: 'Group Not Found',
            icon: Icons.error_outline_rounded,
            subtitle: 'No valid group was specified.',
          ),
        );
      }
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => GroupDetailsScreen(
            groupId: groupId,
            initialGroup: group,
            authService: authService,
            firestoreService: firestoreService,
            groupService: groupService,
            expenseService: expenseService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == editGroup) {
      final args = settings.arguments;
      final group = args is Group ? args : null;
      final groupId = args is Group ? args.id : (args is String ? args : '');
      if (groupId.trim().isEmpty) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const PlaceholderScreen(
            title: 'Group Not Found',
            icon: Icons.error_outline_rounded,
            subtitle: 'No valid group was specified.',
          ),
        );
      }
      return MaterialPageRoute<bool>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => EditGroupScreen(
            groupId: groupId,
            initialGroup: group,
            groupService: groupService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == expenseHistory) {
      final args = settings.arguments;
      if (args is! Group) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const PlaceholderScreen(
            title: 'Group Not Found',
            icon: Icons.error_outline_rounded,
            subtitle: 'No valid group was specified.',
          ),
        );
      }
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => ExpenseHistoryScreen(
            group: args,
            firestoreService: firestoreService,
            expenseService: expenseService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == addExpense || settings.name == editExpense) {
      final args = settings.arguments;
      final parsedArgs = args is AddExpenseArgs
          ? args
          : (args is Group ? AddExpenseArgs(group: args) : null);
      if (parsedArgs == null) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const PlaceholderScreen(
            title: 'Group Not Found',
            icon: Icons.error_outline_rounded,
            subtitle: 'No valid group was specified.',
          ),
        );
      }
      return MaterialPageRoute<Expense?>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => AddExpenseScreen(
            group: parsedArgs.group,
            existingExpense: parsedArgs.existingExpense,
            authService: authService,
            firestoreService: firestoreService,
            expenseService: expenseService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == expenseDetails) {
      final args = settings.arguments;
      if (args is! ExpenseDetailsArgs || args.expenseId.trim().isEmpty) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const PlaceholderScreen(
            title: 'Expense Not Found',
            icon: Icons.error_outline_rounded,
            subtitle: 'No valid expense was specified.',
          ),
        );
      }
      return MaterialPageRoute<bool?>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => ExpenseDetailsScreen(
            group: args.group,
            expenseId: args.expenseId,
            initialExpense: args.initialExpense,
            authService: authService,
            firestoreService: firestoreService,
            expenseService: expenseService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == groupBalances) {
      final args = settings.arguments;
      final group = args is Group ? args : null;
      final groupId = args is Group ? args.id : (args is String ? args : '');
      if (groupId.trim().isEmpty) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const PlaceholderScreen(
            title: 'Group Not Found',
            icon: Icons.error_outline_rounded,
            subtitle: 'No valid group was specified.',
          ),
        );
      }
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => GroupBalancesScreen(
            groupId: groupId,
            initialGroup: group,
            authService: authService,
            firestoreService: firestoreService,
            groupService: groupService,
            expenseService: expenseService,
            settlementService: settlementService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == settlementHistory) {
      final args = settings.arguments;
      if (args is! Group || settlementService == null) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const PlaceholderScreen(
            title: 'Group Not Found',
            icon: Icons.error_outline_rounded,
            subtitle: 'No valid group was specified.',
          ),
        );
      }
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => SettlementHistoryScreen(
            group: args,
            authService: authService,
            firestoreService: firestoreService,
            settlementService: settlementService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == recordSettlement) {
      final args = settings.arguments;
      if (args is! Group || settlementService == null) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const PlaceholderScreen(
            title: 'Group Not Found',
            icon: Icons.error_outline_rounded,
            subtitle: 'No valid group was specified.',
          ),
        );
      }
      return MaterialPageRoute<bool?>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => RecordSettlementScreen(
            group: args,
            authService: authService,
            firestoreService: firestoreService,
            expenseService: expenseService,
            settlementService: settlementService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    final placeholder = _protectedPlaceholders[settings.name];
    if (placeholder != null) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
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
