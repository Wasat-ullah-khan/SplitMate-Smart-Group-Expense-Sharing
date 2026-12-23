import 'package:flutter/material.dart';

import 'navigation/app_routes.dart';
import 'services/activity_service.dart';
import 'services/auth_service.dart';
import 'services/exchange_rate_service.dart';
import 'services/expense_service.dart';
import 'services/firestore_service.dart';
import 'services/group_service.dart';
import 'services/invitation_service.dart';
import 'services/notification_service.dart';
import 'services/settings_service.dart';
import 'services/settlement_service.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';

/// Root widget configuring theming and named route navigation for SplitMate.
class SplitMateApp extends StatefulWidget {
  const SplitMateApp({
    super.key,
    this.themeController,
    this.authService,
    this.firestoreService,
    this.groupService,
    this.expenseService,
    this.settlementService,
    this.activityService,
    this.notificationService,
    this.invitationService,
    this.exchangeRateService,
    this.settingsService,
  });

  final ThemeController? themeController;
  final AuthService? authService;
  final FirestoreService? firestoreService;
  final GroupService? groupService;
  final ExpenseService? expenseService;
  final SettlementService? settlementService;
  final ActivityService? activityService;
  final NotificationService? notificationService;
  final InvitationService? invitationService;
  final ExchangeRateService? exchangeRateService;
  final SettingsService? settingsService;

  @override
  State<SplitMateApp> createState() => _SplitMateAppState();
}

class _SplitMateAppState extends State<SplitMateApp> {
  late final ThemeController _themeController;
  late final bool _ownsController;
  late final AuthService _authService;
  late final FirestoreService _firestoreService;
  late final GroupService _groupService;
  late final ExpenseService _expenseService;
  late final SettlementService _settlementService;
  late final ActivityService _activityService;
  late final NotificationService? _notificationService;
  late final InvitationService? _invitationService;
  late final ExchangeRateService _exchangeRateService;
  late final bool _ownsExchangeRateService;
  late final SettingsService _settingsService;

  @override
  void initState() {
    super.initState();
    _settingsService = widget.settingsService ?? SettingsService();
    _ownsController = widget.themeController == null;
    _themeController = widget.themeController ??
        ThemeController(ThemeMode.system, _settingsService);
    _authService = widget.authService ?? AuthService();
    _firestoreService = widget.firestoreService ?? FirestoreService();
    _activityService = widget.activityService ??
        ActivityService(firestoreService: _firestoreService);
    final usesRealFirebase =
        widget.authService == null && widget.firestoreService == null;
    _notificationService = widget.notificationService ??
        (usesRealFirebase
            ? NotificationService(firestoreService: _firestoreService)
            : null);
    _invitationService = widget.invitationService ??
        (usesRealFirebase
            ? InvitationService(
                firestoreService: _firestoreService,
                activityService: _activityService,
                notificationService: _notificationService,
              )
            : null);
    _groupService = widget.groupService ??
        GroupService(
          firestoreService: _firestoreService,
          activityService: _activityService,
          notificationService: _notificationService,
        );
    _expenseService = widget.expenseService ??
        ExpenseService(
          groupService: _groupService,
          activityService: _activityService,
          notificationService: _notificationService,
        );
    _settlementService = widget.settlementService ??
        SettlementService(
          groupService: _groupService,
          activityService: _activityService,
          notificationService: _notificationService,
        );
    _ownsExchangeRateService = widget.exchangeRateService == null;
    _exchangeRateService =
        widget.exchangeRateService ?? ExchangeRateService();
  }

  @override
  void dispose() {
    if (_ownsExchangeRateService) {
      _exchangeRateService.dispose();
    }
    if (_ownsController) {
      _themeController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeController,
      builder: (context, themeMode, _) {
        return NotificationServiceScope(
          service: _notificationService,
          child: MaterialApp(
            title: 'SplitMate',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeMode,
            initialRoute: AppRoutes.welcome,
            onGenerateRoute: (settings) {
              return AppRoutes.onGenerateRoute(
                settings,
                authService: _authService,
                firestoreService: _firestoreService,
                groupService: _groupService,
                expenseService: _expenseService,
                settlementService: _settlementService,
                activityService: _activityService,
                notificationService: _notificationService,
                invitationService: _invitationService,
                exchangeRateService: _exchangeRateService,
                themeController: _themeController,
                settingsService: _settingsService,
                onToggleTheme: () {
                  final brightness = switch (_themeController.value) {
                    ThemeMode.dark => Brightness.dark,
                    ThemeMode.light => Brightness.light,
                    ThemeMode.system =>
                      MediaQuery.platformBrightnessOf(context),
                  };
                  _themeController.toggleTheme(brightness);
                },
              );
            },
          ),
        );
      },
    );
  }
}
