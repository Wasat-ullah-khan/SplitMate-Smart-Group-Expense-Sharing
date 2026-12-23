import 'package:flutter/material.dart';

import '../navigation/app_routes.dart';

/// Reusable Material 3 app bar providing role-aware mobile navigation:
/// - **Top-level screens** (`showBackButton: false`, `showDrawerButton: true`):
///   `[ Menu ] [ Screen Title ]` with no Back arrow.
/// - **Child screens** (`showBackButton: true`, `showDrawerButton: true`):
///   `[ Back ] [ Screen Title ]                 [ Menu ]`.
/// - **Focused/unauthenticated screens** (`showDrawerButton: false`):
///   standard Back arrow when `showBackButton` is true.
class CommonAppBar extends StatelessWidget implements PreferredSizeWidget {
  const CommonAppBar({
    super.key,
    required this.title,
    this.actions,
    this.showBackButton = true,
    this.showDrawerButton = false,
    this.isRootScreen = false,
    this.onBackPressed,
    this.onToggleTheme,
  });

  final String title;
  final List<Widget>? actions;
  final bool showBackButton;
  final bool showDrawerButton;
  final bool isRootScreen;
  final VoidCallback? onBackPressed;
  final VoidCallback? onToggleTheme;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  void _handleBack(BuildContext context) {
    if (onBackPressed != null) {
      onBackPressed!();
      return;
    }

    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.maybePop();
    } else if (!isRootScreen) {
      navigator.pushReplacementNamed(AppRoutes.dashboard);
    }
    // On the root Dashboard screen, Back is intentionally a safe no-op.
  }

  void _openNavigationDrawer(
    BuildContext context, {
    required bool preferEndDrawer,
  }) {
    final scaffold = Scaffold.of(context);
    if (preferEndDrawer) {
      if (scaffold.hasEndDrawer) {
        scaffold.openEndDrawer();
      } else if (scaffold.hasDrawer) {
        scaffold.openDrawer();
      }
    } else {
      if (scaffold.hasDrawer) {
        scaffold.openDrawer();
      } else if (scaffold.hasEndDrawer) {
        scaffold.openEndDrawer();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget? leading;
    if (showBackButton) {
      leading = IconButton(
        tooltip: 'Back',
        onPressed: () => _handleBack(context),
        icon: const Icon(Icons.arrow_back_rounded),
      );
    } else if (showDrawerButton) {
      leading = Builder(
        builder: (context) => IconButton(
          tooltip: 'Open navigation menu',
          onPressed: () => _openNavigationDrawer(
            context,
            preferEndDrawer: false,
          ),
          icon: const Icon(Icons.menu_rounded),
        ),
      );
    }

    return AppBar(
      automaticallyImplyLeading: false,
      centerTitle: false,
      leading: leading,
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        if (onToggleTheme != null)
          IconButton(
            tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
            onPressed: onToggleTheme,
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
          ),
        ...?actions,
        if (showBackButton && showDrawerButton)
          Builder(
            builder: (context) => IconButton(
              tooltip: 'Open navigation menu',
              onPressed: () => _openNavigationDrawer(
                context,
                preferEndDrawer: true,
              ),
              icon: const Icon(Icons.menu_rounded),
            ),
          ),
      ],
    );
  }
}
