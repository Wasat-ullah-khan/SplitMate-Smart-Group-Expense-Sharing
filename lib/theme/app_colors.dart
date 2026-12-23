import 'package:flutter/material.dart';

/// Central SplitMate fintech color palette for light and dark themes.
///
/// Primary identity:
/// - Navy (`#142B4A`): trust, stability, primary hierarchy
/// - Teal (`#16A6A0`): shared balance, primary actions, highlights
/// - Gold (`#E5A642`): subtle accent for warnings, pending items, badges
class AppColors {
  AppColors._();

  // Brand identity
  static const Color brandNavy = Color(0xFF142B4A);
  static const Color brandNavyLight = Color(0xFF1E3A5F);
  static const Color brandNavyDeep = Color(0xFF0E1F38);
  static const Color brandTeal = Color(0xFF16A6A0);
  static const Color brandTealDark = Color(0xFF2DD4BF);
  static const Color brandTealSoft = Color(0xFF0F766E);
  static const Color brandGold = Color(0xFFE5A642);
  static const Color brandGoldDark = Color(0xFFF2BC5E);

  // Light theme primary/secondary mappings (kept for backwards compatibility)
  static const Color primaryLight = brandNavy;
  static const Color primaryDark = brandTealDark;
  static const Color secondaryLight = brandTeal;
  static const Color secondaryDark = brandGoldDark;

  // Light theme neutrals
  static const Color backgroundLight = Color(0xFFF5F7FA);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color subtleSurfaceLight = Color(0xFFEEF2F6);
  static const Color borderLight = Color(0xFFE2E8F0);
  static const Color dividerLight = Color(0xFFEAECF0);
  static const Color textPrimaryLight = Color(0xFF17212F);
  static const Color textSecondaryLight = Color(0xFF667085);
  static const Color disabledLight = Color(0xFF98A2B3);

  // Dark theme neutrals (intentionally designed deep navy, not inverted)
  static const Color backgroundDark = Color(0xFF0B1320);
  static const Color surfaceDark = Color(0xFF131E30);
  static const Color elevatedSurfaceDark = Color(0xFF1B2A41);
  static const Color borderDark = Color(0xFF26364D);
  static const Color dividerDark = Color(0xFF1F2E44);
  static const Color textPrimaryDark = Color(0xFFF1F5F9);
  static const Color textSecondaryDark = Color(0xFF94A3B8);
  static const Color disabledDark = Color(0xFF64748B);

  // Semantic colors — light
  static const Color successLight = Color(0xFF0E7A56);
  static const Color errorLight = Color(0xFFC83232);
  static const Color warningLight = Color(0xFFB4690E);
  static const Color infoLight = Color(0xFF1D5FA7);
  static const Color positiveLight = Color(0xFF0E7A56);
  static const Color negativeLight = Color(0xFFC83232);
  static const Color pendingLight = Color(0xFFB4690E);

  // Semantic colors — dark
  static const Color successDark = Color(0xFF34D399);
  static const Color errorDark = Color(0xFFF87171);
  static const Color warningDark = Color(0xFFFBBF24);
  static const Color infoDark = Color(0xFF60A5FA);
  static const Color positiveDark = Color(0xFF34D399);
  static const Color negativeDark = Color(0xFFF87171);
  static const Color pendingDark = Color(0xFFFBBF24);

  // Restrained chart palette (light & dark readable)
  static const List<Color> chartPaletteLight = <Color>[
    brandNavy,
    brandTeal,
    brandGold,
    Color(0xFF3B6EA5),
    Color(0xFF0E7A56),
    Color(0xFF7B61A8),
    Color(0xFF5D728A),
  ];

  static const List<Color> chartPaletteDark = <Color>[
    brandTealDark,
    brandGoldDark,
    Color(0xFF60A5FA),
    Color(0xFF34D399),
    Color(0xFFA78BFA),
    Color(0xFF94A3B8),
    Color(0xFF38BDF8),
  ];
}
