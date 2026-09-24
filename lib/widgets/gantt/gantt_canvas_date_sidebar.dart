import 'package:flutter/material.dart';

import 'gantt_canvas_constants.dart';

/// Rappresenta una riga di data immutabile per la sidebar del Gantt Canvas.
class GanttCanvasDateRow {
  final DateTime date;
  final bool isWeekend;
  final bool isCompanyClosure;
  final Color? heatmapBackgroundColor;
  final Color? heatmapForegroundColor;
  final Color? secondaryTextColor;
  final String? secondaryLabel;
  final String? overtimeBadgeText;
  final String? tooltipText;

  const GanttCanvasDateRow({
    required this.date,
    required this.isWeekend,
    required this.isCompanyClosure,
    this.heatmapBackgroundColor,
    this.heatmapForegroundColor,
    this.secondaryTextColor,
    this.secondaryLabel,
    this.overtimeBadgeText,
    this.tooltipText,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GanttCanvasDateRow &&
          runtimeType == other.runtimeType &&
          date == other.date &&
          isWeekend == other.isWeekend &&
          isCompanyClosure == other.isCompanyClosure &&
          heatmapBackgroundColor == other.heatmapBackgroundColor &&
          heatmapForegroundColor == other.heatmapForegroundColor &&
          secondaryTextColor == other.secondaryTextColor &&
          secondaryLabel == other.secondaryLabel &&
          overtimeBadgeText == other.overtimeBadgeText &&
          tooltipText == other.tooltipText;

  @override
  int get hashCode => Object.hash(
    date,
    isWeekend,
    isCompanyClosure,
    heatmapBackgroundColor,
    heatmapForegroundColor,
    secondaryTextColor,
    secondaryLabel,
    overtimeBadgeText,
    tooltipText,
  );
}

/// Painter Canvas per la sidebar laterale delle date nel Gantt.
///
/// Responsabile esclusivamente del rendering della colonna fissa a sinistra:
/// - Sfondo riga coerente con weekend/chiusure/heatmap e alternanza;
/// - Giorno numerico, badge straordinario opzionale e abbreviazione/KPI;
/// - Separatori orizzontali e bordo verticale destro;
/// - Culling verticale basato su [verticalWorldOffset] e altezza viewport.
class GanttCanvasDateSidebarPainter extends CustomPainter {
  final List<GanttCanvasDateRow> dateRows;
  final double verticalWorldOffset;
  final ColorScheme colorScheme;

  // Oggetti Paint e TextPainter riutilizzabili per evitare allocazioni per frame.
  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _linePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = GanttCanvasConstants.gridLineWidth;
  final Paint _badgePaint = Paint()..style = PaintingStyle.fill;

  final TextPainter _dayNumberPainter = TextPainter(
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  );

  final TextPainter _dayNamePainter = TextPainter(
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  );

  final TextPainter _overtimeBadgePainter = TextPainter(
    textDirection: TextDirection.ltr,
    maxLines: 1,
  );

  static const List<String> _dayNames = [
    'LUN',
    'MAR',
    'MER',
    'GIO',
    'VEN',
    'SAB',
    'DOM',
  ];

  GanttCanvasDateSidebarPainter({
    required this.dateRows,
    required this.verticalWorldOffset,
    required this.colorScheme,
  }) : assert(
         verticalWorldOffset.isFinite,
         'verticalWorldOffset deve essere un numero finito',
       );

  @override
  void paint(Canvas canvas, Size size) {
    if (dateRows.isEmpty || size.isEmpty) {
      return;
    }

    final double rowHeight = GanttCanvasConstants.dayRowHeight;
    final double sidebarWidth = size.width;

    final int firstDay = (verticalWorldOffset / rowHeight).floor().clamp(
      0,
      dateRows.length - 1,
    );
    final int lastDay = ((verticalWorldOffset + size.height) / rowHeight)
        .floor()
        .clamp(0, dateRows.length - 1);

    if (firstDay > lastDay) {
      return;
    }

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, sidebarWidth, size.height));

    final Color evenColor = colorScheme.brightness == Brightness.light
        ? const Color(0xFFF8F8F8)
        : colorScheme.surface;
    final Color oddColor = colorScheme.brightness == Brightness.light
        ? Colors.white
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.15);
    final Color weekendColor = colorScheme.surfaceContainerHighest;
    final Color companyClosureColor = Color.lerp(
      colorScheme.surfaceContainerHighest,
      colorScheme.onSurface,
      0.10,
    )!;

    _linePaint.color = colorScheme.onSurface.withValues(alpha: 0.08);

    for (int dayIndex = firstDay; dayIndex <= lastDay; dayIndex++) {
      final row = dateRows[dayIndex];
      final double y = dayIndex * rowHeight - verticalWorldOffset;
      final Rect rowRect = Rect.fromLTWH(0, y, sidebarWidth, rowHeight);

      // Sfondo riga
      if (row.heatmapBackgroundColor != null) {
        _fillPaint.color = row.heatmapBackgroundColor!;
      } else if (row.isCompanyClosure) {
        _fillPaint.color = companyClosureColor;
      } else if (row.isWeekend) {
        _fillPaint.color = weekendColor;
      } else {
        _fillPaint.color = dayIndex.isEven ? evenColor : oddColor;
      }
      canvas.drawRect(rowRect, _fillPaint);

      // Colore testo principale
      final Color textColor =
          row.heatmapForegroundColor ??
          ((row.isWeekend || row.isCompanyClosure)
              ? colorScheme.onSurfaceVariant.withValues(alpha: 0.6)
              : colorScheme.onSurface);

      // 1. Numero giorno (es. "01", "15")
      _dayNumberPainter.text = TextSpan(
        text: row.date.day.toString().padLeft(2, '0'),
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: textColor,
        ),
      );
      _dayNumberPainter.layout(maxWidth: sidebarWidth);

      // 1b. Badge straordinario se presente
      final bool hasOvertime = row.overtimeBadgeText != null;
      double overtimeBadgeWidth = 0.0;
      double overtimeBadgeHeight = 0.0;
      if (hasOvertime) {
        _overtimeBadgePainter.text = TextSpan(
          text: row.overtimeBadgeText!,
          style: const TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.bold,
            color: Colors.black,
          ),
        );
        _overtimeBadgePainter.layout();
        overtimeBadgeWidth = _overtimeBadgePainter.width + 8.0;
        overtimeBadgeHeight = _overtimeBadgePainter.height + 2.0;
      }

      // 2. Abbreviazione giorno settimana (LUN..DOM) o secondaryLabel con suffisso KPI
      final String dayLabel =
          row.secondaryLabel ?? _dayNames[row.date.weekday - 1];
      final Color secondaryColor =
          row.secondaryTextColor ?? textColor.withValues(alpha: 0.7);

      _dayNamePainter.text = TextSpan(
        text: dayLabel,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w600,
          color: secondaryColor,
        ),
      );
      _dayNamePainter.layout(maxWidth: sidebarWidth - 4.0);

      // Centratura verticale
      final double totalTextHeight =
          _dayNumberPainter.height + _dayNamePainter.height;
      final double startY = y + (rowHeight - totalTextHeight) / 2;

      // Disegno prima riga (numero giorno + eventuale badge)
      final double topRowGap = hasOvertime ? 4.0 : 0.0;
      final double totalTopRowWidth =
          _dayNumberPainter.width + topRowGap + overtimeBadgeWidth;
      final double numX = (sidebarWidth - totalTopRowWidth) / 2;
      _dayNumberPainter.paint(canvas, Offset(numX, startY));

      if (hasOvertime) {
        final double badgeX = numX + _dayNumberPainter.width + topRowGap;
        final double badgeY =
            startY + (_dayNumberPainter.height - overtimeBadgeHeight) / 2;
        final Rect badgeRect = Rect.fromLTWH(
          badgeX,
          badgeY,
          overtimeBadgeWidth,
          overtimeBadgeHeight,
        );
        _badgePaint.color = Colors.amber;
        canvas.drawRRect(
          RRect.fromRectAndRadius(badgeRect, const Radius.circular(4)),
          _badgePaint,
        );
        _overtimeBadgePainter.paint(canvas, Offset(badgeX + 4.0, badgeY + 1.0));
      }

      // Disegno seconda riga (secondaryLabel)
      final double nameX = (sidebarWidth - _dayNamePainter.width) / 2;
      _dayNamePainter.paint(
        canvas,
        Offset(nameX, startY + _dayNumberPainter.height),
      );

      // Separatore orizzontale inferiore
      canvas.drawLine(
        Offset(0, y + rowHeight),
        Offset(sidebarWidth, y + rowHeight),
        _linePaint,
      );
    }

    // Bordo verticale destro della sidebar
    canvas.drawLine(
      Offset(sidebarWidth, 0),
      Offset(sidebarWidth, size.height),
      _linePaint,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant GanttCanvasDateSidebarPainter oldDelegate) {
    return oldDelegate.verticalWorldOffset != verticalWorldOffset ||
        oldDelegate.colorScheme != colorScheme ||
        !_areRowsEqual(oldDelegate.dateRows, dateRows);
  }

  static bool _areRowsEqual(
    List<GanttCanvasDateRow> a,
    List<GanttCanvasDateRow> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Restituisce un riassunto diagnostico della sidebar.
  String debugSummary() {
    return '[GANTT_DATE_SIDEBAR] rows=${dateRows.length} offsetY=$verticalWorldOffset';
  }
}
