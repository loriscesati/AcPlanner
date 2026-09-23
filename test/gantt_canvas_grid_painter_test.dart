import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ac_planner/widgets/gantt/gantt_canvas_geometry.dart';
import 'package:ac_planner/widgets/gantt/gantt_canvas_grid_painter.dart';
import 'package:ac_planner/widgets/gantt/gantt_canvas_viewport.dart';

class _RgbaPixel {
  final int r;
  final int g;
  final int b;
  final int a;

  const _RgbaPixel(this.r, this.g, this.b, this.a);
}

_RgbaPixel _getPixel(ByteData byteData, int width, int x, int y) {
  final offset = (y * width + x) * 4;
  final r = byteData.getUint8(offset);
  final g = byteData.getUint8(offset + 1);
  final b = byteData.getUint8(offset + 2);
  final a = byteData.getUint8(offset + 3);
  return _RgbaPixel(r, g, b, a);
}

Future<ByteData> _imageToByteData(WidgetTester tester, ui.Image image) async {
  final byteData = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  return byteData!;
}

void main() {
  const testGeometry = GanttCanvasGeometry(
    dayCount: 4,
    slotCount: 3,
    technicianColumnWidth: 60.0,
  );

  const testVisibleRange = GanttCanvasVisibleRange(
    worldRect: Rect.fromLTWH(0, 0, 180.0, 96.0),
    firstDay: 0,
    lastDayInclusive: 1,
    firstSlot: 0,
    lastSlotInclusive: 2,
  );

  const testColorScheme = ColorScheme.light();

  group('GanttCanvasGridPainter shouldRepaint', () {
    test('input identici restituiscono false', () {
      final painterA = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: testVisibleRange,
        colorScheme: testColorScheme,
        monthSeparatorRows: const {1},
      );
      final painterB = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: testVisibleRange,
        colorScheme: testColorScheme,
        monthSeparatorRows: const {1},
      );

      expect(painterA.shouldRepaint(painterB), isFalse);
    });

    test(
      'aggiunta o rimozione di un indice in monthSeparatorRows restituisce true',
      () {
        final painterBase = GanttCanvasGridPainter(
          geometry: testGeometry,
          visibleRange: testVisibleRange,
          colorScheme: testColorScheme,
          monthSeparatorRows: const {1},
        );

        final painterAdded = GanttCanvasGridPainter(
          geometry: testGeometry,
          visibleRange: testVisibleRange,
          colorScheme: testColorScheme,
          monthSeparatorRows: const {1, 2},
        );
        expect(
          painterBase.shouldRepaint(painterAdded),
          isTrue,
          reason: 'Aggiunta di un separatore deve innescare repaint',
        );

        final painterRemoved = GanttCanvasGridPainter(
          geometry: testGeometry,
          visibleRange: testVisibleRange,
          colorScheme: testColorScheme,
          monthSeparatorRows: const {},
        );
        expect(
          painterBase.shouldRepaint(painterRemoved),
          isTrue,
          reason: 'Rimozione di un separatore deve innescare repaint',
        );
      },
    );

    test(
      'insiemi logicamente uguali con ordine di inserimento diverso restituiscono false',
      () {
        // LinkedHashSet preserva l'ordine di iterazione: verifichiamo che l'uguaglianza logica
        // non dipenda dall'ordine con cui gli elementi sono stati inseriti.
        final setOrderA = <int>{1, 2};
        final setOrderB = <int>{2, 1};

        final painterA = GanttCanvasGridPainter(
          geometry: testGeometry,
          visibleRange: testVisibleRange,
          colorScheme: testColorScheme,
          monthSeparatorRows: setOrderA,
        );
        final painterB = GanttCanvasGridPainter(
          geometry: testGeometry,
          visibleRange: testVisibleRange,
          colorScheme: testColorScheme,
          monthSeparatorRows: setOrderB,
        );

        expect(
          painterA.shouldRepaint(painterB),
          isFalse,
          reason:
              'Insiemi con gli stessi elementi devono essere considerati uguali indipendentemente dall ordine',
        );
      },
    );

    test('cambio di geometry restituisce true', () {
      final painterBase = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: testVisibleRange,
        colorScheme: testColorScheme,
        monthSeparatorRows: const {1},
      );

      const modifiedGeometry = GanttCanvasGeometry(
        dayCount: 5,
        slotCount: 3,
        technicianColumnWidth: 60.0,
      );
      final painterDiffGeometry = GanttCanvasGridPainter(
        geometry: modifiedGeometry,
        visibleRange: testVisibleRange,
        colorScheme: testColorScheme,
        monthSeparatorRows: const {1},
      );

      expect(painterBase.shouldRepaint(painterDiffGeometry), isTrue);
    });

    test('cambio di visibleRange restituisce true', () {
      final painterBase = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: testVisibleRange,
        colorScheme: testColorScheme,
        monthSeparatorRows: const {1},
      );

      const shiftedRange = GanttCanvasVisibleRange(
        worldRect: Rect.fromLTWH(0, 48.0, 180.0, 96.0),
        firstDay: 1,
        lastDayInclusive: 2,
        firstSlot: 0,
        lastSlotInclusive: 2,
      );
      final painterDiffRange = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: shiftedRange,
        colorScheme: testColorScheme,
        monthSeparatorRows: const {1},
      );

      expect(painterBase.shouldRepaint(painterDiffRange), isTrue);
    });

    test('cambio di colorScheme restituisce true', () {
      final painterLight = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: testVisibleRange,
        colorScheme: const ColorScheme.light(),
        monthSeparatorRows: const {1},
      );
      final painterDark = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: testVisibleRange,
        colorScheme: const ColorScheme.dark(),
        monthSeparatorRows: const {1},
      );

      expect(painterLight.shouldRepaint(painterDark), isTrue);
    });
  });

  group('GanttCanvasGridPainter rendering', () {
    testWidgets('visibleRange vuoto completa paint() senza eccezioni', (
      tester,
    ) async {
      final painterEmpty = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: const GanttCanvasVisibleRange.empty(),
        colorScheme: testColorScheme,
        monthSeparatorRows: const {1},
      );

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      expect(
        () => painterEmpty.paint(canvas, const Size(180.0, 192.0)),
        returnsNormally,
      );

      final picture = recorder.endRecording();
      final image = picture.toImageSync(180, 192);
      final byteData = await _imageToByteData(tester, image);

      // Nessun pixel deve essere disegnato con visibleRange vuoto (alpha == 0)
      final pixel = _getPixel(byteData, 180, 30, 24);
      expect(pixel.a, equals(0));
    });

    testWidgets(
      'pittura reale campiona colori corretti e clipping esclude righe fuori viewport',
      (tester) async {
        // testGeometry: 4 giorni x 48.0 = 192.0px altezza, 3 slot x 60.0 = 180.0px larghezza
        // testVisibleRange: worldRect [0, 0, 180, 96] -> solo giorni 0 e 1 inclusi
        final painter = GanttCanvasGridPainter(
          geometry: testGeometry,
          visibleRange: testVisibleRange,
          colorScheme: testColorScheme,
          monthSeparatorRows: const {1},
        );

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        painter.paint(canvas, const Size(180.0, 192.0));
        final picture = recorder.endRecording();
        final image = picture.toImageSync(180, 192);
        final byteData = await _imageToByteData(tester, image);

        // 1. Giorno 0 (pari) nel range visibile: y = 24 (centro riga 0), x = 30 (centro slot 0)
        // Riga pari light mode: Color(0xFFF8F8F8)
        final pixelDay0 = _getPixel(byteData, 180, 30, 24);
        expect(pixelDay0.a, equals(255));
        expect(pixelDay0.r, equals(0xF8));
        expect(pixelDay0.g, equals(0xF8));
        expect(pixelDay0.b, equals(0xF8));

        // 2. Giorno 1 (dispari) nel range visibile: y = 72 (centro riga 1), x = 30
        // Riga dispari light mode: Color(0xFFF2F2F2)
        final pixelDay1 = _getPixel(byteData, 180, 30, 72);
        expect(pixelDay1.a, equals(255));
        expect(pixelDay1.r, equals(0xF2));
        expect(pixelDay1.g, equals(0xF2));
        expect(pixelDay1.b, equals(0xF2));

        // 3. Giorno 2 fuori da visibleRange e worldRect (y = 120, x = 30):
        // Deve essere completamente trasparente per clipping ed esecuzione del culling
        final pixelDay2 = _getPixel(byteData, 180, 30, 120);
        expect(
          pixelDay2.a,
          equals(0),
          reason:
              'Pixel in Day 2 deve essere escluso dal clipping del viewport',
        );

        // 4. Giorno 3 fuori da visibleRange e worldRect (y = 168, x = 30):
        final pixelDay3 = _getPixel(byteData, 180, 30, 168);
        expect(
          pixelDay3.a,
          equals(0),
          reason:
              'Pixel in Day 3 deve essere escluso dal clipping del viewport',
        );
      },
    );

    testWidgets('separatore mese spesso viene applicato a coordinate attese', (
      tester,
    ) async {
      // Confrontiamo un rendering senza separatori e uno con separatore su riga 1 (y = 48.0)
      final painterNoSep = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: testVisibleRange,
        colorScheme: testColorScheme,
        monthSeparatorRows: const {},
      );

      final painterWithSep = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: testVisibleRange,
        colorScheme: testColorScheme,
        monthSeparatorRows: const {1},
      );

      final recNoSep = ui.PictureRecorder();
      painterNoSep.paint(Canvas(recNoSep), const Size(180.0, 96.0));
      final bytesNoSep = await _imageToByteData(
        tester,
        recNoSep.endRecording().toImageSync(180, 96),
      );

      final recWithSep = ui.PictureRecorder();
      painterWithSep.paint(Canvas(recWithSep), const Size(180.0, 96.0));
      final bytesWithSep = await _imageToByteData(
        tester,
        recWithSep.endRecording().toImageSync(180, 96),
      );

      // Sulla linea di separazione y = 48, il separatore spesso scurisce il pixel rispetto
      // alla sola linea di griglia sottile (valori RGB minori di intensità)
      final pixelNoSep = _getPixel(bytesNoSep, 180, 90, 48);
      final pixelWithSep = _getPixel(bytesWithSep, 180, 90, 48);

      expect(
        pixelWithSep.r,
        lessThan(pixelNoSep.r),
        reason:
            'Il separatore mese con spessore maggiore deve produrre un pixel più scuro',
      );
    });

    testWidgets(
      'GanttCanvasGridPainter renderizza dentro un widget CustomPaint',
      (tester) async {
        final painter = GanttCanvasGridPainter(
          geometry: testGeometry,
          visibleRange: testVisibleRange,
          colorScheme: testColorScheme,
          monthSeparatorRows: const {1},
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomPaint(
                size: const Size(180.0, 192.0),
                painter: painter,
              ),
            ),
          ),
        );

        expect(find.byType(CustomPaint), findsWidgets);
      },
    );

    test('debugSummary riporta giorni, slot e numero di separatori', () {
      final painter = GanttCanvasGridPainter(
        geometry: testGeometry,
        visibleRange: testVisibleRange,
        colorScheme: testColorScheme,
        monthSeparatorRows: const {1, 3},
      );

      expect(painter.debugSummary(), startsWith('[GANTT_GRID_PAINTER]'));
      expect(painter.debugSummary(), contains('days=0..1'));
      expect(painter.debugSummary(), contains('slots=0..2'));
      expect(painter.debugSummary(), contains('monthSeparators=2'));
    });
  });
}
