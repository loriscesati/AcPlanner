import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/app_style.dart';
import 'dialog_buttons.dart';

/// Finestra modale canonica dell'applicazione basata su Design System.
/// Qualsiasi nuova finestra futura richiede solo l'iniezione del `child` in [AppModalWindow].
class AppModalWindow extends StatelessWidget {
  final Widget child;
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final Color? headerColor;
  final Widget? headerTrailing;
  final double? width;
  final double? height;
  final VoidCallback? onClose;
  final VoidCallback? onSave;
  final List<Widget>? actions;
  final EdgeInsetsGeometry? padding;

  const AppModalWindow({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.icon,
    this.headerColor,
    this.headerTrailing,
    this.width = 560,
    this.height,
    this.onClose,
    this.onSave,
    this.actions,
    this.padding,
  });

  /// Helper statico per presentare la modale a schermo con transizione elastica centralizzata.
  static Future<T?> show<T>({
    required BuildContext context,
    required Widget child,
    String? title,
    String? subtitle,
    IconData? icon,
    Color? headerColor,
    Widget? headerTrailing,
    double? width = 560,
    double? height,
    VoidCallback? onClose,
    VoidCallback? onSave,
    List<Widget>? actions,
    EdgeInsetsGeometry? padding,
    bool barrierDismissible = false,
    String? barrierLabel,
  }) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: barrierLabel ?? "ModalWindow",
      barrierColor: AppColors.barrierColor,
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (dialogContext, anim1, anim2) => AppModalWindow(
        width: width,
        height: height,
        title: title,
        subtitle: subtitle,
        icon: icon,
        headerColor: headerColor,
        headerTrailing: headerTrailing,
        onClose: onClose ?? () => Navigator.of(dialogContext).pop(),
        onSave: onSave,
        actions: actions,
        padding: padding,
        child: child,
      ),
      transitionBuilder: (context, anim1, anim2, childWidget) {
        final curve = CurveTween(curve: Curves.easeOutCubic);
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.08),
            end: Offset.zero,
          ).animate(anim1.drive(curve)),
          child: FadeTransition(opacity: anim1, child: childWidget),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);

    // Dimensioni di sicurezza dinamiche contro overflow su zoom DPI elevato
    final double maxSafeWidth = (screenSize.width * 0.94).clamp(300.0, double.infinity);
    final double maxSafeHeight = (screenSize.height * 0.90).clamp(300.0, double.infinity);

    final double effectiveWidth = width != null ? math.min(width!, maxSafeWidth) : maxSafeWidth;
    final double? effectiveHeight = height != null ? math.min(height!, maxSafeHeight) : null;

    final hasHeader = title != null || icon != null;
    final effectiveHeaderColor = headerColor ?? AppColors.primary;

    final defaultPadding = const EdgeInsets.fromLTRB(
      AppSpacings.xxl,
      AppSpacings.xxl,
      AppSpacings.xxl + 8.0,
      AppSpacings.xxl,
    );

    return Dialog(
      backgroundColor: AppColors.surface,
      shape: AppRadii.shapeDialog,
      elevation: 8,
      clipBehavior: Clip.none,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: effectiveWidth,
            height: effectiveHeight,
            constraints: BoxConstraints(
              maxWidth: maxSafeWidth,
              maxHeight: maxSafeHeight,
              minWidth: math.min(320.0, maxSafeWidth),
            ),
            padding: padding ?? defaultPadding,
            child: Column(
              mainAxisSize: effectiveHeight == null ? MainAxisSize.min : MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header opzionale standardizzato
                if (hasHeader) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (icon != null) ...[
                        Container(
                          padding: AppSpacings.paddingXS,
                          decoration: BoxDecoration(
                            color: effectiveHeaderColor.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(icon, color: effectiveHeaderColor, size: 24),
                        ),
                        const SizedBox(width: AppSpacings.s),
                      ],
                      if (title != null)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title!,
                                style: AppTypography.titleMedium.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.onSurface,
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
                      ?headerTrailing,
                      // Spazio di rispetto per non collidere coi bottoni cerchiati in alto a destra
                      if (onClose != null || onSave != null)
                        const SizedBox(width: AppSpacings.xxl + AppSpacings.m),
                    ],
                  ),
                  const SizedBox(height: AppSpacings.l),
                ],

                // Corpo iniettato
                effectiveHeight != null
                    ? Expanded(child: child)
                    : Flexible(child: child),

                // Footer azioni opzionale standardizzato
                if (actions case final actions? when actions.isNotEmpty) ...[
                  const SizedBox(height: AppSpacings.xl),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: actions,
                  ),
                ],
              ],
            ),
          ),

          // Bottoni cerchiati top-right se attivati
          if (onSave != null)
            DialogCircleSaveButton(
              onTap: onSave!,
            ),
          if (onClose != null)
            DialogCircleCloseButton(
              onTap: onClose!,
            ),
        ],
      ),
    );
  }
}
