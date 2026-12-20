import 'package:flutter/material.dart';

/// Manages the active [ThemeMode] across the application.
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController([super.value = ThemeMode.system]);

  /// Switches between light and dark modes based on the current brightness.
  void toggleTheme(Brightness currentBrightness) {
    value = currentBrightness == Brightness.dark
        ? ThemeMode.light
        : ThemeMode.dark;
  }

  /// Updates the theme mode explicitly.
  void setThemeMode(ThemeMode mode) {
    if (value != mode) {
      value = mode;
    }
  }
}
