import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import 'gantt_canvas_constants.dart';
import 'gantt_canvas_geometry.dart';

/// Target di focus per la camera Canvas (coordinate layout immutabili).
@immutable
class GanttCanvasFocusTarget {
  final int dayIndex;
  final int slotIndex;

  const GanttCanvasFocusTarget({
    required this.dayIndex,
    required this.slotIndex,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GanttCanvasFocusTarget &&
          runtimeType == other.runtimeType &&
          dayIndex == other.dayIndex &&
          slotIndex == other.slotIndex;

  @override
  int get hashCode => Object.hash(dayIndex, slotIndex);

  @override
  String toString() =>
      'GanttCanvasFocusTarget(day: $dayIndex, slot: $slotIndex)';
}

/// Rappresenta il sottoinsieme logico e spaziale attualmente visibile.
class GanttCanvasVisibleRange {
  final Rect worldRect;
  final int firstDay;
  final int lastDayInclusive;
  final int firstSlot;
  final int lastSlotInclusive;

  const GanttCanvasVisibleRange({
    required this.worldRect,
    required this.firstDay,
    required this.lastDayInclusive,
    required this.firstSlot,
    required this.lastSlotInclusive,
  });

  const GanttCanvasVisibleRange.empty()
    : worldRect = Rect.zero,
      firstDay = -1,
      lastDayInclusive = -1,
      firstSlot = -1,
      lastSlotInclusive = -1;

  bool get isEmpty =>
      firstDay < 0 ||
      lastDayInclusive < 0 ||
      firstSlot < 0 ||
      lastSlotInclusive < 0;

  String debugSummary() {
    if (isEmpty) return '[GANTT_VIEWPORT] empty';
    return '[GANTT_VIEWPORT] days=$firstDay..$lastDayInclusive slots=$firstSlot..$lastSlotInclusive rect=$worldRect';
  }
}

/// Calcolatore del culling e dell'overscan.
abstract final class GanttCanvasViewportCalculator {
  GanttCanvasViewportCalculator._();

  static GanttCanvasVisibleRange calculate({
    required Matrix4 transform,
    required Size viewportSize,
    required GanttCanvasGeometry geometry,
  }) {
    if (geometry.dayCount == 0 ||
        geometry.slotCount == 0 ||
        viewportSize.isEmpty) {
      return const GanttCanvasVisibleRange.empty();
    }

    final Matrix4 invertedTransform = Matrix4.identity();
    final double determinant = invertedTransform.copyInverse(transform);
    if (determinant == 0.0) {
      return const GanttCanvasVisibleRange.empty();
    }

    final Rect viewportRect = Offset.zero & viewportSize;
    final Rect worldRect = MatrixUtils.transformRect(
      invertedTransform,
      viewportRect,
    );

    int firstDay = (worldRect.top / geometry.dayRowHeight).floor();
    int lastDay = (worldRect.bottom / geometry.dayRowHeight).floor();

    int firstSlot = (worldRect.left / geometry.technicianColumnWidth).floor();
    int lastSlot = (worldRect.right / geometry.technicianColumnWidth).floor();

    firstDay -= GanttCanvasConstants.cullingOverscanDays;
    lastDay += GanttCanvasConstants.cullingOverscanDays;
    firstSlot -= GanttCanvasConstants.cullingOverscanColumns;
    lastSlot += GanttCanvasConstants.cullingOverscanColumns;

    firstDay = math.max(0, firstDay);
    lastDay = math.min(geometry.dayCount - 1, lastDay);

    firstSlot = math.max(0, firstSlot);
    lastSlot = math.min(geometry.slotCount - 1, lastSlot);

    if (firstDay > lastDay || firstSlot > lastSlot) {
      return const GanttCanvasVisibleRange.empty();
    }

    return GanttCanvasVisibleRange(
      worldRect: worldRect,
      firstDay: firstDay,
      lastDayInclusive: lastDay,
      firstSlot: firstSlot,
      lastSlotInclusive: lastSlot,
    );
  }

  static bool debugAssertSanityCheck() => _debugRunSanityCheck();

  static bool _debugRunSanityCheck() {
    const geometry = GanttCanvasGeometry(
      dayCount: 10,
      slotCount: 5,
      technicianColumnWidth: 60.0,
    );

    final range = calculate(
      transform: Matrix4.identity(),
      viewportSize: const Size(80.0, 96.0),
      geometry: geometry,
    );

    assert(!range.isEmpty, 'Range non dovrebbe essere vuoto con identità');
    assert(range.firstDay >= 0, 'firstDay non negativo');
    assert(
      range.lastDayInclusive < geometry.dayCount,
      'lastDay limitato a dayCount',
    );
    assert(range.firstSlot >= 0, 'firstSlot non negativo');
    assert(
      range.lastSlotInclusive < geometry.slotCount,
      'lastSlot limitato a slotCount',
    );

    assert(
      range.lastDayInclusive >= 1,
      'Devono risultare visibili i primi 2 giorni (prima dell\'overscan)',
    );
    assert(
      range.lastSlotInclusive >= 1,
      'Devono risultare visibili le prime 2 colonne (prima dell\'overscan)',
    );

    return true;
  }
}
