import '../../core/app_logger.dart';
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
  final int spanCols;
  final GanttCellType type;
  final String? taskId;
  final double? hours;
  final String? techId;
  final String? absenceLabel;
  final String? errorMsg;
  final bool isFirstDay;
  final bool isLastDay;
  final bool showCompletionBorder;

  GanttCellLayout({
    required this.colIndex,
    required this.spanCols,
    required this.type,
    this.taskId,
    this.hours,
    this.techId,
    this.absenceLabel,
    this.errorMsg,
    this.isFirstDay = false,
    this.isLastDay = false,
    this.showCompletionBorder = false,
  });

  GanttCellLayout copyWith({
    int? colIndex,
    int? spanCols,
    GanttCellType? type,
    String? taskId,
    double? hours,
    String? techId,
    String? absenceLabel,
    String? errorMsg,
    bool? isFirstDay,
    bool? isLastDay,
    bool? showCompletionBorder,
  }) => GanttCellLayout(
    colIndex: colIndex ?? this.colIndex,
    spanCols: spanCols ?? this.spanCols,
    type: type ?? this.type,
    taskId: taskId ?? this.taskId,
    hours: hours ?? this.hours,
    techId: techId ?? this.techId,
    absenceLabel: absenceLabel ?? this.absenceLabel,
    errorMsg: errorMsg ?? this.errorMsg,
    isFirstDay: isFirstDay ?? this.isFirstDay,
    isLastDay: isLastDay ?? this.isLastDay,
    showCompletionBorder: showCompletionBorder ?? this.showCompletionBorder,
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

  GanttLayoutResult({required this.days, required this.totalCols});
}

class GanttLayoutEngine {
  /// Trasforma i formatted_results del backend in un layout strutturato per il Gantt TableView.
  GanttLayoutResult compute({
    required List<Map<String, dynamic>> formattedResults,
    required int nMax,
    required Map<DateTime, List<AbsenceCell>> absencesByDay,
  }) {
    final List<GanttDayLayout> days = [];

    for (final dayData in formattedResults) {
      final dateStr = dayData['date'] as String?;
      if (dateStr == null) continue;

      final date = DateTime.parse(dateStr);
      final rawSlots = dayData['slots'] as List?;
      final List slots = rawSlots ?? [];

      if (slots.length > nMax) {
        AppLogger.warn(
          'GANTT',
          "slots.length (${slots.length}) > nMax ($nMax) on $dateStr. Truncating.",
        );
      }

      final List<GanttCellLayout> cells = [];
      final dayAbsences = absencesByDay[date] ?? [];
      int absenceIdx = 0;

      for (int i = 0; i < nMax; i++) {
        // Defensive Indexing (Padding)
        final slotData = i < slots.length ? slots[i] : null;

        if (slotData != null && slotData is List && slotData.isNotEmpty) {
          // Lane i ha dei task
          for (final taskObj in slotData) {
            final tid = taskObj['task_id']?.toString();
            final hours = (taskObj['hours'] as num?)?.toDouble() ?? 0.0;
            final techId = taskObj['tech']?.toString();
            final isTaskCompleted = taskObj['is_completed_real'] ?? false;

            if (tid == null && hours > 0) {
              // Task malformato: ID nullo ma ore presenti
              cells.add(
                GanttCellLayout(
                  colIndex: i,
                  spanCols: 1,
                  type: GanttCellType.error,
                  errorMsg: "ID Task mancante",
                  hours: hours,
                ),
              );
              continue;
            }

            cells.add(
              GanttCellLayout(
                colIndex: i,
                spanCols: 1,
                type: tid == null ? GanttCellType.nullSlot : GanttCellType.task,
                taskId: tid,
                hours: hours,
                techId: techId,
                isFirstDay: false,
                isLastDay: false,
                showCompletionBorder: isTaskCompleted,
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
                spanCols: 1,
                type: abs.type,
                techId: abs.techId,
                absenceLabel: abs.label,
              ),
            );
          } else {
            cells.add(
              GanttCellLayout(
                colIndex: i,
                spanCols: 1,
                type: GanttCellType.nullSlot,
              ),
            );
          }
        }
      }

      cells.sort((a, b) => a.colIndex.compareTo(b.colIndex));

      // STEP 6: Ottimizzazione spanCols per task contigui (Span Merging)
      final List<GanttCellLayout> mergedCells = [];
      for (final cell in cells) {
        if (mergedCells.isEmpty ||
            cell.type != GanttCellType.task ||
            cell.taskId == null ||
            cell.taskId != mergedCells.last.taskId) {
          mergedCells.add(cell);
        } else {
          final lastCell = mergedCells.last;
          if (cell.colIndex == lastCell.colIndex + lastCell.spanCols) {
            mergedCells[mergedCells.length - 1] = lastCell.copyWith(
              spanCols: lastCell.spanCols + 1,
            );
          } else {
            mergedCells.add(cell);
          }
        }
      }

      int totalSpanCols = 0;
      for (final c in mergedCells) {
        totalSpanCols += c.spanCols;
      }
      assert(
        totalSpanCols == nMax,
        'Total spanCols ($totalSpanCols) must be equal to nMax ($nMax)',
      );

      final logStr = mergedCells
          .map((c) => '${c.taskId ?? c.type.name}x${c.spanCols}')
          .join(', ');
      AppLogger.trace('GANTT', 'MERGE day=$dateStr: [$logStr]');

      days.add(GanttDayLayout(date: date, cells: mergedCells));
    }

    // POST-PROCESSING: Calcolo column-aware di isFirstDay e isLastDay
    // Un task è "FirstDay" se nel giorno lavorabile precedente più vicino
    // la stessa colonna NON contiene lo stesso taskId.
    // Un task è "LastDay" se nel giorno lavorabile successivo più vicino
    // la stessa colonna NON contiene lo stesso taskId.
    // Questo garantisce connessioni visive corrette attraverso i weekend
    // e previene false connessioni tra task diversi in colonne diverse.

    for (int i = 0; i < days.length; i++) {
      final currentDay = days[i];

      for (int j = 0; j < currentDay.cells.length; j++) {
        final cell = currentDay.cells[j];
        if (cell.taskId == null) continue;
        final tid = cell.taskId!;
        final col = cell.colIndex;

        // Ricerca all'indietro per isFirstDay
        bool isFirstDay = true;
        for (int k = i - 1; k >= 0; k--) {
          final dayK = days[k];
          if (!isWorkableDay(dayK)) continue;
          // Trovato il giorno lavorabile precedente più vicino:
          // controlla se la colonna `col` contiene `tid`
          final hasMatch = dayK.cells.any(
            (c) => c.colIndex == col && c.taskId == tid,
          );
          isFirstDay = !hasMatch;
          break;
        }

        // Ricerca in avanti per isLastDay
        bool isLastDay = true;
        for (int k = i + 1; k < days.length; k++) {
          final dayK = days[k];
          if (!isWorkableDay(dayK)) continue;
          // Trovato il giorno lavorabile successivo più vicino:
          // controlla se la colonna `col` contiene `tid`
          final hasMatch = dayK.cells.any(
            (c) => c.colIndex == col && c.taskId == tid,
          );
          isLastDay = !hasMatch;
          break;
        }

        days[i].cells[j] = cell.copyWith(
          isFirstDay: isFirstDay,
          isLastDay: isLastDay,
          showCompletionBorder: isLastDay && cell.showCompletionBorder,
        );
      }
    }

    return GanttLayoutResult(days: days, totalCols: nMax);
  }

  // Public: used by gantt_chart.dart
  bool isWorkableDay(GanttDayLayout day) {
    // Un giorno è "lavorativo" ai fini della logica di continuità se:
    // 1. Non è weekend (SAB/DOM)
    // 2. Oppure ha degli straordinari (visualizzati come task cells)
    // 3. E non è una chiusura aziendale
    final isWeekend = day.date.weekday >= 6;
    final hasTasks = day.cells.any((c) => c.type == GanttCellType.task);
    final isClosed = day.cells.any((c) => c.type == GanttCellType.companyClose);

    if (isClosed && !hasTasks) return false;
    if (isWeekend && !hasTasks) return false;

    return true;
  }

  /// Calcola i segmenti di celle selezionate per un task attraverso più giorni.
  /// Ritorna un Set di coppie (dayIndex, colIndex).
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
      (c) => c.colIndex <= tapCol && c.colIndex + c.spanCols > tapCol,
      orElse: () =>
          GanttCellLayout(colIndex: -1, spanCols: 0, type: GanttCellType.error),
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

    // No-Gap active if PreemptionLock=true OR Wj >= 48h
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
      // CASO A: Contiguous segment containing clickedDate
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
      // CASO B: All occurrences in the month
      targetIndices = sortedIndices;
    }

    final Set<(int, int)> block = {};
    // Collect cells
    for (final idx in targetIndices) {
      final cells = taskDayMap[idx]!;
      for (final cell in cells) {
        for (int s = 0; s < cell.spanCols; s++) {
          block.add((idx, cell.colIndex + s));
        }
      }
    }

    return block;
  }
}
