import 'package:flutter/widgets.dart';

/// Shared spacing scale for SplitMate (4dp grid).
class AppSpacing {
  AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double huge = 40;

  // Layout presets
  static const double pageHorizontal = 16;
  static const double pageVertical = 16;
  static const double sectionGap = 16;
  static const double cardPadding = 16;
  static const double cardPaddingLarge = 20;
  static const double buttonHeight = 50;
  static const double minTouchTarget = 48;
  static const double maxContentWidth = 720;

  static const EdgeInsets pageInsets = EdgeInsets.symmetric(
    horizontal: pageHorizontal,
    vertical: pageVertical,
  );

  static const EdgeInsets cardInsets = EdgeInsets.all(cardPadding);
  static const EdgeInsets cardInsetsLarge = EdgeInsets.all(cardPaddingLarge);
}
