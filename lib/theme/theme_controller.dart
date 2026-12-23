import 'dart:async';

import 'package:flutter/material.dart';

import '../services/settings_service.dart';

/// Manages the active [ThemeMode] across the application with optional local
/// persistence via [SettingsService].
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController([super.value = ThemeMode.system, this._settingsService]);

  final SettingsService? _settingsService;

  /// Restores the saved [ThemeMode] from local storage when available.
  Future<void> loadSavedTheme() async {
    final service = _settingsService;
    if (service == null) return;
    final saved = await service.loadThemeMode();
    if (value != saved) {
      value = saved;
    }
  }

  /// Switches between light and dark modes based on the current brightness.
  void toggleTheme(Brightness currentBrightness) {
    final next = currentBrightness == Brightness.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    value = next;
    _persist(next);
  }

  /// Updates the theme mode explicitly and persists the choice locally.
  void setThemeMode(ThemeMode mode) {
    if (value != mode) {
      value = mode;
    }
    _persist(mode);
  }

  void _persist(ThemeMode mode) {
    final service = _settingsService;
    if (service == null) return;
    unawaited(service.saveThemeMode(mode).catchError((_) {}));
  }
}
