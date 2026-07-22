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
    this.right = 34.0,
    this.top = -10.0,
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
    this.right = -10.0,
    this.top = -10.0,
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
