import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Semantic theme extension providing consistent fintech status and surface
/// tokens across both light and dark modes.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.brandNavy,
    required this.brandTeal,
    required this.brandGold,
    required this.success,
    required this.warning,
    required this.info,
    required this.positive,
    required this.negative,
    required this.pending,
    required this.subtleSurface,
    required this.elevatedSurface,
    required this.border,
    required this.divider,
    required this.heroBackground,
    required this.heroForeground,
    required this.heroMuted,
    required this.heroBorder,
  });

  final Color brandNavy;
  final Color brandTeal;
  final Color brandGold;
  final Color success;
  final Color warning;
  final Color info;
  final Color positive;
  final Color negative;
  final Color pending;
  final Color subtleSurface;
  final Color elevatedSurface;
  final Color border;
  final Color divider;
  final Color heroBackground;
  final Color heroForeground;
  final Color heroMuted;
  final Color heroBorder;

  static const AppSemanticColors light = AppSemanticColors(
    brandNavy: AppColors.brandNavy,
    brandTeal: AppColors.brandTeal,
    brandGold: AppColors.brandGold,
    success: AppColors.successLight,
    warning: AppColors.warningLight,
    info: AppColors.infoLight,
    positive: AppColors.positiveLight,
    negative: AppColors.negativeLight,
    pending: AppColors.pendingLight,
    subtleSurface: AppColors.subtleSurfaceLight,
    elevatedSurface: AppColors.surfaceLight,
    border: AppColors.borderLight,
    divider: AppColors.dividerLight,
    heroBackground: AppColors.brandNavy,
    heroForeground: Color(0xFFFFFFFF),
    heroMuted: Color(0xFFC8D6E8),
    heroBorder: Color(0xFF23426B),
  );

  static const AppSemanticColors dark = AppSemanticColors(
    brandNavy: AppColors.brandNavyLight,
    brandTeal: AppColors.brandTealDark,
    brandGold: AppColors.brandGoldDark,
    success: AppColors.successDark,
    warning: AppColors.warningDark,
    info: AppColors.infoDark,
    positive: AppColors.positiveDark,
    negative: AppColors.negativeDark,
    pending: AppColors.pendingDark,
    subtleSurface: AppColors.elevatedSurfaceDark,
    elevatedSurface: AppColors.elevatedSurfaceDark,
    border: AppColors.borderDark,
    divider: AppColors.dividerDark,
    heroBackground: Color(0xFF162742),
    heroForeground: Color(0xFFF1F5F9),
    heroMuted: Color(0xFFB4C6DE),
    heroBorder: Color(0xFF284166),
  );

  @override
  AppSemanticColors copyWith({
    Color? brandNavy,
    Color? brandTeal,
    Color? brandGold,
    Color? success,
    Color? warning,
    Color? info,
    Color? positive,
    Color? negative,
    Color? pending,
    Color? subtleSurface,
    Color? elevatedSurface,
    Color? border,
    Color? divider,
    Color? heroBackground,
    Color? heroForeground,
    Color? heroMuted,
    Color? heroBorder,
  }) {
    return AppSemanticColors(
      brandNavy: brandNavy ?? this.brandNavy,
      brandTeal: brandTeal ?? this.brandTeal,
      brandGold: brandGold ?? this.brandGold,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      info: info ?? this.info,
      positive: positive ?? this.positive,
      negative: negative ?? this.negative,
      pending: pending ?? this.pending,
      subtleSurface: subtleSurface ?? this.subtleSurface,
      elevatedSurface: elevatedSurface ?? this.elevatedSurface,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      heroBackground: heroBackground ?? this.heroBackground,
      heroForeground: heroForeground ?? this.heroForeground,
      heroMuted: heroMuted ?? this.heroMuted,
      heroBorder: heroBorder ?? this.heroBorder,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      brandNavy: Color.lerp(brandNavy, other.brandNavy, t)!,
      brandTeal: Color.lerp(brandTeal, other.brandTeal, t)!,
      brandGold: Color.lerp(brandGold, other.brandGold, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      info: Color.lerp(info, other.info, t)!,
      positive: Color.lerp(positive, other.positive, t)!,
      negative: Color.lerp(negative, other.negative, t)!,
      pending: Color.lerp(pending, other.pending, t)!,
      subtleSurface: Color.lerp(subtleSurface, other.subtleSurface, t)!,
      elevatedSurface: Color.lerp(elevatedSurface, other.elevatedSurface, t)!,
      border: Color.lerp(border, other.border, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      heroBackground: Color.lerp(heroBackground, other.heroBackground, t)!,
      heroForeground: Color.lerp(heroForeground, other.heroForeground, t)!,
      heroMuted: Color.lerp(heroMuted, other.heroMuted, t)!,
      heroBorder: Color.lerp(heroBorder, other.heroBorder, t)!,
    );
  }
}

/// Convenient accessor for [AppSemanticColors] with brightness-safe fallback.
extension AppSemanticColorsX on BuildContext {
  AppSemanticColors get semanticColors {
    final ext = Theme.of(this).extension<AppSemanticColors>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? AppSemanticColors.dark
        : AppSemanticColors.light;
  }
}
