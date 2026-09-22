import 'package:flutter/foundation.dart';
import '../../models/planner_models.dart';
import '../../core/date_utils.dart';

/// Modello per le assenze iniettate dal frontend.
class AbsenceCell {
  final String techId;
  final GanttCellType type;
  final String label;

  AbsenceCell({required this.techId, required this.type, required this.label});
}

enum GanttCellType {
  task,
  nullSlot,
  absence,
  holiday,
  demo,
  companyClose,
  error,
}

class GanttCellLayout {
  final int colIndex;
  final GanttCellType type;
  final String? taskId;
  final double? hours;
  final String? techId;
  final String? absenceLabel;
  final String? errorMsg;
  final bool hasTop;
  final bool hasBottom;
  final bool hasLeft;
  final bool hasRight;
  final bool isCompletedReal;
  final double progress;
  final bool pauseAfter;
  final bool resumeBefore;

  GanttCellLayout({
    required this.colIndex,
    required this.type,
    this.taskId,
    this.hours,
    this.techId,
    this.absenceLabel,
    this.errorMsg,
    this.hasTop = false,
    this.hasBottom = false,
    this.hasLeft = false,
    this.hasRight = false,
    this.isCompletedReal = false,
    this.progress = 0.0,
    this.pauseAfter = false,
    this.resumeBefore = false,
  });

  GanttCellLayout copyWith({
    int? colIndex,
    GanttCellType? type,
    String? taskId,
    double? hours,
    String? techId,
    String? absenceLabel,
    String? errorMsg,
    bool? hasTop,
    bool? hasBottom,
    bool? hasLeft,
    bool? hasRight,
    bool? isCompletedReal,
    double? progress,
    bool? pauseAfter,
    bool? resumeBefore,
  }) => GanttCellLayout(
    colIndex: colIndex ?? this.colIndex,
    type: type ?? this.type,
    taskId: taskId ?? this.taskId,
    hours: hours ?? this.hours,
    techId: techId ?? this.techId,
    absenceLabel: absenceLabel ?? this.absenceLabel,
    errorMsg: errorMsg ?? this.errorMsg,
    hasTop: hasTop ?? this.hasTop,
    hasBottom: hasBottom ?? this.hasBottom,
    hasLeft: hasLeft ?? this.hasLeft,
    hasRight: hasRight ?? this.hasRight,
    isCompletedReal: isCompletedReal ?? this.isCompletedReal,
    progress: progress ?? this.progress,
    pauseAfter: pauseAfter ?? this.pauseAfter,
    resumeBefore: resumeBefore ?? this.resumeBefore,
  );
}

class GanttDayLayout {
  final DateTime date;
  final List<GanttCellLayout> cells; // lunghezza variabile (solo anchor cells)

  GanttDayLayout({required this.date, required this.cells});
}

class GanttLayoutResult {
  final List<GanttDayLayout> days;
  final int totalCols;
  final Map<String, (int, int)> taskEndCoordinates;

  GanttLayoutResult({
    required this.days,
    required this.totalCols,
    this.taskEndCoordinates = const {},
  });
}

class GanttInputModel {
  final List<Map<String, dynamic>> formattedResults;
  final int nMax;
  final Map<DateTime, List<AbsenceCell>> absencesByDay;

  const GanttInputModel({
    required this.formattedResults,
    required this.nMax,
    required this.absencesByDay,
  });
}

class GanttLayoutEngine {
  static GanttLayoutResult calculate({
    required List<TaskModel> tasks,
    required List<ScheduleEntry>? schedule,
    required int nMax,
    required Map<DateTime, DayCapacityModifiers> modifiers,
  }) {
    if (schedule == null || schedule.isEmpty) {
      return GanttLayoutResult(days: [], totalCols: nMax);
    }

    final stopwatch = Stopwatch()..start();
    final taskMap = {for (final t in tasks) t.id: t};

    final Map<DateTime, List<ScheduleEntry>> entriesByDate = {};
    for (var entry in schedule) {
      final normalizedDate = DateTime(
        entry.date.year,
        entry.date.month,
        entry.date.day,
      );
      entriesByDate.putIfAbsent(normalizedDate, () => []).add(entry);
    }

    final sortedDates = entriesByDate.keys.toList()..sort();
    if (sortedDates.isEmpty) {
      return GanttLayoutResult(days: [], totalCols: nMax);
    }

    final DateTime startDate = sortedDates.first;
    final DateTime endDate = sortedDates.last;
    final List<DateTime> allDates = [];
    DateTime currentDate = startDate;
    while (!currentDate.isAfter(endDate)) {
      allDates.add(currentDate);
      currentDate = currentDate.add(const Duration(days: 1));
    }

    final List<Map<String, dynamic>> formattedResults = [];
    Map<String, List<int>> mappaCorsieIeri = {};

    for (var date in allDates) {
      final entries = entriesByDate[date] ?? [];
      final int limit = nMax;
      final List<Map<String, dynamic>?> slots = List.filled(limit, null);

      final Map<String, List<ScheduleEntry>> entriesByTask = {};
      for (var entry in entries) {
        entriesByTask.putIfAbsent(entry.taskId, () => []).add(entry);
      }

      final Map<String, List<int>> mappaCorsieOggi = {};
      final Map<String, int> taskFabbisogno = {};
      entriesByTask.forEach((tid, list) {
        taskFabbisogno[tid] = list.length;
      });

      // Fase 1: Ancoraggio (Continuità Visiva)
      entriesByTask.forEach((tid, list) {
        if (mappaCorsieIeri.containsKey(tid)) {
          final indicesIeri = mappaCorsieIeri[tid]!;
          for (final index in indicesIeri) {
            if (index < limit &&
                slots[index] == null &&
                taskFabbisogno[tid]! > 0) {
              final entry = list.removeAt(0);
              final task = taskMap[tid];
              final progressReal = task?.progressReal ?? entry.progressReal;
              final isCompletedReal =
                  task?.isCompletedReal ?? entry.isCompletedReal;

              slots[index] = {
                'task_id': tid,
                'hours': entry.hours,
                'tech': (index + 1).toString(),
                'progress_real': progressReal,
                'is_completed_real': isCompletedReal,
              };
              mappaCorsieOggi.putIfAbsent(tid, () => []).add(index);
              taskFabbisogno[tid] = taskFabbisogno[tid]! - 1;
            }
          }
        }
      });

      // Fase 2: Riempimento Buchi (Fallback)
      taskFabbisogno.forEach((tid, fabbisogno) {
        final list = entriesByTask[tid]!;
        int currentFabbisogno = fabbisogno;
        while (currentFabbisogno > 0 && list.isNotEmpty) {
          int? assignedSlot;
          for (int i = 0; i < limit; i++) {
            if (slots[i] == null) {
              assignedSlot = i;
              break;
            }
          }

          if (assignedSlot == null) {
            break;
          }

          final entry = list.removeAt(0);
          final task = taskMap[tid];
          final progressReal = task?.progressReal ?? entry.progressReal;
          final isCompletedReal =
              task?.isCompletedReal ?? entry.isCompletedReal;

          slots[assignedSlot] = {
            'task_id': tid,
            'hours': entry.hours,
            'tech': (assignedSlot + 1).toString(),
            'progress_real': progressReal,
            'is_completed_real': isCompletedReal,
          };
          mappaCorsieOggi.putIfAbsent(tid, () => []).add(assignedSlot);
          currentFabbisogno--;
        }
      });

      mappaCorsieIeri = mappaCorsieOggi;

      formattedResults.add({
        'date': date.toIso8601String().split('T')[0],
        'slots': slots,
      });
    }

    final absencesByDay = buildAbsencesMap(modifiers, nMax);

    final inputModel = GanttInputModel(
      formattedResults: formattedResults,
      nMax: nMax,
      absencesByDay: absencesByDay,
    );

    final result = GanttLayoutEngine().compute(inputModel);
    stopwatch.stop();
    if (kDebugMode) {
      debugPrint(
        '[GANTT_LAYOUT] buildFromRawSchedule elapsed=${stopwatch.elapsedMicroseconds}us',
      );
    }
    return result;
  }

  static Map<DateTime, List<AbsenceCell>> buildAbsencesMap(
    Map<DateTime, DayCapacityModifiers> modifiers,
    int nMax,
  ) {
    final Map<DateTime, List<AbsenceCell>> absencesByDay = {};
    modifiers.forEach((date, mod) {
      final normalizedDate = DateTime(date.year, date.month, date.day);
      final List<AbsenceCell> dayAbsences = [];

      if (mod.chiusuraAziendale) {
        for (int i = 0; i < nMax; i++) {
          dayAbsences.add(
            AbsenceCell(
              techId: "All",
              type: GanttCellType.companyClose,
              label: "Chiusura",
            ),
          );
        }
      } else {
        for (int i = 0; i < mod.tecnicoIndisponibile; i++) {
          dayAbsences.add(
            AbsenceCell(
              techId: "All",
              type: GanttCellType.absence,
              label: "Assente",
            ),
          );
        }
        for (int i = 0; i < mod.demo; i++) {
          dayAbsences.add(
            AbsenceCell(techId: "All", type: GanttCellType.demo, label: "Demo"),
          );
        }
      }

      if (dayAbsences.isNotEmpty) {
        absencesByDay[normalizedDate] = dayAbsences;
      }
    });
    return absencesByDay;
  }

  static GanttLayoutResult parseGrid(List<dynamic> list) {
    final List<GanttDayLayout> days = [];
    int maxCols = 0;

    for (var dayData in list) {
      if (dayData is! Map) continue;
      final dateStr = dayData['date'] as String;
      final date = DateTime.parse(dateStr);
      final rawCells = dayData['cells'] as List;

      final List<GanttCellLayout> cells = [];
      for (var cellMap in rawCells) {
        if (cellMap is! Map) continue;

        final colIndex = cellMap['colIndex'] as int;
        if (colIndex + 1 > maxCols) {
          maxCols = colIndex + 1;
        }

        final typeStr = cellMap['type'] as String;
        GanttCellType type;
        switch (typeStr) {
          case 'task':
            type = GanttCellType.task;
            break;
          case 'nullSlot':
            type = GanttCellType.nullSlot;
            break;
          case 'absence':
            type = GanttCellType.absence;
            break;
          case 'holiday':
            type = GanttCellType.holiday;
            break;
          case 'demo':
            type = GanttCellType.demo;
            break;
          case 'companyClose':
            type = GanttCellType.companyClose;
            break;
          case 'error':
            type = GanttCellType.error;
            break;
          default:
            type = GanttCellType.nullSlot;
        }

        cells.add(
          GanttCellLayout(
            colIndex: colIndex,
            type: type,
            taskId: cellMap['taskId'] as String?,
            hours: cellMap['hours'] != null
                ? TaskModel.parseAsDouble(cellMap['hours'])
                : null,
            techId: cellMap['techId'] as String?,
            absenceLabel: cellMap['absenceLabel'] as String?,
            errorMsg: cellMap['errorMsg'] as String?,
            hasTop: cellMap['hasTop'] as bool? ?? false,
            hasBottom: cellMap['hasBottom'] as bool? ?? false,
            hasLeft: cellMap['hasLeft'] as bool? ?? false,
            hasRight: cellMap['hasRight'] as bool? ?? false,
            isCompletedReal: cellMap['isCompletedReal'] as bool? ?? false,
            progress: cellMap['progress'] != null
                ? TaskModel.parseAsDouble(cellMap['progress'])
                : 0.0,
            pauseAfter: cellMap['pauseAfter'] as bool? ?? false,
            resumeBefore: cellMap['resumeBefore'] as bool? ?? false,
          ),
        );
      }
      days.add(GanttDayLayout(date: date, cells: cells));
    }

    // Calcola taskEndCoordinates: per ogni task, registra l'ultima cella (r, colIndex)
    final Map<String, (int, int)> taskEndCoords = {};
    for (int r = 0; r < days.length; r++) {
      final currentDay = days[r];
      for (int c = 0; c < currentDay.cells.length; c++) {
        final cell = currentDay.cells[c];
        if (cell.taskId != null && cell.type == GanttCellType.task) {
          taskEndCoords[cell.taskId!] = (r, cell.colIndex);
        }
      }
    }

    return GanttLayoutResult(
      days: days,
      totalCols: maxCols,
      taskEndCoordinates: taskEndCoords,
    );
  }

  /// Trasforma i formatted_results del backend in un layout strutturato per il Gantt TableView.
  GanttLayoutResult compute(GanttInputModel input) {
    final List<GanttDayLayout> days = [];
    final Set<String> completedTaskIds = {};

    // Calcoliamo la larghezza massima per prevenire troncamenti e supportare lo scrolling orizzontale
    int maxCols = input.nMax;
    for (final dayData in input.formattedResults) {
      final rawSlots = dayData['slots'] as List?;
      if (rawSlots != null && rawSlots.length > maxCols) {
        maxCols = rawSlots.length;
      }
    }

    for (final dayData in input.formattedResults) {
      final dateStr = dayData['date'] as String?;
      if (dateStr == null) continue;

      final date = DateTime.parse(dateStr);
      final rawSlots = dayData['slots'] as List?;
      final List slots = rawSlots ?? [];

      final List<GanttCellLayout> cells = [];
      final dayAbsences = input.absencesByDay[date] ?? [];

      int absenceIdx = 0;

      for (int i = 0; i < maxCols; i++) {
        final slotData = i < slots.length ? slots[i] : null;

        if (slotData != null && slotData is Map) {
          // Lane i ha un task (matrice piatta)
          final taskObj = slotData;
          final tid = taskObj['task_id']?.toString();
          final hours = TaskModel.parseAsDouble(taskObj['hours']);
          final techId = taskObj['tech']?.toString();
          final progressReal = TaskModel.parseAsDouble(
            taskObj['progress_real'],
          );
          final isCompletedReal = TaskModel.parseAsBool(
            taskObj['is_completed_real'],
          );

          if (tid != null && progressReal >= 0.99) {
            completedTaskIds.add(tid.normalizedTaskId);
          }

          if (tid == null && hours > 0) {
            cells.add(
              GanttCellLayout(
                colIndex: i,
                type: GanttCellType.error,
                errorMsg: "ID Task mancante",
                hours: hours,
              ),
            );
          } else {
            cells.add(
              GanttCellLayout(
                colIndex: i,
                type: tid == null ? GanttCellType.nullSlot : GanttCellType.task,
                taskId: tid,
                hours: hours,
                techId: techId,
                isCompletedReal: isCompletedReal,
                progress: progressReal,
              ),
            );
          }
        } else {
          // Lane i è vuota (Null o assenza)
          if (absenceIdx < dayAbsences.length) {
            final abs = dayAbsences[absenceIdx++];
            cells.add(
              GanttCellLayout(
                colIndex: i,
                type: abs.type,
                techId: abs.techId,
                absenceLabel: abs.label,
              ),
            );
          } else {
            cells.add(
              GanttCellLayout(colIndex: i, type: GanttCellType.nullSlot),
            );
          }
        }
      }

      cells.sort((a, b) => a.colIndex.compareTo(b.colIndex));

      days.add(GanttDayLayout(date: date, cells: cells));
    }

    // Pre-calcolo workableDays: evita di richiamare isWorkableDay(days[nr]) ripetutamente nel while
    final List<bool> workableDays = List<bool>.generate(
      days.length,
      (idx) => isWorkableDay(days[idx]),
      growable: false,
    );

    // Pre-calcolo taskDayPresence: per ogni taskId l'insieme degli indici di giorno in cui compare una cella di tipo task
    final Map<String, Set<int>> taskDayPresence = {};
    for (int r = 0; r < days.length; r++) {
      for (final cell in days[r].cells) {
        if (cell.taskId != null && cell.type == GanttCellType.task) {
          taskDayPresence.putIfAbsent(cell.taskId!, () => <int>{}).add(r);
        }
      }
    }

    // Calcolo delle adiacenze (hasTop, hasBottom, hasLeft, hasRight) per ogni cella rispetto allo stesso taskId
    for (int r = 0; r < days.length; r++) {
      final currentDay = days[r];
      for (int c = 0; c < currentDay.cells.length; c++) {
        final cell = currentDay.cells[c];
        if (cell.taskId == null || cell.type != GanttCellType.task) continue;
        final tid = cell.taskId!;

        bool hasTop = false;
        if (r > 0) {
          final topCell = _getCellAtRowCol(days, r - 1, cell.colIndex);
          if (topCell != null &&
              topCell.taskId == tid &&
              topCell.type == GanttCellType.task) {
            hasTop = true;
          }
        }

        bool hasBottom = false;
        if (r < days.length - 1) {
          final bottomCell = _getCellAtRowCol(days, r + 1, cell.colIndex);
          if (bottomCell != null &&
              bottomCell.taskId == tid &&
              bottomCell.type == GanttCellType.task) {
            hasBottom = true;
          }
        }

        bool hasLeft = false;
        if (c > 0) {
          final leftCell = currentDay.cells[c - 1];
          if (leftCell.taskId == tid && leftCell.type == GanttCellType.task) {
            hasLeft = true;
          }
        }

        bool hasRight = false;
        if (c < currentDay.cells.length - 1) {
          final rightCell = currentDay.cells[c + 1];
          if (rightCell.taskId == tid && rightCell.type == GanttCellType.task) {
            hasRight = true;
          }
        }

        bool pauseAfter = false;
        if (!hasBottom) {
          int nr = r + 1;
          while (nr < days.length && !workableDays[nr]) {
            nr++;
          }
          if (nr < days.length) {
            final presence = taskDayPresence[tid];
            final hasTaskOnNextWorkable =
                presence != null && presence.contains(nr);
            if (!hasTaskOnNextWorkable) {
              final appearsLater =
                  presence != null && presence.any((dayIdx) => dayIdx > nr);
              if (appearsLater) {
                pauseAfter = true;
              }
            }
          }
        }

        bool resumeBefore = false;
        if (!hasTop) {
          int pr = r - 1;
          while (pr >= 0 && !workableDays[pr]) {
            pr--;
          }
          if (pr >= 0) {
            final presence = taskDayPresence[tid];
            final hasTaskOnPrevWorkable =
                presence != null && presence.contains(pr);
            if (!hasTaskOnPrevWorkable) {
              final appearedEarlier =
                  presence != null && presence.any((dayIdx) => dayIdx < pr);
              if (appearedEarlier) {
                resumeBefore = true;
              }
            }
          }
        }
        days[r].cells[c] = cell.copyWith(
          hasTop: hasTop,
          hasBottom: hasBottom,
          hasLeft: hasLeft,
          hasRight: hasRight,
          pauseAfter: pauseAfter,
          resumeBefore: resumeBefore,
        );
      }
    }

    final Map<String, (int, int)> taskEndCoords = {};
    for (int r = 0; r < days.length; r++) {
      final currentDay = days[r];
      for (int c = 0; c < currentDay.cells.length; c++) {
        final cell = currentDay.cells[c];
        if (cell.taskId != null && cell.type == GanttCellType.task) {
          taskEndCoords[cell.taskId!] = (r, cell.colIndex);
        }
      }
    }
    return GanttLayoutResult(
      days: days,
      totalCols: maxCols,
      taskEndCoordinates: taskEndCoords,
    );
  }

  GanttCellLayout? _getCellAtRowCol(
    List<GanttDayLayout> days,
    int r,
    int colIndex,
  ) {
    if (r < 0 || r >= days.length) return null;
    for (final cell in days[r].cells) {
      if (cell.colIndex == colIndex) return cell;
    }
    return null;
  }

  // Public: used by gantt_chart.dart
  bool isWorkableDay(GanttDayLayout day) {
    final isWeekend = day.date.weekday >= 6;
    final hasTasks = day.cells.any((c) => c.type == GanttCellType.task);
    final isClosed = day.cells.any((c) => c.type == GanttCellType.companyClose);

    if (isClosed && !hasTasks) return false;
    if (isWeekend && !hasTasks) return false;

    return true;
  }

  /// Calcola i segmenti di celle selezionate per un task attraverso più giorni.
  Set<(int, int)> computeBlockCrossSelection({
    required GanttLayoutResult layoutResult,
    required int tapRow,
    required int tapCol,
    required List<TaskModel> tasks,
  }) {
    final days = layoutResult.days;
    if (tapRow < 0 || tapRow >= days.length) return {};

    final day = days[tapRow];
    final cell = day.cells.firstWhere(
      (c) => c.colIndex <= tapCol && c.colIndex >= tapCol, // since cell is 1x1
      orElse: () => GanttCellLayout(colIndex: -1, type: GanttCellType.error),
    );

    if (cell.taskId == null) return {};
    final taskId = cell.taskId!;

    // Find task for business rules
    final baseId = taskId.normalizedTaskId;
    final task = tasks.firstWhere(
      (t) => t.id == baseId,
      orElse: () => tasks.firstWhere(
        (t) => t.id == taskId,
        orElse: () => TaskModel(id: taskId, wJ: 0),
      ),
    );

    final bool noGapActive = task.preemptionLock || task.hours >= 48.0;

    // Map days with task
    final Map<int, List<GanttCellLayout>> taskDayMap = {};
    for (int i = 0; i < days.length; i++) {
      final matchingCells = days[i].cells
          .where((c) => c.taskId == taskId)
          .toList();
      if (matchingCells.isNotEmpty) {
        taskDayMap[i] = matchingCells;
      }
    }

    if (taskDayMap.isEmpty) return {};

    List<int> targetIndices = [];
    final sortedIndices = taskDayMap.keys.toList()..sort();

    if (noGapActive) {
      final clickedIdx = tapRow;

      // Expand backwards
      List<int> segment = [clickedIdx];
      for (int i = clickedIdx - 1; i >= sortedIndices.first; i--) {
        if (taskDayMap.containsKey(i)) {
          segment.add(i);
        } else if (isWorkableDay(days[i])) {
          break; // Gap found
        }
      }
      // Expand forwards
      for (int i = clickedIdx + 1; i <= sortedIndices.last; i++) {
        if (taskDayMap.containsKey(i)) {
          segment.add(i);
        } else if (isWorkableDay(days[i])) {
          break; // Gap found
        }
      }
      targetIndices = segment..sort();
    } else {
      targetIndices = sortedIndices;
    }

    final Set<(int, int)> block = {};
    for (final idx in targetIndices) {
      final cells = taskDayMap[idx]!;
      for (final cell in cells) {
        block.add((idx, cell.colIndex));
      }
    }

    return block;
  }
}
