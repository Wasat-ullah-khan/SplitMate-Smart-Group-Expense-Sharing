import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../screens/about_screen.dart';
import '../screens/activity_screen.dart';
import '../screens/add_expense_screen.dart';
import '../screens/auth_gate.dart';
import '../screens/change_email_screen.dart';
import '../screens/change_password_screen.dart';
import '../screens/create_group_screen.dart';
import '../screens/currency_converter_screen.dart';
import '../screens/dashboard_screen.dart';
import '../screens/edit_group_screen.dart';
import '../screens/edit_profile_screen.dart';
import '../screens/expense_details_screen.dart';
import '../screens/expense_history_screen.dart';
import '../screens/forgot_password_screen.dart';
import '../screens/group_balances_screen.dart';
import '../screens/group_details_screen.dart';
import '../screens/group_invitations_screen.dart';
import '../screens/join_group_screen.dart';
import '../screens/login_screen.dart';
import '../screens/my_groups_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/placeholder_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/record_settlement_screen.dart';
import '../screens/register_screen.dart';
import '../screens/reports_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/settlement_assistant_screen.dart';
import '../screens/settlement_history_screen.dart';
import '../services/activity_service.dart';
import '../services/auth_service.dart';
import '../services/exchange_rate_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../services/invitation_service.dart';
import '../services/notification_service.dart';
import '../services/settings_service.dart';
import '../services/settlement_service.dart';
import '../theme/theme_controller.dart';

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

/// Route arguments for [RecordSettlementScreen], supporting optional
/// pre-filled values from the Smart Settlement Assistant.
class RecordSettlementArgs {
  const RecordSettlementArgs({
    required this.group,
    this.initialPaidBy,
    this.initialReceivedBy,
    this.initialAmount,
  });

  final Group group;
  final String? initialPaidBy;
  final String? initialReceivedBy;
  final double? initialAmount;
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
  static const String joinGroup = '/join-group';
  static const String activity = '/activity';
  static const String createGroup = '/groups/create';
  static const String groupDetails = '/groups/details';
  static const String groupInvitations = '/groups/invitations';
  static const String editGroup = '/groups/edit';
  static const String expenseHistory = '/groups/expenses';
  static const String addExpense = '/groups/expenses/add';
  static const String expenseDetails = '/groups/expenses/details';
  static const String editExpense = '/groups/expenses/edit';
  static const String groupBalances = '/groups/balances';
  static const String settlementHistory = '/groups/settlements';
  static const String recordSettlement = '/groups/settlements/record';
  static const String settlementAssistant = '/settlement-assistant';
  static const String notifications = '/notifications';
  static const String reports = '/reports';
  static const String currencyConverter = '/currency-converter';
  static const String profile = '/profile';
  static const String editProfile = '/profile/edit';
  static const String settings = '/settings';
  static const String about = '/about';
  static const String changePassword = '/settings/change-password';
  static const String changeEmail = '/settings/change-email';

  /// Builds the route for the requested [RouteSettings].
  static Route<dynamic> onGenerateRoute(
    RouteSettings settings, {
    required AuthService authService,
    required FirestoreService firestoreService,
    required GroupService groupService,
    required ExpenseService expenseService,
    SettlementService? settlementService,
    ActivityService? activityService,
    NotificationService? notificationService,
    InvitationService? invitationService,
    ExchangeRateService? exchangeRateService,
    ThemeController? themeController,
    SettingsService? settingsService,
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
            activityService: activityService,
            notificationService: notificationService,
            invitationService: invitationService,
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
            firestoreService: firestoreService,
            groupService: groupService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == joinGroup) {
      final resolvedInvitations = invitationService ??
          InvitationService(
            firestoreService: firestoreService,
            activityService: activityService,
            notificationService: notificationService,
          );
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => JoinGroupScreen(
            authService: authService,
            firestoreService: firestoreService,
            invitationService: resolvedInvitations,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == activity) {
      final resolvedActivity = activityService ??
          ActivityService(firestoreService: firestoreService);
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => ActivityScreen(
            authService: authService,
            firestoreService: firestoreService,
            groupService: groupService,
            activityService: resolvedActivity,
            hasSettlements: settlementService != null,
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
            authService: authService,
            firestoreService: firestoreService,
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
            activityService: activityService,
            hasSettlements: settlementService != null,
            hasInvitations: true,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == groupInvitations) {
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
      final resolvedInvitations = invitationService ??
          InvitationService(
            firestoreService: firestoreService,
            activityService: activityService,
            notificationService: notificationService,
          );
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => GroupInvitationsScreen(
            group: args,
            authService: authService,
            firestoreService: firestoreService,
            invitationService: resolvedInvitations,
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
            authService: authService,
            firestoreService: firestoreService,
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
            authService: authService,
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
      Group? group;
      String? initialPaidBy;
      String? initialReceivedBy;
      double? initialAmount;
      if (args is RecordSettlementArgs) {
        group = args.group;
        initialPaidBy = args.initialPaidBy;
        initialReceivedBy = args.initialReceivedBy;
        initialAmount = args.initialAmount;
      } else if (args is Group) {
        group = args;
      }
      if (group == null || settlementService == null) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const PlaceholderScreen(
            title: 'Group Not Found',
            icon: Icons.error_outline_rounded,
            subtitle: 'No valid group was specified.',
          ),
        );
      }
      final resolvedGroup = group;
      return MaterialPageRoute<bool?>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => RecordSettlementScreen(
            group: resolvedGroup,
            authService: authService,
            firestoreService: firestoreService,
            expenseService: expenseService,
            settlementService: settlementService,
            initialPaidBy: initialPaidBy,
            initialReceivedBy: initialReceivedBy,
            initialAmount: initialAmount,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == settlementAssistant) {
      final args = settings.arguments;
      final initialGroup = args is Group ? args : null;
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => SettlementAssistantScreen(
            authService: authService,
            firestoreService: firestoreService,
            groupService: groupService,
            expenseService: expenseService,
            settlementService: settlementService,
            initialGroup: initialGroup,
            isChildScreen: initialGroup != null,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == notifications) {
      final resolvedNotifications = notificationService ??
          NotificationService(firestoreService: firestoreService);
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => NotificationsScreen(
            authService: authService,
            firestoreService: firestoreService,
            notificationService: resolvedNotifications,
            groupService: groupService,
            expenseService: expenseService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == reports) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => ReportsScreen(
            authService: authService,
            firestoreService: firestoreService,
            groupService: groupService,
            expenseService: expenseService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == currencyConverter) {
      final service = exchangeRateService ?? ExchangeRateService();
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => CurrencyConverterScreen(
            exchangeRateService: service,
            authService: authService,
            firestoreService: firestoreService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == profile) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => ProfileScreen(
            authService: authService,
            firestoreService: firestoreService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == editProfile) {
      final args = settings.arguments;
      final initialName = args is String ? args : null;
      return MaterialPageRoute<bool>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => EditProfileScreen(
            authService: authService,
            firestoreService: firestoreService,
            initialDisplayName: initialName,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == AppRoutes.settings) {
      final resolvedSettings = settingsService ?? SettingsService();
      final resolvedTheme =
          themeController ?? ThemeController(ThemeMode.system, resolvedSettings);
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => SettingsScreen(
            authService: authService,
            firestoreService: firestoreService,
            themeController: resolvedTheme,
            settingsService: resolvedSettings,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == about) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => AboutScreen(
            authService: authService,
            firestoreService: firestoreService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == changePassword) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => ChangePasswordScreen(
            authService: authService,
            firestoreService: firestoreService,
            onToggleTheme: onToggleTheme,
          ),
        ),
      );
    }

    if (settings.name == changeEmail) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AuthGate(
          authService: authService,
          firestoreService: firestoreService,
          onToggleTheme: onToggleTheme,
          authenticatedBuilder: (_) => ChangeEmailScreen(
            authService: authService,
            firestoreService: firestoreService,
            onToggleTheme: onToggleTheme,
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
