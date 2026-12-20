import 'package:flutter/material.dart';

import 'navigation/app_routes.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';

/// Root widget configuring theming and named route navigation for SplitMate.
class SplitMateApp extends StatefulWidget {
  const SplitMateApp({
    super.key,
    this.themeController,
  });

  final ThemeController? themeController;

  @override
  State<SplitMateApp> createState() => _SplitMateAppState();
}

class _SplitMateAppState extends State<SplitMateApp> {
  late final ThemeController _themeController;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.themeController == null;
    _themeController = widget.themeController ?? ThemeController();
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
