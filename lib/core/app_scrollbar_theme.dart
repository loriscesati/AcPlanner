import 'package:flutter/material.dart';

/// Tematizzazione globale per le scrollbar dell'applicazione AcPlanner (Pillola fluttuante e reattiva).
class AppScrollbarTheme {
  static ScrollbarThemeData build(ColorScheme colorScheme) {
    return ScrollbarThemeData(
      // Maniglia sempre visibile
      thumbVisibility: WidgetStateProperty.all(true),

      // Traccia di sfondo completamente invisibile
      trackVisibility: WidgetStateProperty.all(false),
      trackColor: WidgetStateProperty.all(Colors.transparent),
      trackBorderColor: WidgetStateProperty.all(Colors.transparent),

      // Punto 1: Spessore dinamico (6px a riposo -> 10px all'hover / drag)
      thickness: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.dragged)) {
          return 7.0;
        }
        return 3.0;
      }),

      // Punto 2: Angoli arrotondati a pillola
      radius: const Radius.circular(8.0),

      // Punto 3: Stati cromatici reattivi
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.dragged)) {
          return colorScheme.primary;
        }
        if (states.contains(WidgetState.hovered)) {
          return colorScheme.primary.withValues(alpha: 0.65);
        }
        return colorScheme.onSurfaceVariant.withValues(alpha: 0.25);
      }),

      // Punto 4: Margine fluttuante dal bordo
      crossAxisMargin: 5.0,
      mainAxisMargin: 5.0,
    );
  }
}
