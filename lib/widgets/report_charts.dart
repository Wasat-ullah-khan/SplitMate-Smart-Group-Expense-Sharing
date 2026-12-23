import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/report_models.dart';
import '../theme/app_colors.dart';

/// Theme-aware fintech chart palette for SplitMate reports.
List<Color> buildCategoryChartPalette(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return isDark ? AppColors.chartPaletteDark : AppColors.chartPaletteLight;
}

/// Maps existing SplitMate expense categories to Material icons.
IconData iconForExpenseCategory(String category) {
  return switch (category.trim().toLowerCase()) {
    'food' => Icons.restaurant_outlined,
    'transport' => Icons.directions_car_outlined,
    'shopping' => Icons.shopping_bag_outlined,
    'bills' => Icons.receipt_outlined,
    'rent' => Icons.home_outlined,
    'entertainment' => Icons.movie_outlined,
    'travel' => Icons.flight_outlined,
    'groceries' => Icons.local_grocery_store_outlined,
    _ => Icons.category_outlined,
  };
}

/// Lightweight, responsive donut chart for category spending breakdown.
class CategoryDonutChart extends StatelessWidget {
  const CategoryDonutChart({
    super.key,
    required this.categories,
    required this.currencyCode,
    required this.totalExpenses,
    this.size = 180,
  });

  final List<CategorySpending> categories;
  final String currencyCode;
  final double totalExpenses;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = buildCategoryChartPalette(context);

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _DonutChartPainter(
          categories: categories,
          palette: palette,
          trackColor: theme.colorScheme.outline.withValues(alpha: 0.2),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  currencyCode,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    totalExpenses.toStringAsFixed(2),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  'Total',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutChartPainter extends CustomPainter {
  _DonutChartPainter({
    required this.categories,
    required this.palette,
    required this.trackColor,
  });

  final List<CategorySpending> categories;
  final List<Color> palette;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 14;
    const strokeWidth = 22.0;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final totalMinor = categories.fold<int>(0, (sum, c) => sum + c.totalMinor);
    if (totalMinor <= 0) return;

    var startAngle = -math.pi / 2;
    for (var i = 0; i < categories.length; i++) {
      final category = categories[i];
      if (category.totalMinor <= 0) continue;
      final sweep = (category.totalMinor / totalMinor) * 2 * math.pi;
      final paint = Paint()
        ..color = palette[i % palette.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, startAngle, sweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) {
    return oldDelegate.categories != categories ||
        oldDelegate.trackColor != trackColor;
  }
}

/// Responsive bar chart displaying monthly spending totals for a single currency.
class MonthlyTrendBarChart extends StatelessWidget {
  const MonthlyTrendBarChart({
    super.key,
    required this.points,
    required this.currencyCode,
  });

  final List<MonthlySpendingPoint> points;
  final String currencyCode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final maxMinor = points.fold<int>(
      0,
      (max, p) => p.totalMinor > max ? p.totalMinor : max,
    );

    return SizedBox(
      height: 190,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final needsScroll = points.length > 6;
          final barSlotWidth = needsScroll
              ? 64.0
              : (constraints.maxWidth / math.max(points.length, 1));

          final content = Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final point in points)
                SizedBox(
                  width: barSlotWidth,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            point.totalMinor > 0
                                ? point.total.toStringAsFixed(0)
                                : '0',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: LayoutBuilder(
                              builder: (context, barConstraints) {
                                final fraction = maxMinor > 0
                                    ? point.totalMinor / maxMinor
                                    : 0.0;
                                final barHeight = point.totalMinor > 0
                                    ? math.max(
                                        8.0,
                                        barConstraints.maxHeight * fraction,
                                      )
                                    : 3.0;
                                return Container(
                                  width: math.min(34.0, barSlotWidth - 10),
                                  height: barHeight,
                                  decoration: BoxDecoration(
                                    color: point.totalMinor > 0
                                        ? colorScheme.primary
                                        : colorScheme.outline
                                            .withValues(alpha: 0.35),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(6),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          point.shortMonthLabel,
                          style: theme.textTheme.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );

          if (needsScroll) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: content,
            );
          }
          return content;
        },
      ),
    );
  }
}

/// Formats a compact currency total for report labels.
String formatReportAmount(double amount, String currencyCode) {
  return formatAmount(amount, currencyCode);
}
