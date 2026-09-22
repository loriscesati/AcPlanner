// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ac_planner/models/planner_models.dart';
import 'package:ac_planner/widgets/gantt/gantt_layout_engine.dart';

void main() {
  test('Benchmark and Golden capture of GanttLayoutEngine', () {
    // Generate ~200 tasks across 31 days
    final tasks = List.generate(
      200,
      (i) => TaskModel(
        id: 'Task_$i',
        wJ: (i % 5 + 1) * 8.0,
        dueDate: '2026-05-30',
        priorita: (i % 3) + 1,
        progressReal: (i % 4) * 0.25,
        isCompletedReal: (i % 4) == 3,
      ),
    );

    final schedule = <ScheduleEntry>[];
    final baseDate = DateTime(2026, 5, 1);
    for (int day = 0; day < 31; day++) {
      final date = baseDate.add(Duration(days: day));
      if (date.weekday >= 6) continue; // weekend
      // 10 technicians per day working on tasks
      for (int tech = 1; tech <= 10; tech++) {
        final taskIndex = ((day * 7) + tech) % 200;
        schedule.add(
          ScheduleEntry(
            date: date,
            technicianId: '$tech',
            taskId: 'Task_$taskIndex',
            hours: 8.0,
            progressReal: tasks[taskIndex].progressReal,
            isCompletedReal: tasks[taskIndex].isCompletedReal,
          ),
        );
      }
    }

    final modifiers = <DateTime, DayCapacityModifiers>{};

    // Warm-up
    GanttLayoutEngine.calculate(
      tasks: tasks,
      schedule: schedule,
      nMax: 10,
      modifiers: modifiers,
    );

    // Measure time
    final stopwatch = Stopwatch()..start();
    const iterations = 20;
    late GanttLayoutResult lastResult;
    for (int it = 0; it < iterations; it++) {
      lastResult = GanttLayoutEngine.calculate(
        tasks: tasks,
        schedule: schedule,
        nMax: 10,
        modifiers: modifiers,
      );
    }
    stopwatch.stop();

    final avgTimeUs = stopwatch.elapsedMicroseconds / iterations;
    final avgTimeMs = stopwatch.elapsedMilliseconds / iterations;
    print(
      '[BENCHMARK_BEFORE] 200 tasks, 31 days: ${avgTimeMs.toStringAsFixed(2)} ms (${avgTimeUs.toStringAsFixed(0)} us)',
    );

    // Serialize layout to check golden equivalence
    final layoutMap = {
      'totalCols': lastResult.totalCols,
      'days': lastResult.days
          .map(
            (d) => {
              'date': d.date.toIso8601String(),
              'cells': d.cells
                  .map(
                    (c) => {
                      'colIndex': c.colIndex,
                      'type': c.type.name,
                      'taskId': c.taskId,
                      'hours': c.hours,
                      'techId': c.techId,
                      'hasTop': c.hasTop,
                      'hasBottom': c.hasBottom,
                      'hasLeft': c.hasLeft,
                      'hasRight': c.hasRight,
                      'pauseAfter': c.pauseAfter,
                      'resumeBefore': c.resumeBefore,
                      'progress': c.progress,
                      'isCompletedReal': c.isCompletedReal,
                    },
                  )
                  .toList(),
            },
          )
          .toList(),
      'taskEndCoords': lastResult.taskEndCoordinates.map(
        (k, v) => MapEntry(k, [v.$1, v.$2]),
      ),
    };

    final jsonStr = jsonEncode(layoutMap);
    print(
      '[GOLDEN_LENGTH] serialized length: ${jsonStr.length} chars, hash: ${jsonStr.hashCode}',
    );

    final goldenFile = File('test/golden_gantt_layout.json');
    if (!goldenFile.existsSync()) {
      goldenFile.writeAsStringSync(jsonStr);
      print('[GOLDEN_SAVED] Saved baseline to test/golden_gantt_layout.json');
    } else {
      final expectedJson = goldenFile.readAsStringSync();
      expect(
        jsonStr,
        equals(expectedJson),
        reason: 'Gantt layout result MUST match golden JSON byte-for-byte!',
      );
      print('[GOLDEN_VERIFIED] Matches golden JSON byte-for-byte!');
    }
  });
}
