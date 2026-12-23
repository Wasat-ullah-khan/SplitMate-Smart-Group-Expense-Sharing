import 'package:flutter/material.dart';

import 'navigation/app_routes.dart';
import 'services/auth_service.dart';
import 'services/expense_service.dart';
import 'services/firestore_service.dart';
import 'services/group_service.dart';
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
  });

  final ThemeController? themeController;
  final AuthService? authService;
  final FirestoreService? firestoreService;
  final GroupService? groupService;
  final ExpenseService? expenseService;
  final SettlementService? settlementService;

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

  @override
  void initState() {
    super.initState();
    _ownsController = widget.themeController == null;
    _themeController = widget.themeController ?? ThemeController();
    _authService = widget.authService ?? AuthService();
    _firestoreService = widget.firestoreService ?? FirestoreService();
    _groupService = widget.groupService ??
        GroupService(firestoreService: _firestoreService);
    _expenseService = widget.expenseService ??
        ExpenseService(groupService: _groupService);
    _settlementService = widget.settlementService ??
        SettlementService(groupService: _groupService);
  }

  @override
  void dispose() {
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
        return MaterialApp(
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
        );
      },
    );
  }
}
