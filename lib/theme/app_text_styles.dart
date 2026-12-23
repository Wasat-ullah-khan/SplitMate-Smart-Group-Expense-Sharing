import 'package:flutter/material.dart';

/// Shared typography helpers with tabular numerals for financial figures.
class AppTextStyles {
  AppTextStyles._();

  static const List<FontFeature> tabularFigures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static TextStyle amountHero(Color color) => TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.15,
        color: color,
        fontFeatures: tabularFigures,
      );

  static TextStyle amountLarge(Color color) => TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.2,
        color: color,
        fontFeatures: tabularFigures,
      );

  static TextStyle amountMedium(Color color) => TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
        height: 1.25,
        color: color,
        fontFeatures: tabularFigures,
      );

  static TextStyle sectionLabel(Color color) => TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
        height: 1.2,
        color: color,
      );

  static TextStyle statusBadge(Color color) => TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        height: 1.2,
        color: color,
      );
}
