import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Original geometric SplitMate brand mark: an interlocking **Split-Prism "S"**
/// formed by two mirrored half-prisms separated by a crisp diagonal channel and
/// anchored by a gold diamond equilibrium keystone.
class SplitMateLogo extends StatelessWidget {
  const SplitMateLogo({
    super.key,
    this.size = 40,
    this.showWordmark = false,
    this.stacked = false,
    this.onDark = false,
    this.subtitle,
  });

  /// Width and height of the geometric symbol.
  final double size;

  /// Displays the "SplitMate" wordmark alongside or below the symbol.
  final bool showWordmark;

  /// Places the wordmark below the symbol instead of beside it.
  final bool stacked;

  /// Optimizes contrast for placement on dark brand surfaces.
  final bool onDark;

  /// Optional tagline rendered beneath the wordmark in stacked mode.
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = onDark || theme.brightness == Brightness.dark;

    final symbol = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SplitMateMarkPainter(
          badgeColor: onDark
              ? const Color(0xFF1C3559)
              : (isDark ? const Color(0xFF18304F) : AppColors.brandNavy),
          upperPrismColor: isDark ? AppColors.brandTealDark : AppColors.brandTeal,
          lowerPrismColor: Colors.white,
          keystoneColor: isDark ? AppColors.brandGoldDark : AppColors.brandGold,
          borderColor: onDark
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.transparent,
        ),
      ),
    );

    if (!showWordmark) return symbol;

    final wordmarkColor = onDark
        ? Colors.white
        : (isDark ? AppColors.textPrimaryDark : AppColors.brandNavy);
    final accentColor = isDark ? AppColors.brandTealDark : AppColors.brandTeal;

    final wordmark = Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: stacked ? size * 0.40 : size * 0.50,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
          height: 1.1,
          color: wordmarkColor,
        ),
        children: [
          const TextSpan(text: 'Split'),
          TextSpan(text: 'Mate', style: TextStyle(color: accentColor)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    if (stacked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          symbol,
          SizedBox(height: size * 0.24),
          wordmark,
          if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: onDark
                    ? Colors.white.withValues(alpha: 0.80)
                    : theme.textTheme.bodyMedium?.color,
                fontWeight: FontWeight.w500,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        symbol,
        SizedBox(width: size * 0.28),
        Flexible(child: wordmark),
      ],
    );
  }
}

class _SplitMateMarkPainter extends CustomPainter {
  const _SplitMateMarkPainter({
    required this.badgeColor,
    required this.upperPrismColor,
    required this.lowerPrismColor,
    required this.keystoneColor,
    required this.borderColor,
  });

  final Color badgeColor;
  final Color upperPrismColor;
  final Color lowerPrismColor;
  final Color keystoneColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final radius = Radius.circular(w * 0.24);
    final rrect = RRect.fromRectAndRadius(rect, radius);

    // Base rounded badge
    canvas.drawRRect(rrect, Paint()..color = badgeColor);

    if (borderColor.a > 0) {
      final borderPaint = Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.024).clamp(1.0, 2.5);
      canvas.drawRRect(rrect.deflate(borderPaint.strokeWidth / 2), borderPaint);
    }

    // Upper-left teal geometric half-prism (Person / Share A)
    final upper = Path()
      ..moveTo(w * 0.23, h * 0.44)
      ..lineTo(w * 0.44, h * 0.22)
      ..lineTo(w * 0.77, h * 0.22)
      ..lineTo(w * 0.65, h * 0.36)
      ..lineTo(w * 0.46, h * 0.36)
      ..lineTo(w * 0.35, h * 0.48)
      ..close();
    canvas.drawPath(upper, Paint()..color = upperPrismColor);

    // Lower-right white mirrored geometric half-prism (Person / Share B)
    final lower = Path()
      ..moveTo(w * 0.77, h * 0.56)
      ..lineTo(w * 0.56, h * 0.78)
      ..lineTo(w * 0.23, h * 0.78)
      ..lineTo(w * 0.35, h * 0.64)
      ..lineTo(w * 0.54, h * 0.64)
      ..lineTo(w * 0.65, h * 0.52)
      ..close();
    canvas.drawPath(lower, Paint()..color = lowerPrismColor);

    // Centered gold diamond equilibrium keystone
    final diamond = Path()
      ..moveTo(w * 0.50, h * 0.385)
      ..lineTo(w * 0.615, h * 0.50)
      ..lineTo(w * 0.50, h * 0.615)
      ..lineTo(w * 0.385, h * 0.50)
      ..close();
    canvas.drawPath(diamond, Paint()..color = keystoneColor);
  }

  @override
  bool shouldRepaint(covariant _SplitMateMarkPainter oldDelegate) {
    return oldDelegate.badgeColor != badgeColor ||
        oldDelegate.upperPrismColor != upperPrismColor ||
        oldDelegate.lowerPrismColor != lowerPrismColor ||
        oldDelegate.keystoneColor != keystoneColor ||
        oldDelegate.borderColor != borderColor;
  }
}
