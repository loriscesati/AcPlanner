import 'package:flutter_test/flutter_test.dart';
import 'package:ac_planner/widgets/gantt/gantt_layout_engine.dart';

void main() {
  group('GanttLayoutEngine Tests', () {
    final engine = GanttLayoutEngine();

    test('task mantiene posizione colonna ma span e adiacenze orizzontali sono calcolate', () {
      final result = engine.compute(GanttInputModel(
        formattedResults: [
          {'date': '2024-05-01', 'slots': [
            {'task_id': 'A', 'hours': 6.0, 'tech': '1'},
            {'task_id': 'A', 'hours': 6.0, 'tech': '2'},
            {'task_id': 'A', 'hours': 6.0, 'tech': '3'},
          ]},
          {'date': '2024-05-02', 'slots': [
            {'task_id': 'A', 'hours': 6.0, 'tech': '1'},
          ]},
        ],
        nMax: 4,
        absencesByDay: const {},
      ));
      
      final day1A0 = result.days[0].cells.firstWhere((c) => c.taskId == 'A' && c.colIndex == 0);
      final day1A1 = result.days[0].cells.firstWhere((c) => c.taskId == 'A' && c.colIndex == 1);
      final day1A2 = result.days[0].cells.firstWhere((c) => c.taskId == 'A' && c.colIndex == 2);
      final day2A = result.days[1].cells.firstWhere((c) => c.taskId == 'A');
      
      expect(day1A0.colIndex, 0);
      expect(day2A.colIndex, 0);
      
      // Verifica adiacenze orizzontali per il giorno 1
      expect(day1A0.hasRight, true);
      expect(day1A1.hasLeft, true);
      expect(day1A1.hasRight, true);
      expect(day1A2.hasLeft, true);
      expect(day1A2.hasRight, false);
    });

    test('task nuova va dopo le task già viste', () {
      final result = engine.compute(GanttInputModel(
        formattedResults: [
          {'date': '2024-05-01', 'slots': [
            {'task_id': 'A', 'hours': 6.0, 'tech': '1'},
          ]},
          {'date': '2024-05-02', 'slots': [
            {'task_id': 'A', 'hours': 6.0, 'tech': '1'},
            {'task_id': 'NEW', 'hours': 6.0, 'tech': '2'},
          ]},
        ],
        nMax: 4,
        absencesByDay: const {},
      ));
      
      final day2CellA = result.days[1].cells.firstWhere((c) => c.taskId == 'A');
      final day2CellNew = result.days[1].cells.firstWhere((c) => c.taskId == 'NEW');
      
      expect(day2CellA.colIndex, 0);   // A mantiene col0
      expect(day2CellNew.colIndex, 1); // NEW va dopo A
    });

    test('adiacenze verticali corrette', () {
      final result = engine.compute(GanttInputModel(
        formattedResults: [
          {'date': '2024-05-01', 'slots': [
            {'task_id': 'A', 'hours': 6.0, 'tech': '1'},
          ]},
          {'date': '2024-05-02', 'slots': [
            {'task_id': 'A', 'hours': 6.0, 'tech': '1'},
          ]},
        ],
        nMax: 4,
        absencesByDay: const {},
      ));
      
      final day1A = result.days[0].cells.firstWhere((c) => c.taskId == 'A');
      final day2A = result.days[1].cells.firstWhere((c) => c.taskId == 'A');
      
      expect(day1A.hasBottom, true);
      expect(day1A.hasTop, false);
      expect(day2A.hasTop, true);
      expect(day2A.hasBottom, false);
    });

    test('colonne residue diventano nullSlot', () {
      final result = engine.compute(GanttInputModel(
        formattedResults: [
          {'date': '2024-05-01', 'slots': [
            {'task_id': 'A', 'hours': 6.0, 'tech': '1'},
          ]},
        ],
        nMax: 4,
        absencesByDay: const {},
      ));
      
      final cells = result.days[0].cells;
      expect(cells.any((c) => c.type == GanttCellType.task && c.taskId == 'A'), true);
      expect(cells.any((c) => c.type == GanttCellType.nullSlot), true);
    });
  });

  group('GanttLayoutEngine Edge Cases', () {
    final engine = GanttLayoutEngine();

    test('task con span=0 non occupa slot e non causa errori', () {
      final result = engine.compute(GanttInputModel(
        formattedResults: [
          {'date': '2024-05-01', 'slots': []},
        ],
        nMax: 4,
        absencesByDay: const {},
      ));

      final dayLayout = result.days[0];
      expect(dayLayout.cells.length, equals(4));
      // tutti i slot devono essere nullSlot
      expect(dayLayout.cells.every((c) => c.taskId == null), isTrue);
    });

    test('Nmax=1 serializza tutte le task su slot unico', () {
      final result = engine.compute(GanttInputModel(
        formattedResults: [
          {'date': '2024-05-01', 'slots': [{'task_id': 'A'}]},
          {'date': '2024-05-02', 'slots': [{'task_id': 'A'}]},
        ],
        nMax: 1,
        absencesByDay: const {},
      ));

      for (final dayLayout in result.days) {
        expect(dayLayout.cells.length, equals(1));
        expect(dayLayout.cells[0].taskId, equals('A'));
      }
    });

    test('task che scompare lascia nullSlot nella sua colonna', () {
      final result = engine.compute(GanttInputModel(
        formattedResults: [
          {'date': '2024-05-01', 'slots': [
            {'task_id': 'A'},
            {'task_id': 'B'},
          ]},
          {'date': '2024-05-02', 'slots': [
            null, // A scompare
            {'task_id': 'B'},
          ]},
        ],
        nMax: 4,
        absencesByDay: const {},
      ));

      final d1 = result.days[0];
      final colA = d1.cells.indexWhere((c) => c.taskId == 'A');
      expect(colA, equals(0));

      final d2 = result.days[1];
      expect(d2.cells.length, equals(4));
      expect(d2.cells[colA].taskId, isNull);
      expect(d2.cells.any((c) => c.taskId == 'B'), isTrue);
    });

    test('due task adiacenti orizzontalmente non hanno span ma adiacenza', () {
      final nMax = 4;
      final result = engine.compute(GanttInputModel(
        formattedResults: [
          {
            'date': '2024-05-01',
            'slots': [
              {'task_id': 'A'},
              {'task_id': 'A'},
              {'task_id': 'B'},
              {'task_id': 'B'},
            ]
          },
        ],
        nMax: nMax,
        absencesByDay: const {},
      ));

      final cells = result.days[0].cells;
      expect(cells.length, equals(4));

      final cellA0 = cells[0];
      final cellA1 = cells[1];
      final cellB2 = cells[2];
      final cellB3 = cells[3];

      expect(cellA0.taskId, 'A');
      expect(cellA1.taskId, 'A');
      expect(cellB2.taskId, 'B');
      expect(cellB3.taskId, 'B');

      expect(cellA0.hasRight, true);
      expect(cellA1.hasLeft, true);
      expect(cellA1.hasRight, false); // A non tocca B come stesso taskId

      expect(cellB2.hasRight, true);
      expect(cellB3.hasLeft, true);
    });

    test('verifica segnali di pausa e ripresa (pauseAfter e resumeBefore)', () {
      final result = engine.compute(GanttInputModel(
        formattedResults: [
          {'date': '2026-05-01', 'slots': [{'task_id': 'AwayTask_1', 'hours': 8.0}]},
          {'date': '2026-05-02', 'slots': []},
          {'date': '2026-05-03', 'slots': []},
          {'date': '2026-05-04', 'slots': [{'task_id': 'AwayTask_1', 'hours': 8.0}]},
          {'date': '2026-05-05', 'slots': []},
          {'date': '2026-05-06', 'slots': [{'task_id': 'AwayTask_1', 'hours': 8.0}]},
          {'date': '2026-05-07', 'slots': [{'task_id': 'AwayTask_1', 'hours': 8.0}]},
        ],
        nMax: 1,
        absencesByDay: const {},
      ));

      final cFri = result.days[0].cells.firstWhere((c) => c.taskId == 'AwayTask_1');
      final cMon = result.days[3].cells.firstWhere((c) => c.taskId == 'AwayTask_1');
      final cWed = result.days[5].cells.firstWhere((c) => c.taskId == 'AwayTask_1');
      final cThu = result.days[6].cells.firstWhere((c) => c.taskId == 'AwayTask_1');

      expect(cFri.pauseAfter, isFalse);
      expect(cMon.resumeBefore, isFalse);

      expect(cMon.pauseAfter, isTrue);
      expect(cWed.resumeBefore, isTrue);

      expect(cThu.pauseAfter, isFalse);
    });
  });
}
