import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../theme/app_radii.dart';
import '../theme/app_semantic_colors.dart';
import '../utils/app_info.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/splitmate_logo.dart';

/// Displays application metadata and summary information for SplitMate.
class AboutScreen extends StatelessWidget {
  const AboutScreen({
    super.key,
    required this.authService,
    this.firestoreService,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService? firestoreService;
  final VoidCallback? onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: CommonAppBar(
        title: 'About SplitMate',
        showBackButton: false,
        showDrawerButton: true,
        onToggleTheme: onToggleTheme,
      ),
      drawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.about,
        authService: authService,
        firestoreService: firestoreService,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          const SplitMateLogo(
                            size: 64,
                            showWordmark: true,
                            stacked: true,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            AppInfo.appType,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: context.semanticColors.brandTeal,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            AppInfo.description,
                            style: theme.textTheme.bodyMedium,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: context.semanticColors.brandTeal
                                  .withValues(alpha: 0.12),
                              borderRadius: AppRadii.pillAll,
                            ),
                            child: Text(
                              AppInfo.versionLabel,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: context.semanticColors.brandTeal,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Core Capabilities',
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          const _FeatureItem(
                            icon: Icons.group_outlined,
                            text: 'Shared groups and member management',
                          ),
                          const SizedBox(height: 10),
                          const _FeatureItem(
                            icon: Icons.receipt_long_outlined,
                            text: 'Equal and custom expense splitting',
                          ),
                          const SizedBox(height: 10),
                          const _FeatureItem(
                            icon: Icons.account_balance_wallet_outlined,
                            text: 'Real-time balances and simplified debts',
                          ),
                          const SizedBox(height: 10),
                          const _FeatureItem(
                            icon: Icons.handshake_outlined,
                            text: 'Direct admin settlements and member requests',
                          ),
                          const SizedBox(height: 10),
                          const _FeatureItem(
                            icon: Icons.bar_chart_rounded,
                            text: 'Period reports and currency conversion',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureItem extends StatelessWidget {
  const _FeatureItem({
    required this.icon,
    required this.text,
  });

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: theme.textTheme.bodyLarge),
        ),
      ],
    );
  }
}
