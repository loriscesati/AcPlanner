import 'package:flutter/material.dart';
import '../models/planner_models.dart';

/// Un indicatore di progresso personalizzato che riempie progressivamente
/// il testo "Prevenire, Prevedere, Provvedere" con un effetto di clipping.
class LoadingTextBar extends StatelessWidget {
  final double progress;
  final JobStatus status;
  final String? error;

  const LoadingTextBar({
    super.key,
    required this.progress,
    required this.status,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    final logoRed = Theme.of(context).colorScheme.primary;
    const String text = 'Prevenire, Prevedere, Provvedere';

    // Style base con Neuropol
    const TextStyle baseStyle = TextStyle(
      fontFamily: 'Neuropol',
      fontSize: 28,
      fontWeight: FontWeight.bold,
      letterSpacing: 1.3,
    );

    // Se completato, forziamo il target a 1.0 (input scala 0-100)
    final targetProgress = status == JobStatus.completed
        ? 1.0
        : (progress / 100.0).clamp(0.0, 1.0);

    // Colore attivo (rosso logo o rosso scuro in caso di errore)
    final Color activeColor = status == JobStatus.failed
        ? Colors.red[900]!
        : logoRed;

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: targetProgress),
        duration: status == JobStatus.completed
            ? const Duration(milliseconds: 500)
            : const Duration(milliseconds: 800),
        curve: Curves.easeOut,
        builder: (context, animatedProgress, child) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  // Layer 1: Testo base grigio chiaro
                  Text(
                    text,
                    style: baseStyle.copyWith(color: Colors.grey[300]),
                    textAlign: TextAlign.center,
                  ),
                  // Layer 2: Testo colorato riempito tramite clipping
                  ClipRect(
                    clipper: _ProgressClipper(animatedProgress),
                    child: Text(
                      text,
                      style: baseStyle.copyWith(color: activeColor),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Indicatore secondario: barra sottile da 3px
              SizedBox(
                width: 500, // Larghezza fissa per stabilità visiva
                child: Column(
                  children: [
                    Container(
                      height: 3,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.grey[100],
                        borderRadius: BorderRadius.circular(2),
                      ),
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: 500 * animatedProgress,
                        height: 3,
                        decoration: BoxDecoration(
                          color: activeColor,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        error!,
                        style: TextStyle(
                          color: activeColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          fontStyle: FontStyle.italic,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProgressClipper extends CustomClipper<Rect> {
  final double progress;
  _ProgressClipper(this.progress);

  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(0, 0, size.width * progress, size.height);
  }

  @override
  bool shouldReclip(_ProgressClipper oldClipper) =>
      oldClipper.progress != progress;
}
