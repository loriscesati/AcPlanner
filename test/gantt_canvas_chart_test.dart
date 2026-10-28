import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ac_planner/state/drafting_state.dart';
import 'package:ac_planner/widgets/gantt/gantt_canvas_chart.dart';
import 'package:ac_planner/widgets/gantt/gantt_canvas_constants.dart';
import 'package:ac_planner/widgets/gantt/gantt_layout_engine.dart';
import 'package:ac_planner/widgets/gantt/gantt_tasks_painter.dart';

Widget _buildHost({
  int dayCount = 10,
  int slotCount = 5,
  double technicianColumnWidth = 60.0,
  Set<int> monthSeparatorRows = const {3, 7},
  ColorScheme colorScheme = const ColorScheme.light(),
  Size? parentSize,
  Key? chartKey,
  DraftingState? draftingState,
  GanttLayoutResult? layout,
}) {
  Widget content = GanttCanvasChart(
    key: chartKey,
    dayCount: dayCount,
    slotCount: slotCount,
    technicianColumnWidth: technicianColumnWidth,
    monthSeparatorRows: monthSeparatorRows,
    colorScheme: colorScheme,
    draftingState: draftingState,
    layout: layout,
  );

  if (parentSize != null) {
    content = SizedBox(
      width: parentSize.width,
      height: parentSize.height,
      child: content,
    );
  }

  return MaterialApp(
    theme: ThemeData(colorScheme: colorScheme),
    home: Scaffold(body: content),
  );
}

Finder _findChartCustomPaints() {
  return find.descendant(
    of: find.byType(GanttCanvasChart),
    matching: find.byType(CustomPaint),
  );
}

Finder _findChartRepaintBoundaries() {
  return find.descendant(
    of: find.byType(GanttCanvasChart),
    matching: find.byType(RepaintBoundary),
  );
}

void main() {
  group('GanttCanvasChart mounting and structure', () {
    testWidgets(
      'il widget monta senza eccezioni con parametri validi standard',
      (tester) async {
        await tester.pumpWidget(
          _buildHost(
            dayCount: 10,
            slotCount: 5,
            technicianColumnWidth: 60.0,
            monthSeparatorRows: const {2, 6},
          ),
        );

        expect(find.byType(GanttCanvasChart), findsOneWidget);
        expect(find.byType(LayoutBuilder), findsOneWidget);
        expect(_findChartCustomPaints(), findsNWidgets(2));
      },
    );

    testWidgets(
      'esistono due RepaintBoundary distinti che contengono direttamente i CustomPaint renderer (Background e Tasks)',
      (tester) async {
        await tester.pumpWidget(
          _buildHost(parentSize: const Size(400.0, 300.0)),
        );

        final repaintBoundaryFinder = _findChartRepaintBoundaries();
        expect(repaintBoundaryFinder, findsNWidgets(2));

        final customPaintInsideBoundary = find.descendant(
          of: repaintBoundaryFinder,
          matching: find.byType(CustomPaint),
        );
        expect(customPaintInsideBoundary, findsNWidgets(2));

        for (final element in tester.widgetList<CustomPaint>(customPaintInsideBoundary)) {
          expect(element.child, isNull);
        }
      },
    );

    testWidgets(
      'i CustomPaint ricevono una Size uguale ai vincoli del parent e non geometry.worldSize',
      (tester) async {
        const parentSize = Size(400.0, 300.0);
        const expectedWorldSize = Size(
          5 * 60.0,
          10 * GanttCanvasConstants.dayRowHeight,
        );

        await tester.pumpWidget(_buildHost(parentSize: parentSize));

        final paints = _findChartCustomPaints();
        expect(paints, findsNWidgets(2));

        for (final element in tester.widgetList<CustomPaint>(paints)) {
          expect(element.size, equals(parentSize));
          expect(element.size, isNot(equals(expectedWorldSize)));
        }

        final RenderBox renderBox = tester.renderObject(paints.first);
        expect(renderBox.size, equals(parentSize));
        expect(renderBox.size, isNot(equals(expectedWorldSize)));
      },
    );

    testWidgets('viewport molto piccola monta senza eccezioni', (tester) async {
      await tester.pumpWidget(_buildHost(parentSize: const Size(10.0, 10.0)));

      expect(find.byType(GanttCanvasChart), findsOneWidget);
      expect(_findChartCustomPaints(), findsNWidgets(2));

      final RenderBox renderBox = tester.renderObject(_findChartCustomPaints().first);
      expect(renderBox.size, equals(const Size(10.0, 10.0)));
    });

    testWidgets(
      'dayCount=0 monta senza eccezioni e painter gestisce range vuoto',
      (tester) async {
        await tester.pumpWidget(
          _buildHost(
            dayCount: 0,
            slotCount: 5,
            monthSeparatorRows: const {},
            parentSize: const Size(300.0, 200.0),
          ),
        );

        expect(find.byType(GanttCanvasChart), findsOneWidget);
        expect(_findChartCustomPaints(), findsNWidgets(2));
      },
    );

    testWidgets(
      'slotCount=0 monta senza eccezioni e painter gestisce range vuoto',
      (tester) async {
        await tester.pumpWidget(
          _buildHost(
            dayCount: 10,
            slotCount: 0,
            monthSeparatorRows: const {},
            parentSize: const Size(300.0, 200.0),
          ),
        );

        expect(find.byType(GanttCanvasChart), findsOneWidget);
        expect(_findChartCustomPaints(), findsNWidgets(2));
      },
    );

    testWidgets(
      'modifica di technicianColumnWidth via rebuild aggiorna senza eccezioni',
      (tester) async {
        await tester.pumpWidget(
          _buildHost(
            technicianColumnWidth: 60.0,
            parentSize: const Size(300.0, 200.0),
          ),
        );

        expect(_findChartCustomPaints(), findsNWidgets(2));

        // Rebuild con colWidth aumentato
        await tester.pumpWidget(
          _buildHost(
            technicianColumnWidth: 85.0,
            parentSize: const Size(300.0, 200.0),
          ),
        );

        expect(_findChartCustomPaints(), findsNWidgets(2));

        final state = tester.state<GanttCanvasChartState>(
          find.byType(GanttCanvasChart),
        );
        expect(state.debugSummary(), contains('colWidth=85.0'));
      },
    );

    testWidgets(
      'modifica di monthSeparatorRows via rebuild aggiorna senza eccezioni',
      (tester) async {
        await tester.pumpWidget(
          _buildHost(
            monthSeparatorRows: const {2},
            parentSize: const Size(300.0, 200.0),
          ),
        );

        expect(_findChartCustomPaints(), findsNWidgets(2));

        // Rebuild con separatori aggiornati
        await tester.pumpWidget(
          _buildHost(
            monthSeparatorRows: const {4, 7},
            parentSize: const Size(300.0, 200.0),
          ),
        );

        expect(_findChartCustomPaints(), findsNWidgets(2));
      },
    );

    testWidgets('debugSummary riporta correttamente metriche e viewport size', (
      tester,
    ) async {
      const parentSize = Size(500.0, 350.0);
      await tester.pumpWidget(
        _buildHost(
          dayCount: 12,
          slotCount: 6,
          technicianColumnWidth: 70.0,
          parentSize: parentSize,
        ),
      );

      final state = tester.state<GanttCanvasChartState>(
        find.byType(GanttCanvasChart),
      );
      final summary = state.debugSummary();

      expect(summary, startsWith('[GANTT_CANVAS_CHART]'));
      expect(summary, contains('days=12'));
      expect(summary, contains('slots=6'));
      expect(summary, contains('colWidth=70.0'));
      expect(summary, contains('viewport=Size(500.0, 350.0)'));
    });

    test('GanttTasksPainter shouldRepaint rileva modifiche a sourceSelection', () {
      final layout = GanttLayoutResult(
        days: [
          GanttDayLayout(
            date: DateTime(2026, 10, 13),
            cells: [
              GanttCellLayout(
                colIndex: 0,
                type: GanttCellType.task,
                taskId: 'T-101',
              ),
            ],
          ),
        ],
        totalCols: 1,
      );

      final painter1 = GanttTasksPainter(
        layout: layout,
        colWidth: 60.0,
        rowHeight: 48.0,
        selectedTaskId: null,
        selectedCells: const {},
        colorScheme: const ColorScheme.light(),
        sourceSelection: null,
      );

      final painter2 = GanttTasksPainter(
        layout: layout,
        colWidth: 60.0,
        rowHeight: 48.0,
        selectedTaskId: null,
        selectedCells: const {},
        colorScheme: const ColorScheme.light(),
        sourceSelection: DraftSelection(
          taskId: 'T-101',
          selectedDays: {DateTime(2026, 10, 13)},
        ),
      );

      expect(painter2.shouldRepaint(painter1), isTrue);
      expect(painter1.shouldRepaint(painter1), isFalse);
    });

    test('GanttTasksPainter shouldRepaint rileva modifiche a targetSelections', () {
      final layout = GanttLayoutResult(
        days: [
          GanttDayLayout(
            date: DateTime(2026, 10, 13),
            cells: [
              GanttCellLayout(
                colIndex: 0,
                type: GanttCellType.task,
                taskId: 'T-101',
              ),
            ],
          ),
        ],
        totalCols: 1,
      );

      final painter1 = GanttTasksPainter(
        layout: layout,
        colWidth: 60.0,
        rowHeight: 48.0,
        selectedTaskId: null,
        selectedCells: const {},
        colorScheme: const ColorScheme.light(),
        targetSelections: const [],
      );

      final painter2 = GanttTasksPainter(
        layout: layout,
        colWidth: 60.0,
        rowHeight: 48.0,
        selectedTaskId: null,
        selectedCells: const {},
        colorScheme: const ColorScheme.light(),
        targetSelections: [
          DraftSelection(
            taskId: 'T-102',
            selectedDays: {DateTime(2026, 10, 13)},
          ),
        ],
      );

      expect(painter2.shouldRepaint(painter1), isTrue);
      expect(painter1.shouldRepaint(painter1), isFalse);
    });

    test('GanttTasksPainter shouldRepaint rileva modifiche a pendingOverrides', () {
      final layout = GanttLayoutResult(
        days: [
          GanttDayLayout(
            date: DateTime(2026, 10, 13),
            cells: [
              GanttCellLayout(
                colIndex: 0,
                type: GanttCellType.task,
                taskId: 'T-101',
              ),
            ],
          ),
        ],
        totalCols: 1,
      );

      final painter1 = GanttTasksPainter(
        layout: layout,
        colWidth: 60.0,
        rowHeight: 48.0,
        selectedTaskId: null,
        selectedCells: const {},
        colorScheme: const ColorScheme.light(),
        pendingOverrides: const [],
      );

      final painter2 = GanttTasksPainter(
        layout: layout,
        colWidth: 60.0,
        rowHeight: 48.0,
        selectedTaskId: null,
        selectedCells: const {},
        colorScheme: const ColorScheme.light(),
        pendingOverrides: [
          DraftOverride(
            taskId: 'T-101',
            originalDays: {DateTime(2026, 10, 13)},
            deltaDays: 1,
            deltaLanes: 0,
          ),
        ],
      );

      expect(painter2.shouldRepaint(painter1), isTrue);
      expect(painter1.shouldRepaint(painter1), isFalse);
    });
  });

  group('GanttCanvasChart Layering & Routing Architetturale', () {
    final layout = GanttLayoutResult(
      days: [
        GanttDayLayout(
          date: DateTime(2026, 10, 13),
          cells: [
            GanttCellLayout(
              colIndex: 0,
              type: GanttCellType.task,
              taskId: 'TASK-1',
            ),
          ],
        ),
      ],
      totalCols: 1,
    );

    testWidgets(
      'Test Layering (A riposo): esattamente due layer sovrapposti nello Stack quando isDraftMode == false',
      (tester) async {
        final draftingState = DraftingState();
        draftingState.setDraftMode(false);

        await tester.pumpWidget(
          _buildHost(
            draftingState: draftingState,
            layout: layout,
            parentSize: const Size(400.0, 300.0),
          ),
        );

        // Asserisce che ci siano esattamente due layer sovrapposti (RepaintBoundary e CustomPaint)
        final boundaries = _findChartRepaintBoundaries();
        final paints = _findChartCustomPaints();

        expect(boundaries, findsNWidgets(2));
        expect(paints, findsNWidgets(2));

        // Entrambi i layer occupano l'intero stack tramite Positioned.fill
        final positionedFills = tester.widgetList<Positioned>(
          find.descendant(
            of: find.byType(Stack),
            matching: find.byType(Positioned),
          ),
        ).where(
          (p) => p.left == 0.0 && p.top == 0.0 && p.right == 0.0 && p.bottom == 0.0,
        );
        expect(positionedFills.length, greaterThanOrEqualTo(2));
      },
    );

  });
}

