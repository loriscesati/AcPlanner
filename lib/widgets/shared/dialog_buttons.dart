import 'package:flutter/material.dart';
import 'hover_button.dart';

/// Un bottone circolare riutilizzabile da inserire nella testata di un Dialog Stack (in alto a destra).
/// Colore giallo ambra con icona di salvataggio. Utilizza il motore HoverButton condiviso.
class DialogCircleSaveButton extends StatelessWidget {
  final VoidCallback onTap;
  final double right;
  final double top;

  const DialogCircleSaveButton({
    super.key,
    required this.onTap,
    this.right = 64.0,
    this.top = 10.0,
  });

  @override
  Widget build(BuildContext context) {
    final baseColor = Colors.amber[700]!;
    final hoverColor = Colors.amber[600]!;

    return Positioned(
      right: right,
      top: top,
      child: Padding(
        padding: const EdgeInsets.all(6.0), // area invisibile di rispetto per facilitare il click
        child: HoverButton(
          onTap: onTap,
          isCircle: true,
          enableShadow: true,
          hoverScale: 1.12,
          pressScale: 0.92,
          backgroundColor: baseColor,
          hoverColorOverride: hoverColor,
          child: const SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              Icons.save_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
        ),
      ),
    );
  }
}

/// Un bottone circolare riutilizzabile da inserire nella testata di un Dialog Stack (in alto a destra).
/// Colore primario con icona di chiusura (X). Utilizza il motore HoverButton condiviso.
class DialogCircleCloseButton extends StatelessWidget {
  final VoidCallback onTap;
  final double right;
  final double top;

  const DialogCircleCloseButton({
    super.key,
    required this.onTap,
    this.right = 20.0,
    this.top = 10.0,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final baseColor = colorScheme.primary;
    final hoverColor = Color.lerp(baseColor, Colors.white, 0.15) ?? baseColor;

    return Positioned(
      right: right,
      top: top,
      child: Padding(
        padding: const EdgeInsets.all(6.0), // area invisibile di rispetto per facilitare il click
        child: HoverButton(
          onTap: onTap,
          isCircle: true,
          enableShadow: true,
          hoverScale: 1.12,
          pressScale: 0.92,
          backgroundColor: baseColor,
          hoverColorOverride: hoverColor,
          child: const SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              Icons.close_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
        ),
      ),
    );
  }
}

/// Componente condiviso per le azioni di conferma/annullamento (footer dei dialoghi di alert/decisione)
class DialogConfirmFooter extends StatelessWidget {
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback? onCancel;
  final VoidCallback? onConfirm;
  final bool isDanger;
  final bool isLoading;
  final IconData? confirmIcon;

  const DialogConfirmFooter({
    super.key,
    this.cancelLabel = "Annulla",
    this.confirmLabel = "Conferma",
    this.onCancel,
    this.onConfirm,
    this.isDanger = false,
    this.isLoading = false,
    this.confirmIcon,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final confirmBgColor = isDanger ? colorScheme.error : colorScheme.primary;

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        TextButton(
          onPressed: isLoading ? null : onCancel,
          child: Text(cancelLabel),
        ),
        const SizedBox(width: 12),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: confirmBgColor,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: isLoading ? null : onConfirm,
          child: isLoading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (confirmIcon != null) ...[
                      Icon(confirmIcon, size: 16),
                      const SizedBox(width: 6),
                    ],
                    Text(confirmLabel),
                  ],
                ),
        ),
      ],
    );
  }
}
