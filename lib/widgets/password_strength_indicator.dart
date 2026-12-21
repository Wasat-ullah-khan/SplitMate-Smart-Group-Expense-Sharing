import 'package:flutter/material.dart';

import '../utils/password_strength.dart';

/// Live password strength meter, warnings, and mandatory requirement checklist.
class PasswordStrengthIndicator extends StatelessWidget {
  const PasswordStrengthIndicator({
    super.key,
    required this.result,
    required this.hasInput,
  });

  final PasswordStrengthResult result;
  final bool hasInput;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final barColor = _colorForLevel(result.level, colorScheme, isDark);
    final trackColor = colorScheme.onSurface.withValues(alpha: 0.12);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.onSurface.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.onSurface.withValues(alpha: 0.12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                'Password strength',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                hasInput ? result.level.label : 'Not entered',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: hasInput
                      ? barColor
                      : theme.textTheme.bodyMedium?.color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: hasInput ? result.progress : 0,
              minHeight: 7,
              backgroundColor: trackColor,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          if (hasInput && result.warnings.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final warning in result.warnings)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        warning,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 12.5,
                          color: colorScheme.error,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 10),
          for (final requirement in result.requirements)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    requirement.isMet
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 16,
                    color: requirement.isMet
                        ? colorScheme.primary
                        : colorScheme.onSurface.withValues(alpha: 0.45),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      requirement.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 12.5,
                        height: 1.35,
                        color: requirement.isMet
                            ? colorScheme.onSurface
                            : theme.textTheme.bodyMedium?.color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Color _colorForLevel(
    PasswordStrengthLevel level,
    ColorScheme colorScheme,
    bool isDark,
  ) {
    switch (level) {
      case PasswordStrengthLevel.veryWeak:
        return colorScheme.error;
      case PasswordStrengthLevel.weak:
        return isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
      case PasswordStrengthLevel.fair:
        return isDark ? const Color(0xFFFACC15) : const Color(0xFFCA8A04);
      case PasswordStrengthLevel.strong:
        return isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
      case PasswordStrengthLevel.veryStrong:
        return colorScheme.primary;
    }
  }
}
