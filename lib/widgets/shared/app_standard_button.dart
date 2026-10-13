import 'package:flutter/material.dart';
import '../../core/app_style.dart';

/// Varianti visive per AppStandardButton definite dal Design System.
enum AppButtonVariant {
  primary,
  secondary,
  outlined,
  text,
  danger,
  warning,
  success,
}

/// Bottone standardizzato dell'applicazione AcPlanner.
/// Utilizza esclusivamente i token centralizzati di app_style.dart.
class AppStandardButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppButtonVariant variant;
  final bool isLoading;
  final bool isCompact;
  final double? width;
  final FocusNode? focusNode;

  const AppStandardButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = AppButtonVariant.primary,
    this.isLoading = false,
    this.isCompact = false,
    this.width,
    this.focusNode,
  });

  /// Factory helper per bottoni primari
  const AppStandardButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.isCompact = false,
    this.width,
    this.focusNode,
  }) : variant = AppButtonVariant.primary;

  /// Factory helper per bottoni secondari (Azzurro / Secondary)
  const AppStandardButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.isCompact = false,
    this.width,
    this.focusNode,
  }) : variant = AppButtonVariant.secondary;

  /// Factory helper per bottoni outlined
  const AppStandardButton.outlined({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.isCompact = false,
    this.width,
    this.focusNode,
  }) : variant = AppButtonVariant.outlined;

  /// Factory helper per bottoni di testo
  const AppStandardButton.text({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.isCompact = false,
    this.width,
    this.focusNode,
  }) : variant = AppButtonVariant.text;

  /// Factory helper per bottoni distruttivi (Danger / Errore)
  const AppStandardButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.isCompact = false,
    this.width,
    this.focusNode,
  }) : variant = AppButtonVariant.danger;

  /// Factory helper per bottoni di avviso (Warning / Amber)
  const AppStandardButton.warning({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.isCompact = false,
    this.width,
    this.focusNode,
  }) : variant = AppButtonVariant.warning;

  /// Factory helper per bottoni di successo (Verde / Success)
  const AppStandardButton.success({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.isCompact = false,
    this.width,
    this.focusNode,
  }) : variant = AppButtonVariant.success;

  @override
  Widget build(BuildContext context) {
    final effectivePadding = isCompact ? AppSpacings.buttonCompact : AppSpacings.button;
    final textStyle = AppTypography.button.copyWith(
      fontSize: isCompact ? 13 : 14,
    );

    Color bg;
    Color fg;
    BorderSide side = BorderSide.none;

    switch (variant) {
      case AppButtonVariant.primary:
        bg = AppColors.primary;
        fg = AppColors.onPrimary;
        break;
      case AppButtonVariant.secondary:
        bg = AppColors.secondary;
        fg = AppColors.onSecondary;
        break;
      case AppButtonVariant.outlined:
        bg = AppColors.transparent;
        fg = AppColors.onSurface;
        side = const BorderSide(color: AppColors.outline);
        break;
      case AppButtonVariant.text:
        bg = AppColors.transparent;
        fg = AppColors.primary;
        break;
      case AppButtonVariant.danger:
        bg = AppColors.error;
        fg = AppColors.onError;
        break;
      case AppButtonVariant.warning:
        bg = AppColors.warningAmberDark;
        fg = AppColors.onPrimary;
        break;
      case AppButtonVariant.success:
        bg = AppColors.success;
        fg = AppColors.onPrimary;
        break;
    }

    Widget content;
    if (isLoading) {
      content = SizedBox(
        width: isCompact ? 14 : 16,
        height: isCompact ? 14 : 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: fg,
        ),
      );
    } else if (icon != null) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: isCompact ? 16 : 18, color: fg),
          const SizedBox(width: AppSpacings.xs),
          Text(label, style: textStyle.copyWith(color: fg)),
        ],
      );
    } else {
      content = Text(label, style: textStyle.copyWith(color: fg));
    }

    Widget button;
    if (variant == AppButtonVariant.text) {
      button = TextButton(
        focusNode: focusNode,
        onPressed: isLoading ? null : onPressed,
        style: TextButton.styleFrom(
          padding: effectivePadding,
          shape: AppRadii.shapeMD,
          foregroundColor: fg,
        ),
        child: content,
      );
    } else if (variant == AppButtonVariant.outlined) {
      button = OutlinedButton(
        focusNode: focusNode,
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          padding: effectivePadding,
          shape: AppRadii.shapeMD,
          side: side,
          foregroundColor: fg,
        ),
        child: content,
      );
    } else {
      button = ElevatedButton(
        focusNode: focusNode,
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: bg,
          foregroundColor: fg,
          padding: effectivePadding,
          shape: AppRadii.shapeMD,
          side: side,
        ),
        child: content,
      );
    }

    if (width != null) {
      return SizedBox(width: width, child: button);
    }
    return button;
  }
}
