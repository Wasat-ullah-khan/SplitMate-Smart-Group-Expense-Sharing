import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/theme/theme_controller.dart';

void main() {
  testWidgets('Welcome screen displays app branding and action buttons',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SplitMateApp());

    expect(find.text('SplitMate'), findsOneWidget);
    expect(find.text('Smart Group Expense Sharing'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
  });

  testWidgets('Welcome screen buttons navigate to placeholder screens',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SplitMateApp());

    final loginButton = find.text('Login');
    await tester.ensureVisible(loginButton);
    await tester.pumpAndSettle();
    await tester.tap(loginButton);
    await tester.pumpAndSettle();
    expect(find.text('Login'), findsWidgets);
    expect(
      find.text('This screen is prepared for a future development phase.'),
      findsOneWidget,
    );

    await tester.pageBack();
    await tester.pumpAndSettle();

    final createAccountButton = find.text('Create Account');
    await tester.ensureVisible(createAccountButton);
    await tester.pumpAndSettle();
    await tester.tap(createAccountButton);
    await tester.pumpAndSettle();
    expect(find.text('Create Account'), findsWidgets);
  });

  testWidgets('Theme toggle switches between light and dark modes',
      (WidgetTester tester) async {
    final controller = ThemeController(ThemeMode.light);
    addTearDown(controller.dispose);

    await tester.pumpWidget(SplitMateApp(themeController: controller));
    expect(controller.value, ThemeMode.light);

    await tester.tap(find.byIcon(Icons.dark_mode_outlined));
    await tester.pumpAndSettle();
    expect(controller.value, ThemeMode.dark);

    await tester.tap(find.byIcon(Icons.light_mode_outlined));
    await tester.pumpAndSettle();
    expect(controller.value, ThemeMode.light);
  });
}
