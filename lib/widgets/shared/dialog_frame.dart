import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/app_design_tokens.dart';
import 'dialog_buttons.dart';

/// Helper di utilità per aprire i dialoghi dell'applicazione con una transizione fluida ed elastica.
class AppDialog {
  static Future<T?> show<T>({
    required BuildContext context,
    required Widget child,
    String? label,
  }) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: false,
      barrierLabel: label ?? "Dialog",
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (context, anim1, anim2) => child,
      transitionBuilder: (context, anim1, anim2, childWidget) {
        final curve = CurveTween(curve: Curves.easeOutCubic);
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.12),
            end: Offset.zero,
          ).animate(anim1.drive(curve)),
          child: FadeTransition(opacity: anim1, child: childWidget),
        );
      },
    );
  }
}

/// Il frame contenitore standardizzato per tutti i dialoghi dell'applicazione.
/// Gestisce la struttura a griglia, le dimensioni massime, i bordi e il posizionamento
/// in alto a destra dei bottoni cerchiati di salvataggio (opzionale) e chiusura.
class BaseDialogFrame extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final VoidCallback? onClose;
  final VoidCallback? onSave;

  const BaseDialogFrame({
    super.key,
    required this.child,
    this.width = 560,
    this.height,
    this.onClose,
    this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final screenSize = MediaQuery.sizeOf(context);

    // Dimensioni di sicurezza dinamiche per evitare overflow causati da DPI zoom e finestre ridotte
    final double maxSafeWidth = (screenSize.width * 0.94).clamp(300.0, double.infinity);
    final double maxSafeHeight = (screenSize.height * 0.90).clamp(300.0, double.infinity);

    final double effectiveWidth = width != null ? math.min(width!, maxSafeWidth) : maxSafeWidth;
    final double? effectiveHeight = height != null ? math.min(height!, maxSafeHeight) : null;

    return Dialog(
      backgroundColor: colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: AppBorderRadius.radiusXXL),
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
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xxl,
              AppSpacing.xxl,
              AppSpacing.xxl + 8.0,
              AppSpacing.xxl,
            ),
            child: effectiveHeight == null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [Flexible(child: child)],
                  )
                : child,
          ),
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

/// Testata di intitolazione standardizzata per tutti i dialoghi dell'applicazione.
class DialogHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;
  final Color? headerColor;

  const DialogHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.color,
    this.headerColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final effectiveColor = headerColor ?? color ?? colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: effectiveColor.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: effectiveColor, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
              ),
            ),
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 13,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
              height: 1.3,
            ),
          ),
        ],
      ],
    );
  }
}
