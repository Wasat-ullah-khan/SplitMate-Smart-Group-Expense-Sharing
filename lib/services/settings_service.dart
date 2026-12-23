import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/notification_preferences.dart';

/// Persists non-sensitive local app settings (theme mode and notification
/// preference switches) using `SharedPreferences`. Never stores passwords.
class SettingsService {
  SettingsService({SharedPreferences? preferences})
      : _preferences = preferences;

  static const String themeModeKey = 'splitmate_theme_mode';
  static const String expenseNotifKey = 'splitmate_notif_expense';
  static const String settlementNotifKey = 'splitmate_notif_settlement';
  static const String groupNotifKey = 'splitmate_notif_group';

  SharedPreferences? _preferences;

  Future<SharedPreferences> _prefs() async {
    return _preferences ??= await SharedPreferences.getInstance();
  }

  /// Loads the persisted [ThemeMode], defaulting to [ThemeMode.system].
  Future<ThemeMode> loadThemeMode() async {
    final prefs = await _prefs();
    final raw = prefs.getString(themeModeKey);
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  /// Persists the selected [ThemeMode].
  Future<void> saveThemeMode(ThemeMode mode) async {
    final prefs = await _prefs();
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await prefs.setString(themeModeKey, value);
  }

  /// Loads persisted [NotificationPreferences], defaulting all switches to true.
  Future<NotificationPreferences> loadNotificationPreferences() async {
    final prefs = await _prefs();
    return NotificationPreferences(
      expenseActivity: prefs.getBool(expenseNotifKey) ?? true,
      settlementActivity: prefs.getBool(settlementNotifKey) ?? true,
      groupActivity: prefs.getBool(groupNotifKey) ?? true,
    );
  }

  /// Persists all three notification preference switches.
  Future<void> saveNotificationPreferences(
    NotificationPreferences preferences,
  ) async {
    final prefs = await _prefs();
    await Future.wait([
      prefs.setBool(expenseNotifKey, preferences.expenseActivity),
      prefs.setBool(settlementNotifKey, preferences.settlementActivity),
      prefs.setBool(groupNotifKey, preferences.groupActivity),
    ]);
  }

  /// Updates only the provided notification preference switch without
  /// overwriting the others.
  Future<NotificationPreferences> updateNotificationPreference({
    bool? expenseActivity,
    bool? settlementActivity,
    bool? groupActivity,
  }) async {
    final current = await loadNotificationPreferences();
    final updated = current.copyWith(
      expenseActivity: expenseActivity,
      settlementActivity: settlementActivity,
      groupActivity: groupActivity,
    );
    await saveNotificationPreferences(updated);
    return updated;
  }
}
