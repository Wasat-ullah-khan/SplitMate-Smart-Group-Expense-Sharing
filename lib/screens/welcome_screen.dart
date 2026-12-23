import 'package:flutter/material.dart';

import '../navigation/app_routes.dart';
import '../theme/app_radii.dart';
import '../theme/app_semantic_colors.dart';
import '../theme/app_spacing.dart';
import '../widgets/custom_button.dart';
import '../widgets/splitmate_logo.dart';

/// Initial welcome screen introducing SplitMate and offering auth entry points.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({
    super.key,
    required this.onToggleTheme,
  });

  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 32,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            tooltip: isDark
                                ? 'Switch to light mode'
                                : 'Switch to dark mode',
                            onPressed: onToggleTheme,
                            icon: Icon(
                              isDark
                                  ? Icons.light_mode_outlined
                                  : Icons.dark_mode_outlined,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Column(
                          children: [
                            const SplitMateLogo(
                              size: 76,
                              showWordmark: true,
                              stacked: true,
                              subtitle: 'Smart Group Expense Sharing',
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              'Keep shared trips, roommate bills, and group outings organized without awkward math.',
                              style: theme.textTheme.bodyMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppSpacing.xxl),
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.xl),
                                child: Column(
                                  children: const [
                                    _FeatureRow(
                                      icon: Icons.group_outlined,
                                      title: 'Organize shared groups',
                                      subtitle:
                                          'Keep trips, households, and events separate.',
                                    ),
                                    SizedBox(height: AppSpacing.lg),
                                    _FeatureRow(
                                      icon: Icons.receipt_long_outlined,
                                      title: 'Track every expense',
                                      subtitle:
                                          'Record who paid and how costs are shared.',
                                    ),
                                    SizedBox(height: AppSpacing.lg),
                                    _FeatureRow(
                                      icon: Icons.handshake_outlined,
                                      title: 'Settle up clearly',
                                      subtitle:
                                          'See simple balances and record settlements.',
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 32),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CustomButton(
                              label: 'Login',
                              icon: Icons.login_rounded,
                              onPressed: () {
                                Navigator.pushNamed(context, AppRoutes.login);
                              },
                            ),
                            const SizedBox(height: 12),
                            CustomButton(
                              label: 'Create Account',
                              isOutlined: true,
                              icon: Icons.person_add_alt_1_rounded,
                              onPressed: () {
                                Navigator.pushNamed(
                                  context,
                                  AppRoutes.register,
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: context.semanticColors.brandTeal.withValues(alpha: 0.11),
            borderRadius: AppRadii.mdAll,
          ),
          child: Icon(
            icon,
            size: 20,
            color: context.semanticColors.brandTeal,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(subtitle, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}
