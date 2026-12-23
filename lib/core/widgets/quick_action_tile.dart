import 'package:flutter/material.dart';

import 'package:creative_scan/app/theme/app_tokens.dart';

/// Rounded quick-action tile used on Home and Scanner screens.
/// Disabled actions clearly display their planned stage instead of faking behavior.
class QuickActionTile extends StatelessWidget {
  const QuickActionTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    this.onTap,
    this.stageBadge,
    this.isPrimary = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback? onTap;
  final String? stageBadge;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final bgColor = isPrimary ? colorScheme.primary : colorScheme.surface;
    final fgColor = isPrimary
        ? colorScheme.onPrimary
        : (enabled ? colorScheme.onSurface : colorScheme.onSurfaceVariant);

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
            border: isPrimary
                ? null
                : Border.all(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.65),
                  ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: isPrimary
                          ? colorScheme.onPrimary.withValues(alpha: 0.18)
                          : colorScheme.primaryContainer.withValues(
                              alpha: enabled ? 1.0 : 0.45,
                            ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      icon,
                      size: 22,
                      color: isPrimary
                          ? colorScheme.onPrimary
                          : (enabled
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant),
                    ),
                  ),
                  const Spacer(),
                  if (stageBadge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isPrimary
                            ? colorScheme.onPrimary.withValues(alpha: 0.2)
                            : colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        stageBadge!,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: isPrimary
                              ? colorScheme.onPrimary
                              : colorScheme.onSurfaceVariant,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                label,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: fgColor,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isPrimary
                      ? colorScheme.onPrimary.withValues(alpha: 0.85)
                      : colorScheme.onSurfaceVariant,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
