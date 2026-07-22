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

    return Dialog(
      backgroundColor: colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: AppBorderRadius.radiusXXL),
      clipBehavior: Clip.none,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: width,
            height: height,
            constraints: height == null
                ? const BoxConstraints(maxHeight: 650, minWidth: 320)
                : null,
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: height == null
                ? IntrinsicHeight(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [child],
                    ),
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
