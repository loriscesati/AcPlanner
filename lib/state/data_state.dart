import 'package:flutter/foundation.dart';
import '../core/app_logger.dart';
import '../models/planner_models.dart';
import '../models/task_validation_model.dart';
import '../models/import_diff_model.dart';
import '../core/failure.dart';
import '../services/excel_parser_service.dart';
import '../services/task_validation_service.dart';
import 'app_config_state.dart';
import 'drafting_state.dart';
import '../core/event_bus.dart';

class DataState extends ChangeNotifier {
  List<String> _headers = [];
  List<TaskModel> _sourceTasks = [];
  List<TaskModel> _tasks = [];
  bool _isSandboxActive = false;
  List<TaskModel> _draftTasks = [];
  bool _isDataLoaded = false;
  bool _isParsing = false;
  final Map<DateTime, DayCapacityModifiers> _modifiers = {};
  Failure? _lastError;
  final Map<String, String?> _validationCache = {};

  // --- Draft State per Resource Management ---
  bool _isDraftModeActive = false;
  final Map<DateTime, DayCapacityModifiers> _draftModifiers = {};
  final List<Map<DateTime, DayCapacityModifiers>> _draftHistory = [];

  // Stati per la mappatura personalizzata delle colonne Excel
  bool _needsColumnMapping = false;
  List<String> _fileHeaders = [];
  String? _pendingFilePath;
  String? Function(dynamic)? _pendingDueDateFormatter;

  // Getters
  List<String> get headers => _headers;
  List<TaskModel> get sourceTasks => _sourceTasks;
  List<TaskModel> get tasks => _isSandboxActive ? _draftTasks : _tasks;
  bool get isSandboxActive => _isSandboxActive;
  bool get isDataLoaded => _isDataLoaded;
  bool get isParsing => _isParsing;
  Map<DateTime, DayCapacityModifiers> get modifiers =>
      _isDraftModeActive ? _draftModifiers : _modifiers;
  bool get canUndoDraft => _isDraftModeActive && _draftHistory.isNotEmpty;
  bool get hasDraftChanges => _isDraftModeActive && _draftModifiers.isNotEmpty;
  Failure? get lastError => _lastError;
  bool get needsColumnMapping => _needsColumnMapping;
  List<String> get fileHeaders => _fileHeaders;

  // Task aggregations and counts
  int get totalTasksCount => tasks.length;
  int get splitTasksCount => tasks.where((t) => t.isSplit).length ~/ 2;
  int get manualModificationsCount => tasks.where((t) => t.isManualModification).length;
  int get fixedTasksCount => tasks.where((t) => t.isFixed).length;
  Set<String> get lockedTaskIds => tasks
      .where((t) => t.isFixed || t.preemptionLock)
      .map((t) => t.id)
      .toSet();

  void loadTasks(List<String> headers, List<TaskModel> tasks) {
    _headers = headers;
    _sourceTasks = List.unmodifiable(tasks);
    _tasks = List.from(tasks);
    _isDataLoaded = true;
    _lastError = null;
    notifyListeners();
  }

  void clearAll() {
    _headers = [];
    _sourceTasks = [];
    _tasks = [];
    _isDataLoaded = false;
    _isParsing = false;
    _modifiers.clear();
    _lastError = null;
    _needsColumnMapping = false;
    _fileHeaders = [];
    _pendingFilePath = null;
    _pendingDueDateFormatter = null;
    notifyListeners();
  }

  void resetMappingState() {
    _needsColumnMapping = false;
    _fileHeaders = [];
    _pendingFilePath = null;
    _pendingDueDateFormatter = null;
    notifyListeners();
  }

  void setLastError(Failure? failure) {
    _lastError = failure;
    notifyListeners();
  }

  void _saveToDraftHistory() {
    if (!_isDraftModeActive) return;
    final Map<DateTime, DayCapacityModifiers> snapshot = {};
    _draftModifiers.forEach((key, val) {
      snapshot[key] = val.clone();
    });
    _draftHistory.add(snapshot);
  }

  void startDraftModifiers() {
    _isDraftModeActive = true;
    _draftModifiers.clear();
    _draftHistory.clear();
    _modifiers.forEach((key, val) {
      _draftModifiers[key] = val.clone();
    });
    notifyListeners();
  }

  void commitDraftModifiers() {
    if (!_isDraftModeActive) return;
    _modifiers.clear();
    _draftModifiers.forEach((key, val) {
      _modifiers[key] = val.clone();
    });
    _isDraftModeActive = false;
    _draftModifiers.clear();
    _draftHistory.clear();
    notifyListeners();
  }

  void rollbackDraftModifiers() {
    if (!_isDraftModeActive) return;
    _isDraftModeActive = false;
    _draftModifiers.clear();
    _draftHistory.clear();
    notifyListeners();
  }

  void undoLastDraftModifier() {
    if (!_isDraftModeActive || _draftHistory.isEmpty) return;
    _draftModifiers.clear();
    _draftModifiers.addAll(_draftHistory.removeLast());
    notifyListeners();
  }

  void clearDraftModifiers() {
    if (!_isDraftModeActive) return;
    _saveToDraftHistory();
    _draftModifiers.clear();
    notifyListeners();
  }

  void updateModifier(DateTime date, CalendarTag tag, bool isIncrement) {
    if (_isDraftModeActive) _saveToDraftHistory();

    final targetModifiers = _isDraftModeActive ? _draftModifiers : _modifiers;
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final mod = targetModifiers.putIfAbsent(
      normalizedDate,
      () => DayCapacityModifiers(),
    );

    if (tag == CalendarTag.chiusuraAziendale) {
      mod.chiusuraAziendale = isIncrement;
      // Se disattiviamo la chiusura aziendale, e non è un fine settimana (sabato/domenica),
      // rimuoviamo lo straordinario per consistenza logica
      if (!isIncrement && date.weekday < 6) {
        mod.straordinario = null;
      }
    } else {
      if (isIncrement) {
        switch (tag) {
          case CalendarTag.tecnicoIndisponibile:
            mod.tecnicoIndisponibile++;
            break;
          case CalendarTag.meccanico:
            mod.meccanico++;
            break;
          case CalendarTag.demo:
            mod.demo++;
            break;
          default:
            break;
        }
      } else {
        switch (tag) {
          case CalendarTag.tecnicoIndisponibile:
            if (mod.tecnicoIndisponibile > 0) mod.tecnicoIndisponibile--;
            break;
          case CalendarTag.meccanico:
            if (mod.meccanico > 0) mod.meccanico--;
            break;
          case CalendarTag.demo:
            if (mod.demo > 0) mod.demo--;
            break;
          default:
            break;
        }
      }
    }

    if (mod.isEmpty) {
      targetModifiers.remove(normalizedDate);
    }
    notifyListeners();
  }

  void updateOvertime(DateTime date, OvertimeConfig? config) {
    if (_isDraftModeActive) _saveToDraftHistory();

    final targetModifiers = _isDraftModeActive ? _draftModifiers : _modifiers;
    final normalizedDate = DateTime(date.year, date.month, date.day);
    if (config == null) {
      if (targetModifiers.containsKey(normalizedDate)) {
        targetModifiers[normalizedDate]!.straordinario = null;
        if (targetModifiers[normalizedDate]!.isEmpty) {
          targetModifiers.remove(normalizedDate);
        }
      }
    } else {
      final mod = targetModifiers.putIfAbsent(
        normalizedDate,
        () => DayCapacityModifiers(),
      );
      mod.straordinario = config;
    }
    notifyListeners();
  }

  void clearModifiers() {
    _modifiers.clear();
    notifyListeners();
  }

  double calculateTotalWorkloadDays(double hMax) {
    return tasks.fold(0.0, (sum, t) {
      final vec = t.calculateRequiredWorkforceVector(hMax: hMax);
      final taskSum = vec.isEmpty ? 0 : vec.reduce((a, b) => a + b);
      return sum + taskSum;
    });
  }

  double calculateTotalCapacityDays({
    required int nMax,
    required DateTime referenceMonth,
  }) {
    final lastDay = DateTime(referenceMonth.year, referenceMonth.month + 1, 0);
    double totalCapacityDays = 0.0;

    for (int day = 1; day <= lastDay.day; day++) {
      final currDate = DateTime(referenceMonth.year, referenceMonth.month, day);
      totalCapacityDays += TaskValidationService.getDailyCapacity(
        currDate,
        nMax,
        _modifiers,
      );
    }
    return totalCapacityDays;
  }

  void _mergeTasks(List<TaskModel> newTasks) {
    if (_tasks.isEmpty) {
      _tasks = newTasks;
      return;
    }
    final List<TaskModel> mergedList = [];
    for (final newT in newTasks) {
      final existingPartA = _tasks.firstWhere(
        (t) => t.id == '${newT.id}_A',
        orElse: () => TaskModel(id: '', wJ: 0),
      );
      final existingPartB = _tasks.firstWhere(
        (t) => t.id == '${newT.id}_B',
        orElse: () => TaskModel(id: '', wJ: 0),
      );

      if (existingPartA.id.isNotEmpty && existingPartB.id.isNotEmpty) {
        final double oldTotalWj = existingPartA.wJ + existingPartB.wJ;
        if ((oldTotalWj - newT.wJ).abs() > 0.01) {
          final double ratio = newT.wJ / oldTotalWj;
          mergedList.add(
            existingPartA.copyWith(
              wJ: existingPartA.wJ * ratio,
              venditore: newT.venditore,
            ),
          );
          mergedList.add(
            existingPartB.copyWith(
              wJ: existingPartB.wJ * ratio,
              venditore: newT.venditore,
            ),
          );
        } else {
          mergedList.add(existingPartA.copyWith(venditore: newT.venditore));
          mergedList.add(existingPartB.copyWith(venditore: newT.venditore));
        }
      } else {
        final existingT = _tasks.firstWhere(
          (t) => t.id == newT.id,
          orElse: () => TaskModel(id: '', wJ: 0),
        );
        if (existingT.id.isNotEmpty) {
          mergedList.add(
            existingT.copyWith(
              wJ: newT.wJ,
              idCommessa: newT.idCommessa,
              idLavorazione: newT.idLavorazione,
              venditore: newT.venditore,
            ),
          );
        } else {
          mergedList.add(newT);
        }
      }
    }
    _tasks = mergedList;
  }

  void loadModifiers(Map<DateTime, DayCapacityModifiers> modifiers) {
    _modifiers.clear();
    _modifiers.addAll(modifiers);
    notifyListeners();
  }

  void updateTaskProperty(
    String taskId,
    TaskModel Function(TaskModel) updater,
  ) {
    final list = _isSandboxActive ? _draftTasks : _tasks;
    final index = list.indexWhere((t) => t.id == taskId);
    if (index != -1) {
      list[index] = updater(list[index]);
      notifyListeners();
    }
  }

  bool _isDayWorkable(DateTime date, {bool isTrasferta = false}) {
    if (isTrasferta) return true;
    final normalized = DateTime(date.year, date.month, date.day);
    final mod = modifiers[normalized];
    if (mod != null && mod.chiusuraAziendale) return false;
    if (mod?.straordinario != null) return true;
    if (date.weekday == DateTime.saturday || date.weekday == DateTime.sunday) {
      return false;
    }
    return true;
  }

  DateTime _advanceWorkableDays(
    DateTime start,
    int deltaDays, {
    bool isTrasferta = false,
  }) {
    DateTime curr = DateTime(start.year, start.month, start.day);

    if (deltaDays > 0) {
      int remaining = deltaDays;
      while (remaining > 0) {
        curr = DateTime(curr.year, curr.month, curr.day + 1);
        if (_isDayWorkable(curr, isTrasferta: isTrasferta)) {
          remaining--;
        }
      }
    } else if (deltaDays < 0) {
      int remaining = -deltaDays;
      while (remaining > 0) {
        curr = DateTime(curr.year, curr.month, curr.day - 1);
        if (_isDayWorkable(curr, isTrasferta: isTrasferta)) {
          remaining--;
        }
      }
    }

    while (!_isDayWorkable(curr, isTrasferta: isTrasferta)) {
      curr = DateTime(curr.year, curr.month, curr.day + 1);
    }

    return curr;
  }

  @visibleForTesting
  DateTime advanceWorkableDays(
    DateTime start,
    int deltaDays, {
    bool isTrasferta = false,
  }) =>
      _advanceWorkableDays(start, deltaDays, isTrasferta: isTrasferta);

  int _computeTaskDurationDays(TaskModel task) {
    if (task.customVector != null && task.customVector!.isNotEmpty) {
      return task.customVector!.length;
    }
    final vec = task.calculateRequiredWorkforceVector(hMax: 6.5);
    if (vec.isNotEmpty) {
      return vec.length;
    }
    return (task.wJ / 6.5).ceil().clamp(1, 999);
  }

  void applyDraftOverrides(List<DraftOverride> overrides) {
    if (overrides.isEmpty) return;

    final list = _isSandboxActive ? _draftTasks : _tasks;
    bool anyChanged = false;

    for (final override in overrides) {
      if (override.originalDays.isEmpty) continue;

      final index = list.indexWhere((t) => t.id == override.taskId);
      if (index == -1) continue;

      final minDate = override.originalDays.reduce(
        (a, b) => a.isBefore(b) ? a : b,
      );

      final task = list[index];
      final totalDays = _computeTaskDurationDays(task);
      final selectedDaysCount = override.originalDays.length;

      if (selectedDaysCount < totalDays && totalDays > 1) {
        final double hoursB = double.parse(
          ((task.wJ * selectedDaysCount) / totalDays).toStringAsFixed(2),
        );
        final double hoursA = double.parse(
          (task.wJ - hoursB).toStringAsFixed(2),
        );

        splitTask(override.taskId, hoursA, hoursB);

        final indexB = list.indexWhere((t) => t.id == '${override.taskId}_B');
        if (indexB != -1) {
          final targetTask = list[indexB];
          final newDate = _advanceWorkableDays(
            minDate,
            override.deltaDays,
            isTrasferta: targetTask.isTrasferta ?? false,
          );
          final dateStr =
              '${newDate.year.toString().padLeft(4, '0')}-${newDate.month.toString().padLeft(2, '0')}-${newDate.day.toString().padLeft(2, '0')}';

          list[indexB] = targetTask.copyWith(
            startDateUserJ: dateStr,
            isFixed: true,
            isStandby: false,
            isManualModification: true,
          );
          anyChanged = true;
        }
      } else {
        final newDate = _advanceWorkableDays(
          minDate,
          override.deltaDays,
          isTrasferta: task.isTrasferta ?? false,
        );
        final dateStr =
            '${newDate.year.toString().padLeft(4, '0')}-${newDate.month.toString().padLeft(2, '0')}-${newDate.day.toString().padLeft(2, '0')}';

        list[index] = task.copyWith(
          startDateUserJ: dateStr,
          isFixed: true,
          isManualModification: true,
        );
        anyChanged = true;
      }
    }

    if (anyChanged) {
      notifyListeners();
    }
  }

  /// Esegue lo swap interattivo N-a-M tra una selezione sorgente e una lista di selezioni target.
  /// Gestisce lo split granulare delle porzioni parziali, scambia le date di inizio minime
  /// tra sorgente e target, contrassegna i task come fissi/modificati manualmente e notifica i listener.
  void executeInteractiveSwap(
    DraftSelection source,
    List<DraftSelection> targets,
  ) {
    if (source.selectedDays.isEmpty || targets.isEmpty) return;

    final list = _isSandboxActive ? _draftTasks : _tasks;

    final minSourceDate = source.selectedDays.reduce(
      (a, b) => a.isBefore(b) ? a : b,
    );
    final allTargetDays = targets.expand((t) => t.selectedDays).toSet();
    if (allTargetDays.isEmpty) return;

    final minTargetDate = allTargetDays.reduce(
      (a, b) => a.isBefore(b) ? a : b,
    );

    final String minSourceDateStr =
        '${minSourceDate.year.toString().padLeft(4, '0')}-${minSourceDate.month.toString().padLeft(2, '0')}-${minSourceDate.day.toString().padLeft(2, '0')}';
    final String minTargetDateStr =
        '${minTargetDate.year.toString().padLeft(4, '0')}-${minTargetDate.month.toString().padLeft(2, '0')}-${minTargetDate.day.toString().padLeft(2, '0')}';

    // 1. Split e identificazione porzione sorgente
    String activeSourceTaskId = source.taskId;
    final sourceIndex = list.indexWhere((t) => t.id == source.taskId);
    if (sourceIndex != -1) {
      final sourceTask = list[sourceIndex];
      final totalDays = _computeTaskDurationDays(sourceTask);
      final selectedDaysCount = source.selectedDays.length;

      if (selectedDaysCount < totalDays && totalDays > 1) {
        final double hoursB = double.parse(
          ((sourceTask.wJ * selectedDaysCount) / totalDays).toStringAsFixed(2),
        );
        final double hoursA = double.parse(
          (sourceTask.wJ - hoursB).toStringAsFixed(2),
        );

        splitTask(source.taskId, hoursA, hoursB);
        activeSourceTaskId = '${source.taskId}_B';
      }
    }

    // 2. Split e identificazione porzioni target
    final List<String> activeTargetTaskIds = [];
    for (final target in targets) {
      String activeTargetId = target.taskId;
      final targetIndex = list.indexWhere((t) => t.id == target.taskId);
      if (targetIndex != -1) {
        final targetTask = list[targetIndex];
        final totalDays = _computeTaskDurationDays(targetTask);
        final selectedDaysCount = target.selectedDays.length;

        if (selectedDaysCount < totalDays && totalDays > 1) {
          final double hoursB = double.parse(
            ((targetTask.wJ * selectedDaysCount) / totalDays).toStringAsFixed(2),
          );
          final double hoursA = double.parse(
            (targetTask.wJ - hoursB).toStringAsFixed(2),
          );

          splitTask(target.taskId, hoursA, hoursB);
          activeTargetId = '${target.taskId}_B';
        }
      }
      activeTargetTaskIds.add(activeTargetId);
    }

    // 3. Lo Scambio:
    // Assegna la data d'inizio del target alla porzione sorgente
    final finalSourceIndex = list.indexWhere((t) => t.id == activeSourceTaskId);
    if (finalSourceIndex != -1) {
      final task = list[finalSourceIndex];
      list[finalSourceIndex] = task.copyWith(
        startDateUserJ: minTargetDateStr,
        isFixed: true,
        isStandby: false,
        isManualModification: true,
      );
    }

    // Assegna la data d'inizio della sorgente alle porzioni target
    for (final targetId in activeTargetTaskIds) {
      final finalTargetIndex = list.indexWhere((t) => t.id == targetId);
      if (finalTargetIndex != -1) {
        final task = list[finalTargetIndex];
        list[finalTargetIndex] = task.copyWith(
          startDateUserJ: minSourceDateStr,
          isFixed: true,
          isStandby: false,
          isManualModification: true,
        );
      }
    }

    notifyListeners();
  }

  /// Sostituisce atomicamente due task nella collezione attiva con una singola notifica ai listener.
  /// Se uno dei task non esiste, se gli ID sono duplicati o uguali, o se la validazione fallisce,
  /// nessuna modifica viene applicata e non viene emessa alcuna notifica.
  bool replaceTwoTasksAtomically(TaskModel taskA, TaskModel taskB) {
    if (taskA.id.isEmpty || taskB.id.isEmpty || taskA.id == taskB.id) {
      return false;
    }

    final list = _isSandboxActive ? _draftTasks : _tasks;
    int indexA = -1;
    int indexB = -1;
    int countA = 0;
    int countB = 0;

    for (var i = 0; i < list.length; i++) {
      final currentId = list[i].id;
      if (currentId == taskA.id) {
        indexA = i;
        countA++;
      } else if (currentId == taskB.id) {
        indexB = i;
        countB++;
      }
    }

    if (countA != 1 || countB != 1 || indexA == -1 || indexB == -1) {
      return false;
    }

    if (list[indexA].id != taskA.id || list[indexB].id != taskB.id) {
      return false;
    }

    list[indexA] = taskA;
    list[indexB] = taskB;

    debugPrint('[DATA_TASK_BATCH] updated=2 notified=1');
    notifyListeners();
    return true;
  }

  void splitTask(String taskId, double hoursA, double hoursB) {
    final list = _isSandboxActive ? _draftTasks : _tasks;
    final index = list.indexWhere((t) => t.id == taskId);
    if (index != -1) {
      final original = list[index];

      final taskA = original.copyWith(
        id: '${original.id}_A',
        wJ: hoursA,
        preemptionLock: true,
        isManualModification: true,
      );

      final taskB = original.copyWith(
        id: '${original.id}_B',
        wJ: hoursB,
        preemptionLock: true,
        isManualModification: true,
        isStandby: true,
        dueDate: _incrementMonthIso(original.dueDate ?? ''),
        deadlineJ: _incrementMonthIso(original.deadlineJ ?? ''),
        clearStartDateUserJ: true,
        isFixed: false,
      );

      list.removeAt(index);
      list.insert(index, taskA);
      list.insert(index + 1, taskB);
      notifyListeners();
    }
  }

  void mergeSplitTasks(String baseTaskId) {
    final list = _isSandboxActive ? _draftTasks : _tasks;
    final indexA = list.indexWhere((t) => t.id == '${baseTaskId}_A');
    final indexB = list.indexWhere((t) => t.id == '${baseTaskId}_B');

    if (indexA != -1 && indexB != -1) {
      final taskA = list[indexA];
      final taskB = list[indexB];

      final mergedTask = TaskModel(
        id: baseTaskId,
        wJ: taskA.wJ + taskB.wJ,
        dueDate: taskA.dueDate,
        deadlineJ: taskA.deadlineJ,
        priorita: taskA.priorita,
        nMaxLocalJ: taskA.nMaxLocalJ,
        startDateUserJ: taskA.startDateUserJ,
        idCommessa: taskA.idCommessa,
        idLavorazione: taskA.idLavorazione,
        nTecnici: taskA.nTecnici,
        preemptionLock: false,
        maxDeviationJ: taskA.maxDeviationJ,
        penaltyDelay: taskA.penaltyDelay,
        penaltySplit: taskA.penaltySplit,
        isManualModification: true,
      );

      list.removeWhere(
        (t) => t.id == '${baseTaskId}_A' || t.id == '${baseTaskId}_B',
      );
      list.insert(indexA < indexB ? indexA : indexB, mergedTask);
      notifyListeners();
    }
  }

  void updateSplitHours(String taskAId, double newHoursA) {
    final list = _isSandboxActive ? _draftTasks : _tasks;
    final baseId = taskAId.substring(0, taskAId.length - 2);
    final indexA = list.indexWhere((t) => t.id == '${baseId}_A');
    final indexB = list.indexWhere((t) => t.id == '${baseId}_B');
    if (indexA != -1 && indexB != -1) {
      final taskA = list[indexA];
      final taskB = list[indexB];
      final totalHours = taskA.wJ + taskB.wJ;

      if (newHoursA > 0 && newHoursA < totalHours) {
        list[indexA] = taskA.copyWith(
          wJ: newHoursA,
          isManualModification: true,
        );
        list[indexB] = taskB.copyWith(
          wJ: totalHours - newHoursA,
          isManualModification: true,
        );
        notifyListeners();
      }
    }
  }

  String? _incrementMonthIso(String isoDate) {
    if (isoDate.isEmpty) return null;
    try {
      final dt = DateTime.tryParse(isoDate.split('T')[0]);
      if (dt == null) return isoDate;
      final year = dt.year + (dt.month == 12 ? 1 : 0);
      final month = dt.month == 12 ? 1 : dt.month + 1;
      final lastDay = DateTime(year, month + 1, 0).day;
      final newDt = DateTime(year, month, lastDay);
      return "${newDt.year}-${newDt.month.toString().padLeft(2, '0')}-${newDt.day.toString().padLeft(2, '0')}";
    } catch (_) {
      return isoDate;
    }
  }

  void updateTasksKpis(List<dynamic> tasksJson) {
    AppLogger.info(
      'DATA',
      "Aggiornamento KPI dei task con i dati calcolati dal backend...",
    );
    final list = _isSandboxActive ? _draftTasks : _tasks;
    for (var taskJson in tasksJson) {
      if (taskJson is! Map<String, dynamic>) continue;
      final id = taskJson['ID_Task']?.toString();
      if (id == null) continue;
      final index = list.indexWhere((t) => t.id == id);
      if (index != -1) {
        list[index] = list[index].copyWith(
          workingDaysNeeded:
              (taskJson['working_days_needed'] as num?)?.toInt() ?? 0,
          workingDaysPlanned:
              (taskJson['working_days_planned'] as num?)?.toInt() ?? 0,
          isStarted:
              taskJson['is_started'] as bool? ??
              (list[index].isStarted ||
                  ((taskJson['progress_real'] as num? ?? 0.0) > 0.0) ||
                  ((taskJson['working_days_planned'] as num? ?? 0) > 0)),
          isCompletedReal: taskJson['is_completed_real'] as bool? ?? false,
          isCompletedSolver: taskJson['is_completed_solver'] as bool? ?? false,
          progressReal: (taskJson['progress_real'] as num?)?.toDouble() ?? 0.0,
        );
      }
    }
    notifyListeners();
  }

  Future<List<TaskModel>?> parseFileTasks(
    String filePath,
    String? Function(dynamic) dueDateFormatter,
  ) async {
    _lastError = null;
    _isParsing = true;
    _needsColumnMapping = false;
    notifyListeners();
    AppLogger.info('DATA', "Parsing file per anteprima: $filePath");

    try {
      final rawRows = await compute(ExcelParserService.readExcelRows, filePath);
      final newTasks = ExcelParserService.parseTasks(
        rawRows,
        dueDateFormatter,
        filePath: filePath,
      );

      if (rawRows.isNotEmpty) {
        _headers = rawRows.first.keys.toList();
      }
      return newTasks;
    } on MissingColumnsException catch (e) {
      AppLogger.warn('DATA', "MissingColumnsException rilevata: ${e.filePath}");
      _needsColumnMapping = true;
      _fileHeaders = e.headers;
      _pendingFilePath = filePath;
      _pendingDueDateFormatter = dueDateFormatter;
      return null;
    } catch (e) {
      AppLogger.error('DATA', "Errore durante il parsing del file: $e");
      _lastError = Failure("Errore durante la lettura del file: $e");
      return null;
    } finally {
      _isParsing = false;
      notifyListeners();
    }
  }

  ImportDiffResult computeDiffForTasks(List<TaskModel> incomingTasks) {
    return ImportDiffResult.compute(
      currentTasks: _tasks,
      incomingTasks: incomingTasks,
    );
  }

  void applyImportedTasks(List<TaskModel> newTasks) {
    _tasks = List.from(newTasks);
    _sourceTasks = List.from(newTasks);
    _isDataLoaded = true;
    _isParsing = false;
    _lastError = null;
    notifyListeners();
  }

  Future<bool> loadFile(
    String filePath,
    String? Function(dynamic) dueDateFormatter,
  ) async {
    _lastError = null;
    _isParsing = true;
    _needsColumnMapping = false;
    notifyListeners();
    AppLogger.info('DATA', "Caricamento locale del file: $filePath");

    try {
      final rawRows = await compute(ExcelParserService.readExcelRows, filePath);
      AppLogger.info(
        'DATA',
        "Ricevute ${rawRows.length} righe dal file Excel.",
      );

      final newTasks = ExcelParserService.parseTasks(
        rawRows,
        dueDateFormatter,
        filePath: filePath,
      );
      AppLogger.info('DATA', "Parsati ${newTasks.length} task validi.");

      if (rawRows.isNotEmpty) {
        _headers = rawRows.first.keys.toList();
      }

      _mergeTasks(newTasks);

      _isDataLoaded = true;
      return true;
    } on MissingColumnsException catch (e) {
      AppLogger.warn(
        'DATA',
        "MissingColumnsException rilevata per il file: ${e.filePath}",
      );
      _needsColumnMapping = true;
      _fileHeaders = e.headers;
      _pendingFilePath = filePath;
      _pendingDueDateFormatter = dueDateFormatter;
      return false;
    } catch (e) {
      AppLogger.error('DATA', "Errore loadFile locale: $e");
      _lastError = Failure("Errore durante la lettura del file Excel: $e");
      return false;
    } finally {
      _isParsing = false;
      notifyListeners();
    }
  }

  Future<bool> loadFileWithMapping(Map<String, String> customMapping) async {
    if (_pendingFilePath == null || _pendingDueDateFormatter == null) {
      return false;
    }
    final filePath = _pendingFilePath!;
    final dueDateFormatter = _pendingDueDateFormatter!;

    _lastError = null;
    _isParsing = true;
    notifyListeners();
    AppLogger.info(
      'DATA',
      "Riprovo caricamento con mappatura personalizzata: $customMapping",
    );

    try {
      final rawRows = await compute(ExcelParserService.readExcelRows, filePath);
      final newTasks = ExcelParserService.parseTasks(
        rawRows,
        dueDateFormatter,
        customMapping: customMapping,
        filePath: filePath,
      );

      if (rawRows.isNotEmpty) {
        _headers = rawRows.first.keys.toList();
      }

      _mergeTasks(newTasks);

      _isDataLoaded = true;
      _needsColumnMapping = false;
      _pendingFilePath = null;
      _pendingDueDateFormatter = null;
      return true;
    } catch (e) {
      AppLogger.error('DATA', "Errore loadFile con mappatura: $e");
      _lastError = Failure(
        "Errore durante l'applicazione della mappatura colonne: $e",
      );
      return false;
    } finally {
      _isParsing = false;
      notifyListeners();
    }
  }

  // --- LOGICA DI VALIDAZIONE VINCOLI (DRY) ---

  Map<String, TaskValidationStatus>? _detailedValidationCache;

  bool hasValidationErrors(AppConfigState config) {
    return hasHardValidationErrors(config);
  }

  @override
  void notifyListeners() {
    _validationCache.clear();
    _detailedValidationCache = null;
    super.notifyListeners();
    AppEventBus().fire(DataStateUpdatedEvent(this));
  }

  String? validateTask(TaskModel t, AppConfigState config) {
    final status = validateTaskDetailed(t, config);
    return status.isHardError ? status.message : null;
  }

  TaskValidationStatus validateTaskDetailed(
    TaskModel t,
    AppConfigState config,
  ) {
    final allResults = evaluateAllTaskConstraints(config);
    return allResults[t.id] ?? TaskValidationStatus.ok;
  }

  bool hasHardValidationErrors(AppConfigState config) {
    final allResults = evaluateAllTaskConstraints(config);
    return allResults.values.any((s) => s.isHardError);
  }

  bool hasSoftValidationWarnings(AppConfigState config) {
    final allResults = evaluateAllTaskConstraints(config);
    return allResults.values.any((s) => s.isSoftWarning);
  }

  Map<String, TaskValidationStatus> evaluateAllTaskConstraints(
    AppConfigState config,
  ) {
    if (_detailedValidationCache != null) {
      return _detailedValidationCache!;
    }
    final results = TaskValidationService.evaluateAllTaskConstraints(
      tasks: tasks,
      config: config,
      modifiers: _modifiers,
    );
    _detailedValidationCache = results;
    return results;
  }


  void restoreOriginalTasks() {
    if (_isSandboxActive) {
      _draftTasks = List.from(_sourceTasks);
    } else {
      _tasks = List.from(_sourceTasks);
    }
    notifyListeners();
  }

  void restoreOriginalTask(String taskId) {
    final baseId = taskId.endsWith('_A') || taskId.endsWith('_B')
        ? taskId.substring(0, taskId.length - 2)
        : taskId;

    final originalIndex = _sourceTasks.indexWhere((t) => t.id == baseId);
    if (originalIndex != -1) {
      final original = _sourceTasks[originalIndex];
      final list = _isSandboxActive ? _draftTasks : _tasks;

      list.removeWhere(
        (t) => t.id == baseId || t.id == '${baseId}_A' || t.id == '${baseId}_B',
      );

      int insertIndex = list.length;
      for (int i = originalIndex + 1; i < _sourceTasks.length; i++) {
        final nextId = _sourceTasks[i].id;
        final idx = list.indexWhere(
          (t) => t.id == nextId || t.id == '${nextId}_A',
        );
        if (idx != -1) {
          insertIndex = idx;
          break;
        }
      }
      list.insert(insertIndex, original);
      notifyListeners();
    }
  }

  bool isTaskModified(String taskId) {
    final baseId = taskId.endsWith('_A') || taskId.endsWith('_B')
        ? taskId.substring(0, taskId.length - 2)
        : taskId;

    if (taskId.endsWith('_A') || taskId.endsWith('_B')) {
      return true;
    }

    final originalIndex = _sourceTasks.indexWhere((t) => t.id == baseId);
    final list = _isSandboxActive ? _draftTasks : _tasks;
    final currentIndex = list.indexWhere((t) => t.id == baseId);
    if (originalIndex != -1 && currentIndex != -1) {
      final orig = _sourceTasks[originalIndex];
      final curr = list[currentIndex];
      return orig.hours != curr.hours ||
          orig.priorita != curr.priorita ||
          orig.nMaxLocalJ != curr.nMaxLocalJ ||
          orig.isFixed != curr.isFixed ||
          orig.startDateUserJ != curr.startDateUserJ ||
          orig.dueDate != curr.dueDate ||
          orig.deadlineJ != curr.deadlineJ;
    }
    return false;
  }

  void enableSandbox() {
    _draftTasks = List.from(_tasks);
    _isSandboxActive = true;
  }

  void applySandbox() {
    if (!_isSandboxActive) return;
    _tasks = List.from(_draftTasks);
    _isSandboxActive = false;
    _draftTasks = [];
    notifyListeners();
  }

  bool get hasSandboxChanges {
    if (!_isSandboxActive) return false;
    if (_draftTasks.length != _tasks.length) return true;
    for (int i = 0; i < _draftTasks.length; i++) {
      final dt = _draftTasks[i];
      final t = _tasks[i];
      if (dt.id != t.id ||
          dt.wJ != t.wJ ||
          dt.nMaxLocalJ != t.nMaxLocalJ ||
          dt.startDateUserJ != t.startDateUserJ ||
          dt.dueDate != t.dueDate ||
          dt.deadlineJ != t.deadlineJ ||
          dt.isFixed != t.isFixed ||
          dt.isTrasferta != t.isTrasferta ||
          dt.isStandby != t.isStandby ||
          dt.isManualModification != t.isManualModification) {
        return true;
      }
    }
    return false;
  }

  void discardSandbox() {
    if (!_isSandboxActive) return;
    _isSandboxActive = false;
    _draftTasks = [];
    notifyListeners();
  }
}
