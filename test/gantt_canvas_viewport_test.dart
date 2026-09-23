import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ac_planner/widgets/gantt/gantt_canvas_constants.dart';
import 'package:ac_planner/widgets/gantt/gantt_canvas_geometry.dart';
import 'package:ac_planner/widgets/gantt/gantt_canvas_viewport.dart';

void main() {
  const defaultGeometry = GanttCanvasGeometry(
    dayCount: 10,
    slotCount: 5,
    technicianColumnWidth: 60.0,
  );

  group('GanttCanvasVisibleRange', () {
    test('costruttore vuoto produce isEmpty true e indici negativi', () {
      const range = GanttCanvasVisibleRange.empty();
      expect(range.isEmpty, isTrue);
      expect(range.firstDay, equals(-1));
      expect(range.lastDayInclusive, equals(-1));
      expect(range.firstSlot, equals(-1));
      expect(range.lastSlotInclusive, equals(-1));
      expect(range.worldRect, equals(Rect.zero));
      expect(range.debugSummary(), contains('[GANTT_VIEWPORT]'));
      expect(range.debugSummary(), contains('empty'));
    });

    test('costruttore standard con indici validi produce isEmpty false', () {
      const range = GanttCanvasVisibleRange(
        worldRect: Rect.fromLTWH(0, 0, 120, 96),
        firstDay: 0,
        lastDayInclusive: 3,
        firstSlot: 0,
        lastSlotInclusive: 3,
      );
      expect(range.isEmpty, isFalse);
      expect(range.firstDay, equals(0));
      expect(range.lastDayInclusive, equals(3));
      expect(range.firstSlot, equals(0));
      expect(range.lastSlotInclusive, equals(3));
      expect(range.debugSummary(), contains('[GANTT_VIEWPORT]'));
      expect(range.debugSummary(), contains('days=0..3 slots=0..3'));
    });
  });

  group('GanttCanvasViewportCalculator', () {
    test('matrice identità e viewport 120x96 considera overscan configurato', () {
      // dayRowHeight = 48.0, technicianColumnWidth = 60.0
      // Viewport 120x96:
      // worldRect.top = 0.0, bottom = 96.0 -> giorni 0 e 1 (a y=96.0 floor è 2)
      // worldRect.left = 0.0, right = 120.0 -> colonne 0 e 1 (a x=120.0 floor è 2)
      // Overscan configurato: cullingOverscanDays = 1, cullingOverscanColumns = 1
      // Risultato finale:
      // firstDay = max(0, 0 - 1) = 0
      // lastDay = min(9, 2 + 1) = 3
      // firstSlot = max(0, 0 - 1) = 0
      // lastSlot = min(4, 2 + 1) = 3
      final range = GanttCanvasViewportCalculator.calculate(
        transform: Matrix4.identity(),
        viewportSize: const Size(120.0, 96.0),
        geometry: defaultGeometry,
      );

      expect(range.isEmpty, isFalse);
      expect(range.worldRect, equals(const Rect.fromLTWH(0, 0, 120.0, 96.0)));

      expect(
        range.firstDay,
        equals(0),
        reason: 'firstDay con overscan clampato a 0',
      );
      expect(
        range.lastDayInclusive,
        equals(2 + GanttCanvasConstants.cullingOverscanDays),
        reason: 'lastDay include overscan di 1 giorno oltre riga visibile',
      );
      expect(
        range.firstSlot,
        equals(0),
        reason: 'firstSlot con overscan clampato a 0',
      );
      expect(
        range.lastSlotInclusive,
        equals(2 + GanttCanvasConstants.cullingOverscanColumns),
        reason: 'lastSlot include overscan di 1 colonna oltre slot visibile',
      );
    });

    test('traslazione della camera sposta gli indici visibili come atteso', () {
      // Camera spostata a destra di 120px e in basso di 96px:
      // Nel Canvas 2D la trasformazione applicata è translate(-120, -96).
      // La matrice inversa trasla di +120px x e +96px y.
      final transform = Matrix4.translationValues(-120.0, -96.0, 0.0);
      final range = GanttCanvasViewportCalculator.calculate(
        transform: transform,
        viewportSize: const Size(60.0, 48.0),
        geometry: defaultGeometry,
      );

      expect(range.isEmpty, isFalse);
      expect(
        range.worldRect,
        equals(const Rect.fromLTWH(120.0, 96.0, 60.0, 48.0)),
      );

      // worldRect.top = 96.0 -> day 2. Con overscan -1: firstDay = 1
      // worldRect.bottom = 144.0 -> day 3. Con overscan +1: lastDay = 4
      // worldRect.left = 120.0 -> slot 2. Con overscan -1: firstSlot = 1
      // worldRect.right = 180.0 -> slot 3. Con overscan +1: lastSlot = 4
      expect(range.firstDay, equals(1));
      expect(range.lastDayInclusive, equals(4));
      expect(range.firstSlot, equals(1));
      expect(range.lastSlotInclusive, equals(4));
    });

    test(
      'viewport completamente fuori dai limiti della griglia restituisce range vuoto',
      () {
        // Camera posizionata ben oltre le dimensioni world della griglia (300 x 480)
        final transformBeyondRight = Matrix4.translationValues(
          -2000.0,
          0.0,
          0.0,
        );
        final rangeRight = GanttCanvasViewportCalculator.calculate(
          transform: transformBeyondRight,
          viewportSize: const Size(120.0, 96.0),
          geometry: defaultGeometry,
        );
        expect(rangeRight.isEmpty, isTrue);

        final transformBeyondBottom = Matrix4.translationValues(
          0.0,
          -3000.0,
          0.0,
        );
        final rangeBottom = GanttCanvasViewportCalculator.calculate(
          transform: transformBeyondBottom,
          viewportSize: const Size(120.0, 96.0),
          geometry: defaultGeometry,
        );
        expect(rangeBottom.isEmpty, isTrue);

        // Coordinate negative ben oltre l'overscan
        final transformNegative = Matrix4.translationValues(
          2000.0,
          2000.0,
          0.0,
        );
        final rangeNegative = GanttCanvasViewportCalculator.calculate(
          transform: transformNegative,
          viewportSize: const Size(120.0, 96.0),
          geometry: defaultGeometry,
        );
        expect(rangeNegative.isEmpty, isTrue);
      },
    );

    test('dayCount o slotCount pari a zero restituisce range vuoto', () {
      const zeroDaysGeometry = GanttCanvasGeometry(
        dayCount: 0,
        slotCount: 5,
        technicianColumnWidth: 60.0,
      );
      final rangeZeroDays = GanttCanvasViewportCalculator.calculate(
        transform: Matrix4.identity(),
        viewportSize: const Size(120.0, 96.0),
        geometry: zeroDaysGeometry,
      );
      expect(rangeZeroDays.isEmpty, isTrue);

      const zeroSlotsGeometry = GanttCanvasGeometry(
        dayCount: 10,
        slotCount: 0,
        technicianColumnWidth: 60.0,
      );
      final rangeZeroSlots = GanttCanvasViewportCalculator.calculate(
        transform: Matrix4.identity(),
        viewportSize: const Size(120.0, 96.0),
        geometry: zeroSlotsGeometry,
      );
      expect(rangeZeroSlots.isEmpty, isTrue);

      final rangeZeroViewport = GanttCanvasViewportCalculator.calculate(
        transform: Matrix4.identity(),
        viewportSize: Size.zero,
        geometry: defaultGeometry,
      );
      expect(rangeZeroViewport.isEmpty, isTrue);
    });

    test('matrice non invertibile restituisce range vuoto', () {
      final nonInvertible = Matrix4.zero();
      final range = GanttCanvasViewportCalculator.calculate(
        transform: nonInvertible,
        viewportSize: const Size(120.0, 96.0),
        geometry: defaultGeometry,
      );
      expect(range.isEmpty, isTrue);

      final singularScale = Matrix4.diagonal3Values(0.0, 1.0, 1.0);
      final rangeSingular = GanttCanvasViewportCalculator.calculate(
        transform: singularScale,
        viewportSize: const Size(120.0, 96.0),
        geometry: defaultGeometry,
      );
      expect(rangeSingular.isEmpty, isTrue);
    });

    test('gli indici finali restano sempre nei limiti con viewport enorme', () {
      final range = GanttCanvasViewportCalculator.calculate(
        transform: Matrix4.identity(),
        viewportSize: const Size(5000.0, 5000.0),
        geometry: defaultGeometry,
      );

      expect(range.isEmpty, isFalse);
      expect(range.firstDay, greaterThanOrEqualTo(0));
      expect(
        range.lastDayInclusive,
        lessThanOrEqualTo(defaultGeometry.dayCount - 1),
      );
      expect(range.firstSlot, greaterThanOrEqualTo(0));
      expect(
        range.lastSlotInclusive,
        lessThanOrEqualTo(defaultGeometry.slotCount - 1),
      );

      expect(range.firstDay, equals(0));
      expect(range.lastDayInclusive, equals(defaultGeometry.dayCount - 1));
      expect(range.firstSlot, equals(0));
      expect(range.lastSlotInclusive, equals(defaultGeometry.slotCount - 1));
    });

    test('debugSummary include prefisso [GANTT_VIEWPORT]', () {
      final range = GanttCanvasViewportCalculator.calculate(
        transform: Matrix4.identity(),
        viewportSize: const Size(120.0, 96.0),
        geometry: defaultGeometry,
      );
      expect(range.debugSummary(), startsWith('[GANTT_VIEWPORT]'));
      expect(range.debugSummary(), contains('days='));
      expect(range.debugSummary(), contains('slots='));
      expect(range.debugSummary(), contains('rect='));

      const emptyRange = GanttCanvasVisibleRange.empty();
      expect(emptyRange.debugSummary(), equals('[GANTT_VIEWPORT] empty'));
    });
  });
}
