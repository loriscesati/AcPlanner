import 'package:flutter/material.dart';

import 'gantt_canvas_geometry.dart';
import 'gantt_canvas_grid_painter.dart';
import 'gantt_canvas_viewport.dart';

/// Widget host per il rendering Canvas del Gantt.
///
/// Monta la griglia di base con viewport e culling coerenti,
/// mantenendo il completo isolamento da logiche di business, Provider
/// e interazioni.
class GanttCanvasChart extends StatefulWidget {
  final int dayCount;
  final int slotCount;
  final double technicianColumnWidth;
  final Set<int> monthSeparatorRows;
  final ColorScheme colorScheme;

  const GanttCanvasChart({
    super.key,
    required this.dayCount,
    required this.slotCount,
    required this.technicianColumnWidth,
    required this.monthSeparatorRows,
    required this.colorScheme,
  });

  @override
  State<GanttCanvasChart> createState() => GanttCanvasChartState();
}

class GanttCanvasChartState extends State<GanttCanvasChart> {
  /// Matrice di trasformazione camera world -> screen.
  /// Inizializzata come identità; gestirà la traslazione delle coordinate.
  final Matrix4 _camera = Matrix4.identity();

  Size _viewportSize = Size.zero;

  /// Restituisce la camera corrente per scopi diagnostici.
  Matrix4 get camera => _camera;

  /// Restituisce un riepilogo diagnostico dello stato corrente del widget.
  String debugSummary() {
    return '[GANTT_CANVAS_CHART] days=${widget.dayCount} slots=${widget.slotCount} colWidth=${widget.technicianColumnWidth} viewport=$_viewportSize';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final Size viewportSize = constraints.biggest;
        _viewportSize = viewportSize;

        final geometry = GanttCanvasGeometry(
          dayCount: widget.dayCount,
          slotCount: widget.slotCount,
          technicianColumnWidth: widget.technicianColumnWidth,
        );

        final visibleRange = GanttCanvasViewportCalculator.calculate(
          transform: _camera,
          viewportSize: viewportSize,
          geometry: geometry,
        );

        // Determinazione worldSize per verificare metriche geometriche
        final Size worldSize = geometry.worldSize;
        assert(
          worldSize.width >= 0 && worldSize.height >= 0,
          'worldSize non valida',
        );

        final gridPainter = GanttCanvasGridPainter(
          geometry: geometry,
          visibleRange: visibleRange,
          colorScheme: widget.colorScheme,
          monthSeparatorRows: widget.monthSeparatorRows,
        );

        final cameraPainter = _GanttCanvasCameraPainter(
          gridPainter: gridPainter,
          camera: _camera,
        );

        return RepaintBoundary(
          child: CustomPaint(size: viewportSize, painter: cameraPainter),
        );
      },
    );
  }
}

/// Painter adapter che applica la trasformazione della camera prima di delegare
/// il disegno a [GanttCanvasGridPainter].
class _GanttCanvasCameraPainter extends CustomPainter {
  final GanttCanvasGridPainter gridPainter;
  final Matrix4 camera;

  const _GanttCanvasCameraPainter({
    required this.gridPainter,
    required this.camera,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.transform(camera.storage);
    gridPainter.paint(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GanttCanvasCameraPainter oldDelegate) {
    return oldDelegate.camera != camera ||
        gridPainter.shouldRepaint(oldDelegate.gridPainter);
  }
}
