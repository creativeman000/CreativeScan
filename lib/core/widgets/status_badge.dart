import 'package:flutter/material.dart';

import 'package:creative_scan/app/theme/app_tokens.dart';

enum StatusBadgeTone { neutral, primary, success, warning, error, privacy }

/// Compact pill badge used for sync state, encryption state, and stage labels.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    required this.label,
    this.icon,
    this.tone = StatusBadgeTone.neutral,
    super.key,
  });

  final String label;
  final IconData? icon;
  final StatusBadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;

    final (Color bg, Color fg) = switch (tone) {
      StatusBadgeTone.primary => (
        colorScheme.primaryContainer,
        colorScheme.onPrimaryContainer,
      ),
      StatusBadgeTone.success => (
        AppColors.success.withValues(alpha: isDark ? 0.24 : 0.12),
        isDark ? const Color(0xFF86EFAC) : AppColors.success,
      ),
      StatusBadgeTone.warning => (
        AppColors.warning.withValues(alpha: isDark ? 0.24 : 0.12),
        isDark ? const Color(0xFFFCD34D) : AppColors.warning,
      ),
      StatusBadgeTone.error => (
        colorScheme.error.withValues(alpha: isDark ? 0.24 : 0.12),
        isDark ? const Color(0xFFFCA5A5) : colorScheme.error,
      ),
      StatusBadgeTone.privacy => (
        AppColors.privacyAccent.withValues(alpha: isDark ? 0.28 : 0.12),
        isDark ? const Color(0xFF5EEAD4) : AppColors.privacyAccent,
      ),
      StatusBadgeTone.neutral => (
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
