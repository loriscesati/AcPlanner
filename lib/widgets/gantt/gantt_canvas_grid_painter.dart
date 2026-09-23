import 'package:flutter/material.dart';

import 'gantt_canvas_constants.dart';
import 'gantt_canvas_geometry.dart';
import 'gantt_canvas_viewport.dart';

/// Painter Canvas per la griglia di base del Gantt.
///
/// Responsabile esclusivamente del rendering di sfondo e linee guida:
/// - Layer 0: Sfondo con righe alternate (pari/dispari);
/// - Layer 1: Zone non lavorative (weekend/chiusure aziendali);
/// - Layer 2: Linee griglia orizzontali sottili tra giorni;
/// - Layer 3: Separatori orizzontali di mese più marcati.
///
/// Non gestisce task, header, date sidebar, interazioni o scroll.
class GanttCanvasGridPainter extends CustomPainter {
  final GanttCanvasGeometry geometry;
  final GanttCanvasVisibleRange visibleRange;
  final ColorScheme colorScheme;
  final Set<int> monthSeparatorRows;

  // Oggetti Paint riutilizzabili per evitare allocazioni ad ogni frame.
  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _gridLinePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = GanttCanvasConstants.gridLineWidth;
  final Paint _monthSeparatorPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = GanttCanvasConstants.monthSeparatorWidth;

  GanttCanvasGridPainter({
    required this.geometry,
    required this.visibleRange,
    required this.colorScheme,
    required this.monthSeparatorRows,
  }) : assert(
         monthSeparatorRows.every((r) => r >= 0),
         'Tutti gli indici di monthSeparatorRows devono essere >= 0',
       ),
       assert(
         geometry.dayCount == 0 ||
             monthSeparatorRows.every((r) => r < geometry.dayCount),
         'Gli indici di monthSeparatorRows non devono superare geometry.dayCount - 1',
       );

  @override
  void paint(Canvas canvas, Size size) {
    if (visibleRange.isEmpty ||
        geometry.dayCount == 0 ||
        geometry.slotCount == 0) {
      return;
    }

    final double startX =
        visibleRange.firstSlot * geometry.technicianColumnWidth;
    final double endX =
        (visibleRange.lastSlotInclusive + 1) * geometry.technicianColumnWidth;

    canvas.save();
    canvas.clipRect(visibleRange.worldRect);

    // Layer 0 — Sfondo: righe alternate pari/dispari
    final Color evenColor = colorScheme.brightness == Brightness.light
        ? const Color(0xFFF8F8F8)
        : colorScheme.surface;
    final Color oddColor = colorScheme.brightness == Brightness.light
        ? const Color(0xFFF2F2F2)
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.15);

    for (
      int day = visibleRange.firstDay;
      day <= visibleRange.lastDayInclusive;
      day++
    ) {
      final double top = day * geometry.dayRowHeight;
      final Rect rowRect = Rect.fromLTWH(
        startX,
        top,
        endX - startX,
        geometry.dayRowHeight,
      );
      _fillPaint.color = day.isEven ? evenColor : oddColor;
      canvas.drawRect(rowRect, _fillPaint);
    }

    // Layer 1 — Zone non lavorative: rettangoli per weekend/chiusure
    // TODO: Il painter riceve attualmente solo geometria pura e visibleRange.
    // Il rendering specifico delle zone non lavorative (weekend/chiusure aziendali)
    // verrà integrato quando le informazioni di calendario/modificatori
    // saranno rese disponibili al painter.

    // Layer 2 — Griglia: linee orizzontali sottili
    _gridLinePaint.color = colorScheme.onSurface.withValues(alpha: 0.08);
    for (
      int day = visibleRange.firstDay;
      day <= visibleRange.lastDayInclusive + 1;
      day++
    ) {
      if (day < 0 || day > geometry.dayCount) continue;
      final double y = day * geometry.dayRowHeight;
      canvas.drawLine(Offset(startX, y), Offset(endX, y), _gridLinePaint);
    }

    // Layer 3 — Separatori mese: linee orizzontali più spesse
    if (monthSeparatorRows.isNotEmpty) {
      _monthSeparatorPaint.color = colorScheme.onSurface.withValues(alpha: 0.4);
      for (
        int day = visibleRange.firstDay;
        day <= visibleRange.lastDayInclusive;
        day++
      ) {
        if (monthSeparatorRows.contains(day)) {
          final double y = day * geometry.dayRowHeight;
          canvas.drawLine(
            Offset(startX, y),
            Offset(endX, y),
            _monthSeparatorPaint,
          );
        }
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant GanttCanvasGridPainter oldDelegate) {
    return oldDelegate.geometry != geometry ||
        oldDelegate.visibleRange != visibleRange ||
        oldDelegate.colorScheme != colorScheme ||
        !_areSetsEqual(oldDelegate.monthSeparatorRows, monthSeparatorRows);
  }

  static bool _areSetsEqual(Set<int> a, Set<int> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    return a.containsAll(b);
  }

  /// Restituisce un riassunto diagnostico del range visibile disegnato.
  String debugSummary() {
    return '[GANTT_GRID_PAINTER] days=${visibleRange.firstDay}..${visibleRange.lastDayInclusive} slots=${visibleRange.firstSlot}..${visibleRange.lastSlotInclusive} monthSeparators=${monthSeparatorRows.length}';
  }

  /// Esegue la validazione e il sanity check delle invarianti del painter.
  static bool debugAssertSanityCheck() => _debugRunSanityCheck();

  static bool _debugRunSanityCheck() {
    const geometry = GanttCanvasGeometry(
      dayCount: 10,
      slotCount: 5,
      technicianColumnWidth: 60.0,
    );
    const range = GanttCanvasVisibleRange(
      worldRect: Rect.fromLTWH(0, 0, 300, 480),
      firstDay: 0,
      lastDayInclusive: 9,
      firstSlot: 0,
      lastSlotInclusive: 4,
    );

    // 1. Sanity check con più separatori
    final painterMultiple = GanttCanvasGridPainter(
      geometry: geometry,
      visibleRange: range,
      colorScheme: const ColorScheme.light(),
      monthSeparatorRows: const {3, 7},
    );
    assert(
      painterMultiple.debugSummary() ==
          '[GANTT_GRID_PAINTER] days=0..9 slots=0..4 monthSeparators=2',
      'debugSummary() non corrisponde al formato atteso con più separatori',
    );

    // 2. Sanity check con collection vuota
    final painterEmpty = GanttCanvasGridPainter(
      geometry: geometry,
      visibleRange: range,
      colorScheme: const ColorScheme.light(),
      monthSeparatorRows: const {},
    );
    assert(
      painterEmpty.debugSummary() ==
          '[GANTT_GRID_PAINTER] days=0..9 slots=0..4 monthSeparators=0',
      'debugSummary() non corrisponde al formato atteso con collection vuota',
    );

    // 3. shouldRepaint rileva uguaglianza logica di contenuto tra Set diversi
    final painterSameContent = GanttCanvasGridPainter(
      geometry: geometry,
      visibleRange: range,
      colorScheme: const ColorScheme.light(),
      monthSeparatorRows: {3, 7},
    );
    assert(
      !painterMultiple.shouldRepaint(painterSameContent),
      'shouldRepaint deve restituire false per set con lo stesso contenuto',
    );

    // 4. shouldRepaint rileva modifiche di contenuto
    final painterDifferentContent = GanttCanvasGridPainter(
      geometry: geometry,
      visibleRange: range,
      colorScheme: const ColorScheme.light(),
      monthSeparatorRows: const {3, 8},
    );
    assert(
      painterMultiple.shouldRepaint(painterDifferentContent),
      'shouldRepaint deve restituire true per set con contenuto diverso',
    );

    return true;
  }
}
