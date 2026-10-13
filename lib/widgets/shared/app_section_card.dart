import 'package:flutter/material.dart';
import '../../core/app_style.dart';

enum AppSectionCardVariant {
  standard,
  flat,
  error,
  warning,
  info,
  success,
}

/// Scheda contenitore o sezione riutilizzabile per dialoghi, drawer e pannelli.
/// Realizzata esclusivamente con i token di app_style.dart.
class AppSectionCard extends StatelessWidget {
  final Widget child;
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final AppSectionCardVariant variant;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? backgroundColor;
  final Color? borderColor;
  final BorderRadius? borderRadius;

  const AppSectionCard({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.variant = AppSectionCardVariant.standard,
    this.padding,
    this.margin,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
  });

  /// Scheda con sfondo leggero e bordo sottile
  const AppSectionCard.flat({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.padding,
    this.margin,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
  }) : variant = AppSectionCardVariant.flat;

  /// Scheda di errore o alert bloccante
  const AppSectionCard.error({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.icon = Icons.error_outline_rounded,
    this.trailing,
    this.padding,
    this.margin,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
  }) : variant = AppSectionCardVariant.error;

  /// Scheda di avvertimento o warning
  const AppSectionCard.warning({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.icon = Icons.warning_amber_rounded,
    this.trailing,
    this.padding,
    this.margin,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
  }) : variant = AppSectionCardVariant.warning;

  /// Scheda informativa
  const AppSectionCard.info({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.icon = Icons.info_outline_rounded,
    this.trailing,
    this.padding,
    this.margin,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
  }) : variant = AppSectionCardVariant.info;

  /// Scheda di successo
  const AppSectionCard.success({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.icon = Icons.check_circle_outline_rounded,
    this.trailing,
    this.padding,
    this.margin,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
  }) : variant = AppSectionCardVariant.success;

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color border;
    Color? headerIconColor;

    switch (variant) {
      case AppSectionCardVariant.standard:
        bg = backgroundColor ?? AppColors.surface;
        border = borderColor ?? AppColors.borderSubtle;
        headerIconColor = AppColors.primary;
        break;
      case AppSectionCardVariant.flat:
        bg = backgroundColor ?? AppColors.surfaceContainerLow;
        border = borderColor ?? AppColors.outlineVariant;
        headerIconColor = AppColors.onSurfaceVariant;
        break;
      case AppSectionCardVariant.error:
        bg = backgroundColor ?? AppColors.errorLight;
        border = borderColor ?? AppColors.error.withValues(alpha: 0.35);
        headerIconColor = AppColors.error;
        break;
      case AppSectionCardVariant.warning:
        bg = backgroundColor ?? AppColors.warningLight;
        border = borderColor ?? AppColors.warningAmberDark.withValues(alpha: 0.35);
        headerIconColor = AppColors.warningAmberDark;
        break;
      case AppSectionCardVariant.info:
        bg = backgroundColor ?? AppColors.infoLight;
        border = borderColor ?? AppColors.info.withValues(alpha: 0.35);
        headerIconColor = AppColors.info;
        break;
      case AppSectionCardVariant.success:
        bg = backgroundColor ?? AppColors.successLight;
        border = borderColor ?? AppColors.success.withValues(alpha: 0.35);
        headerIconColor = AppColors.success;
        break;
    }

    final effectiveRadius = borderRadius ?? AppRadii.radiusM;
    final effectivePadding = padding ?? AppSpacings.paddingM;

    final hasHeader = title != null || icon != null || trailing != null;

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: effectiveRadius,
        border: Border.all(color: border),
        boxShadow: variant == AppSectionCardVariant.standard ? AppShadows.subtle : null,
      ),
      padding: effectivePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasHeader) ...[
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: headerIconColor),
                  const SizedBox(width: AppSpacings.xs),
                ],
                if (title != null)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title!,
                          style: AppTypography.titleSmall.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: headerIconColor,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: AppSpacings.xxxs),
                          Text(
                            subtitle!,
                            style: AppTypography.caption.copyWith(
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ?trailing,
              ],
            ),
            const SizedBox(height: AppSpacings.s),
          ],
          child,
        ],
      ),
    );
  }
}
