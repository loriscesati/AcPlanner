import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ac_planner/widgets/gantt/gantt_canvas_chart.dart';
import 'package:ac_planner/widgets/gantt/gantt_canvas_constants.dart';

Widget _buildHost({
  int dayCount = 10,
  int slotCount = 5,
  double technicianColumnWidth = 60.0,
  Set<int> monthSeparatorRows = const {3, 7},
  ColorScheme colorScheme = const ColorScheme.light(),
  Size? parentSize,
  Key? chartKey,
}) {
  Widget content = GanttCanvasChart(
    key: chartKey,
    dayCount: dayCount,
    slotCount: slotCount,
    technicianColumnWidth: technicianColumnWidth,
    monthSeparatorRows: monthSeparatorRows,
    colorScheme: colorScheme,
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

Finder _findChartCustomPaint() {
  return find.descendant(
    of: find.byType(GanttCanvasChart),
    matching: find.byType(CustomPaint),
  );
}

Finder _findChartRepaintBoundary() {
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
        expect(_findChartCustomPaint(), findsOneWidget);
      },
    );

    testWidgets(
      'esiste una RepaintBoundary che contiene direttamente il CustomPaint renderer',
      (tester) async {
        await tester.pumpWidget(
          _buildHost(parentSize: const Size(400.0, 300.0)),
        );

        // Finder del RepaintBoundary all'interno di GanttCanvasChart
        final repaintBoundaryFinder = _findChartRepaintBoundary();
        expect(repaintBoundaryFinder, findsOneWidget);

        // CustomPaint discendente di RepaintBoundary
        final customPaintInsideBoundary = find.descendant(
          of: repaintBoundaryFinder,
          matching: find.byType(CustomPaint),
        );
        expect(customPaintInsideBoundary, findsOneWidget);

        // CustomPaint non deve avere child (renderer puro)
        final CustomPaint customPaintWidget = tester.widget(
          customPaintInsideBoundary,
        );
        expect(customPaintWidget.child, isNull);
      },
    );

    testWidgets(
      'il CustomPaint riceve una Size uguale ai vincoli del parent e non geometry.worldSize',
      (tester) async {
        const parentSize = Size(400.0, 300.0);
        // dayCount = 10 (10 * 48.0 = 480.0 h), slotCount = 5 (5 * 60.0 = 300.0 w)
        // worldSize = Size(300.0, 480.0) != parentSize (Size(400.0, 300.0))
        const expectedWorldSize = Size(
          5 * 60.0,
          10 * GanttCanvasConstants.dayRowHeight,
        );

        await tester.pumpWidget(_buildHost(parentSize: parentSize));

        final RenderBox renderBox = tester.renderObject(
          _findChartCustomPaint(),
        );

        expect(renderBox.size, equals(parentSize));
        expect(renderBox.size, isNot(equals(expectedWorldSize)));

        final CustomPaint customPaintWidget = tester.widget(
          _findChartCustomPaint(),
        );
        expect(customPaintWidget.size, equals(parentSize));
        expect(customPaintWidget.size, isNot(equals(expectedWorldSize)));
      },
    );

    testWidgets('viewport molto piccola monta senza eccezioni', (tester) async {
      await tester.pumpWidget(_buildHost(parentSize: const Size(10.0, 10.0)));

      expect(find.byType(GanttCanvasChart), findsOneWidget);
      expect(_findChartCustomPaint(), findsOneWidget);

      final RenderBox renderBox = tester.renderObject(_findChartCustomPaint());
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
        expect(_findChartCustomPaint(), findsOneWidget);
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
        expect(_findChartCustomPaint(), findsOneWidget);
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

        expect(_findChartCustomPaint(), findsOneWidget);

        // Rebuild con colWidth aumentato
        await tester.pumpWidget(
          _buildHost(
            technicianColumnWidth: 85.0,
            parentSize: const Size(300.0, 200.0),
          ),
        );

        expect(_findChartCustomPaint(), findsOneWidget);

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

        expect(_findChartCustomPaint(), findsOneWidget);

        // Rebuild con separatori aggiornati
        await tester.pumpWidget(
          _buildHost(
            monthSeparatorRows: const {4, 7},
            parentSize: const Size(300.0, 200.0),
          ),
        );

        expect(_findChartCustomPaint(), findsOneWidget);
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
  });
}
