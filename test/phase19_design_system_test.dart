import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/theme/app_colors.dart';
import 'package:splitmate/theme/app_radii.dart';
import 'package:splitmate/theme/app_semantic_colors.dart';
import 'package:splitmate/theme/app_spacing.dart';
import 'package:splitmate/theme/app_theme.dart';
import 'package:splitmate/widgets/design_system_widgets.dart';
import 'package:splitmate/widgets/splitmate_logo.dart';

void main() {
  test('AppTheme configures brand fintech tokens for light and dark themes', () {
    final light = AppTheme.lightTheme;
    final dark = AppTheme.darkTheme;

    expect(light.colorScheme.primary, AppColors.brandNavy);
    expect(light.colorScheme.secondary, AppColors.brandTeal);
    expect(light.colorScheme.tertiary, AppColors.brandGold);
    expect(light.scaffoldBackgroundColor, AppColors.backgroundLight);
    expect(light.extension<AppSemanticColors>(), isNotNull);

    expect(dark.colorScheme.primary, AppColors.brandTealDark);
    expect(dark.scaffoldBackgroundColor, AppColors.backgroundDark);
    expect(dark.extension<AppSemanticColors>(), isNotNull);

    expect(AppSpacing.lg, 16);
    expect(AppRadii.lg, 16);
  });

  testWidgets('SplitMateLogo renders symbol, wordmark, and stacked variants', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(
          body: Column(
            children: [
              SplitMateLogo(size: 40),
              SplitMateLogo(size: 36, showWordmark: true),
              SplitMateLogo(
                size: 64,
                showWordmark: true,
                stacked: true,
                subtitle: 'Smart Group Expense Sharing',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SplitMateLogo), findsNWidgets(3));
    expect(find.text('Smart Group Expense Sharing'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Shared design system widgets render cleanly in light and dark mode', (
    tester,
  ) async {
    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  AppSectionHeader(
                    title: 'Recent Activity',
                    icon: Icons.history_rounded,
                    count: 3,
                    actionLabel: 'View All',
                    onAction: () {},
                  ),
                  const AppStatusBadge(
                    label: 'Approved',
                    color: AppColors.successLight,
                    icon: Icons.check_circle_outline_rounded,
                  ),
                  const AppAvatar(initials: 'AK'),
                  const AppEmptyState(
                    icon: Icons.group_outlined,
                    title: 'No Groups',
                    message: 'Create a group to get started.',
                  ),
                  AppErrorState(
                    message: 'Could not load data.',
                    onRetry: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Recent Activity'), findsOneWidget);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('AK'), findsOneWidget);
      expect(find.text('No Groups'), findsOneWidget);
      expect(find.text('Could not load data.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
