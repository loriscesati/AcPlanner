import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'gantt_canvas_constants.dart';

/// Painter Canvas per l'header superiore dei tecnici/slot nel Gantt.
///
/// Responsabile esclusivamente del rendering della fascia orizzontale superiore:
/// - Sfondo header coerente con il tema tramite ColorScheme;
/// - Testo `Tek. <slotIndex + 1>` centrato orizzontalmente e verticalmente;
/// - Linea verticale sottile tra le colonne;
/// - Bordo inferiore coerente con la griglia.
///
/// Non gestisce task, selezione, badge, tooltip, sidebar o controlli zoom.
class GanttCanvasTechHeaderPainter extends CustomPainter {
  final int slotCount;
  final double technicianColumnWidth;
  final ColorScheme colorScheme;
  final double horizontalWorldOffset;

  // Oggetti Paint e TextPainter riutilizzabili per evitare allocazioni ad ogni frame.
  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _linePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = GanttCanvasConstants.gridLineWidth;
  final TextPainter _textPainter = TextPainter(
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  );

  GanttCanvasTechHeaderPainter({
    required this.slotCount,
    required this.technicianColumnWidth,
    required this.colorScheme,
    required this.horizontalWorldOffset,
  }) : assert(slotCount >= 0, 'slotCount deve essere >= 0'),
       assert(
         technicianColumnWidth > 0,
         'technicianColumnWidth deve essere > 0',
       ),
       assert(
         horizontalWorldOffset.isFinite,
         'horizontalWorldOffset deve essere finito',
       );

  @override
  void paint(Canvas canvas, Size size) {
    if (slotCount == 0 || size.isEmpty || technicianColumnWidth <= 0) {
      return;
    }

    final double headerHeight = GanttCanvasConstants.headerHeight;

    final double minWorldX = horizontalWorldOffset;
    final double maxWorldX = horizontalWorldOffset + size.width;

    if (maxWorldX <= 0 || minWorldX >= slotCount * technicianColumnWidth) {
      return;
    }

    final int firstVisibleSlot = (minWorldX / technicianColumnWidth)
        .floor()
        .clamp(0, slotCount - 1);
    final int lastVisibleSlot = (maxWorldX / technicianColumnWidth)
        .floor()
        .clamp(0, slotCount - 1);

    if (firstVisibleSlot > lastVisibleSlot) {
      return;
    }

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, headerHeight));

    _fillPaint.color = colorScheme.surfaceContainer;
    _linePaint.color = colorScheme.onSurface.withValues(alpha: 0.08);

    final TextStyle textStyle = TextStyle(
      color: colorScheme.onSurfaceVariant,
      fontSize: 12,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.5,
    );

    for (int slot = firstVisibleSlot; slot <= lastVisibleSlot; slot++) {
      final double x = slot * technicianColumnWidth - horizontalWorldOffset;
      final Rect slotRect = Rect.fromLTWH(
        x,
        0,
        technicianColumnWidth,
        headerHeight,
      );

      // Sfondo header
      canvas.drawRect(slotRect, _fillPaint);

      // Testo "Tek. <slot + 1>" centrato
      _textPainter.text = TextSpan(text: 'Tek. ${slot + 1}', style: textStyle);
      _textPainter.layout(maxWidth: math.max(0.0, technicianColumnWidth));
      final double textX = x + (technicianColumnWidth - _textPainter.width) / 2;
      final double textY = (headerHeight - _textPainter.height) / 2;
      _textPainter.paint(canvas, Offset(textX, textY));

      // Linea verticale sottile tra le colonne
      canvas.drawLine(
        Offset(x + technicianColumnWidth, 0),
        Offset(x + technicianColumnWidth, headerHeight),
        _linePaint,
      );
      if (slot > 0 && slot == firstVisibleSlot) {
        canvas.drawLine(Offset(x, 0), Offset(x, headerHeight), _linePaint);
      }

      // Bordo inferiore coerente con la griglia
      canvas.drawLine(
        Offset(x, headerHeight),
        Offset(x + technicianColumnWidth, headerHeight),
        _linePaint,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant GanttCanvasTechHeaderPainter oldDelegate) {
    return oldDelegate.slotCount != slotCount ||
        oldDelegate.technicianColumnWidth != technicianColumnWidth ||
        oldDelegate.colorScheme != colorScheme ||
        oldDelegate.horizontalWorldOffset != horizontalWorldOffset;
  }

  /// Restituisce un riassunto diagnostico dell'header.
  String debugSummary() {
    return '[GANTT_TECH_HEADER] slots=$slotCount colWidth=$technicianColumnWidth offsetX=$horizontalWorldOffset';
  }

  /// Esegue la validazione e il sanity check delle invarianti del painter.
  static bool debugAssertSanityCheck() => _debugRunSanityCheck();

  static bool _debugRunSanityCheck() {
    final painter1 = GanttCanvasTechHeaderPainter(
      slotCount: 5,
      technicianColumnWidth: 60.0,
      colorScheme: const ColorScheme.light(),
      horizontalWorldOffset: 0.0,
    );
    assert(
      painter1.debugSummary() ==
          '[GANTT_TECH_HEADER] slots=5 colWidth=60.0 offsetX=0.0',
      'debugSummary() non corrisponde al formato atteso',
    );
    final painterSame = GanttCanvasTechHeaderPainter(
      slotCount: 5,
      technicianColumnWidth: 60.0,
      colorScheme: const ColorScheme.light(),
      horizontalWorldOffset: 0.0,
    );
    assert(
      !painter1.shouldRepaint(painterSame),
      'shouldRepaint deve essere false per istanze identiche',
    );
    final painterDiffSlots = GanttCanvasTechHeaderPainter(
      slotCount: 6,
      technicianColumnWidth: 60.0,
      colorScheme: const ColorScheme.light(),
      horizontalWorldOffset: 0.0,
    );
    assert(
      painter1.shouldRepaint(painterDiffSlots),
      'shouldRepaint deve essere true se cambiano gli slot',
    );
    final painterDiffColWidth = GanttCanvasTechHeaderPainter(
      slotCount: 5,
      technicianColumnWidth: 70.0,
      colorScheme: const ColorScheme.light(),
      horizontalWorldOffset: 0.0,
    );
    assert(
      painter1.shouldRepaint(painterDiffColWidth),
      'shouldRepaint deve essere true se cambia technicianColumnWidth',
    );
    final painterDiffOffset = GanttCanvasTechHeaderPainter(
      slotCount: 5,
      technicianColumnWidth: 60.0,
      colorScheme: const ColorScheme.light(),
      horizontalWorldOffset: 10.0,
    );
    assert(
      painter1.shouldRepaint(painterDiffOffset),
      'shouldRepaint deve essere true se cambia horizontalWorldOffset',
    );
    final painterDiffScheme = GanttCanvasTechHeaderPainter(
      slotCount: 5,
      technicianColumnWidth: 60.0,
      colorScheme: const ColorScheme.dark(),
      horizontalWorldOffset: 0.0,
    );
    assert(
      painter1.shouldRepaint(painterDiffScheme),
      'shouldRepaint deve essere true se cambia colorScheme',
    );
    return true;
  }
}
