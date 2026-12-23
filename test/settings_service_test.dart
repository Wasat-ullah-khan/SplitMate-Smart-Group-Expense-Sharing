import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitmate/models/notification_preferences.dart';
import 'package:splitmate/services/settings_service.dart';
import 'package:splitmate/theme/theme_controller.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SettingsService theme persistence', () {
    test('defaults to ThemeMode.system and persists light, dark, and system', () async {
      final service = SettingsService();
      expect(await service.loadThemeMode(), ThemeMode.system);

      await service.saveThemeMode(ThemeMode.dark);
      expect(await service.loadThemeMode(), ThemeMode.dark);

      await service.saveThemeMode(ThemeMode.light);
      expect(await service.loadThemeMode(), ThemeMode.light);

      await service.saveThemeMode(ThemeMode.system);
      expect(await service.loadThemeMode(), ThemeMode.system);
    });

    test('ThemeController persists changes and restores across restart', () async {
      final service = SettingsService();
      final controller1 = ThemeController(ThemeMode.system, service);
      controller1.setThemeMode(ThemeMode.dark);
      await Future<void>.delayed(Duration.zero);

      // Simulate app restart with a fresh controller instance
      final controller2 = ThemeController(ThemeMode.system, service);
      await controller2.loadSavedTheme();
      expect(controller2.value, ThemeMode.dark);

      controller2.toggleTheme(Brightness.dark);
      await Future<void>.delayed(Duration.zero);
      expect(controller2.value, ThemeMode.light);

      final controller3 = ThemeController(ThemeMode.system, service);
      await controller3.loadSavedTheme();
      expect(controller3.value, ThemeMode.light);
    });
  });

  group('SettingsService notification preferences', () {
    test('defaults all notification switches to true', () async {
      final service = SettingsService();
      final prefs = await service.loadNotificationPreferences();
      expect(prefs, const NotificationPreferences());
      expect(prefs.expenseActivity, isTrue);
      expect(prefs.settlementActivity, isTrue);
      expect(prefs.groupActivity, isTrue);
    });

    test('updating one preference preserves the others and persists across restart', () async {
      final service = SettingsService();
      await service.updateNotificationPreference(expenseActivity: false);
      var prefs = await service.loadNotificationPreferences();
      expect(prefs.expenseActivity, isFalse);
      expect(prefs.settlementActivity, isTrue);
      expect(prefs.groupActivity, isTrue);

      await service.updateNotificationPreference(groupActivity: false);
      // Fresh service instance simulates app restart
      final restartedService = SettingsService();
      prefs = await restartedService.loadNotificationPreferences();
      expect(prefs.expenseActivity, isFalse);
      expect(prefs.settlementActivity, isTrue);
      expect(prefs.groupActivity, isFalse);
    });
  });
}
