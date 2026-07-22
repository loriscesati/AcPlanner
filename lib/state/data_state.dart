import 'package:flutter/foundation.dart';
import '../core/app_logger.dart';
import '../models/planner_models.dart';
import '../core/failure.dart';
import '../services/excel_parser_service.dart';
import 'app_config_state.dart';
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
  Map<DateTime, DayCapacityModifiers> get modifiers => _modifiers;
  Failure? get lastError => _lastError;
  bool get needsColumnMapping => _needsColumnMapping;
  List<String> get fileHeaders => _fileHeaders;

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

  void updateModifier(DateTime date, CalendarTag tag, bool isIncrement) {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final mod = _modifiers.putIfAbsent(normalizedDate, () => DayCapacityModifiers());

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
          case CalendarTag.tecnicoIndisponibile: mod.tecnicoIndisponibile++; break;
          case CalendarTag.meccanico: mod.meccanico++; break;
          case CalendarTag.demo: mod.demo++; break;
          default: break;
        }
      } else {
        switch (tag) {
          case CalendarTag.tecnicoIndisponibile: if (mod.tecnicoIndisponibile > 0) mod.tecnicoIndisponibile--; break;
          case CalendarTag.meccanico: if (mod.meccanico > 0) mod.meccanico--; break;
          case CalendarTag.demo: if (mod.demo > 0) mod.demo--; break;
          default: break;
        }
      }
    }

    if (mod.isEmpty) {
      _modifiers.remove(normalizedDate);
    }
    notifyListeners();
  }

  void updateOvertime(DateTime date, OvertimeConfig? config) {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    if (config == null) {
      if (_modifiers.containsKey(normalizedDate)) {
        _modifiers[normalizedDate]!.straordinario = null;
        if (_modifiers[normalizedDate]!.isEmpty) {
          _modifiers.remove(normalizedDate);
        }
      }
    } else {
      final mod = _modifiers.putIfAbsent(normalizedDate, () => DayCapacityModifiers());
      mod.straordinario = config;
    }
    notifyListeners();
  }

  void clearModifiers() {
    _modifiers.clear();
    notifyListeners();
  }

  void replaceModifiers(Map<DateTime, DayCapacityModifiers> newModifiers) {
    _modifiers.clear();
    newModifiers.forEach((date, mod) {
      if (!mod.isEmpty) {
        final normalized = DateTime(date.year, date.month, date.day);
        _modifiers[normalized] = mod.clone();
      }
    });
    notifyListeners();
  }

  double calculateTotalWorkload() {
    return tasks.fold(0.0, (sum, t) => sum + t.hours);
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
      final normalizedDate = DateTime(currDate.year, currDate.month, currDate.day);
      final modifier = _modifiers[normalizedDate];

      int dailyNMax = nMax;

      if (modifier != null && modifier.straordinario != null) {
        final over = modifier.straordinario!;
        dailyNMax = over.numTecnici;
        totalCapacityDays += dailyNMax;
        continue;
      }

      // Weekend
      if (currDate.weekday >= 6) {
        continue;
      }

      if (modifier != null && modifier.chiusuraAziendale) {
        continue;
      }

      // Giorno standard
      final techsUnavailable = (modifier != null)
          ? (modifier.tecnicoIndisponibile + modifier.demo)
          : 0;
      dailyNMax = (nMax - techsUnavailable).clamp(0, nMax);
      totalCapacityDays += dailyNMax;
    }
    return totalCapacityDays;
  }

  double calculateTotalCapacity({
    required int nMax,
    required double hMax,
    required DateTime referenceMonth,
  }) {
    final lastDay = DateTime(referenceMonth.year, referenceMonth.month + 1, 0);
    double totalCapacity = 0.0;

    for (int day = 1; day <= lastDay.day; day++) {
      final currDate = DateTime(referenceMonth.year, referenceMonth.month, day);
      final normalizedDate = DateTime(currDate.year, currDate.month, currDate.day);
      final modifier = _modifiers[normalizedDate];

      int dailyNMax = nMax;
      double dailyHMax = hMax;

      if (modifier != null && modifier.straordinario != null) {
        final over = modifier.straordinario!;
        dailyNMax = over.numTecnici;
        if (over.mezzaGiornata) {
          dailyHMax = hMax / 2;
        }
        totalCapacity += dailyNMax * dailyHMax;
        continue;
      }

      // Weekend (Sabato = 6, Domenica = 7 in Dart)
      if (currDate.weekday >= 6) {
        continue;
      }

      if (modifier != null && modifier.chiusuraAziendale) {
        continue;
      }

      // Giorno standard
      final techsUnavailable = (modifier != null)
          ? (modifier.tecnicoIndisponibile + modifier.demo)
          : 0;
      dailyNMax = (nMax - techsUnavailable).clamp(0, nMax);
      totalCapacity += dailyNMax * dailyHMax;
    }
    return totalCapacity;
  }

  void loadModifiers(Map<DateTime, DayCapacityModifiers> modifiers) {
    _modifiers.clear();
    _modifiers.addAll(modifiers);
    notifyListeners();
  }

  void updateTaskProperty(String taskId, TaskModel Function(TaskModel) updater) {
    final list = _isSandboxActive ? _draftTasks : _tasks;
    final index = list.indexWhere((t) => t.id == taskId);
    if (index != -1) {
      list[index] = updater(list[index]);
      notifyListeners();
    }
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
        startDateUserJ: null,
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
      
      list.removeWhere((t) => t.id == '${baseTaskId}_A' || t.id == '${baseTaskId}_B');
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
        list[indexA] = taskA.copyWith(wJ: newHoursA, isManualModification: true);
        list[indexB] = taskB.copyWith(wJ: totalHours - newHoursA, isManualModification: true);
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
    AppLogger.info('DATA', "Aggiornamento KPI dei task con i dati calcolati dal backend...");
    final list = _isSandboxActive ? _draftTasks : _tasks;
    for (var taskJson in tasksJson) {
      if (taskJson is! Map<String, dynamic>) continue;
      final id = taskJson['ID_Task']?.toString();
      if (id == null) continue;
      final index = list.indexWhere((t) => t.id == id);
      if (index != -1) {
        list[index] = list[index].copyWith(
          workingDaysNeeded: (taskJson['working_days_needed'] as num?)?.toInt() ?? 0,
          workingDaysPlanned: (taskJson['working_days_planned'] as num?)?.toInt() ?? 0,
          isStarted: taskJson['is_started'] as bool? ?? 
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

  Future<bool> loadFile(String filePath, String? Function(dynamic) dueDateFormatter) async {
    _lastError = null;
    _isParsing = true;
    _needsColumnMapping = false;
    notifyListeners();
    AppLogger.info('DATA', "Caricamento locale del file: $filePath");
    
    try {
      final rawRows = await compute(ExcelParserService.readExcelRows, filePath);
      AppLogger.info('DATA', "Ricevute ${rawRows.length} righe dal file Excel.");
      
      final newTasks = ExcelParserService.parseTasks(rawRows, dueDateFormatter, filePath: filePath);
      AppLogger.info('DATA', "Parsati ${newTasks.length} task validi.");

      if (rawRows.isNotEmpty) {
        _headers = rawRows.first.keys.toList();
      }
      
      if (_tasks.isEmpty) {
        _tasks = newTasks;
      } else {
        final List<TaskModel> mergedList = [];
        
        for (final newT in newTasks) {
          final existingPartA = _tasks.firstWhere((t) => t.id == '${newT.id}_A', orElse: () => TaskModel(id: '', wJ: 0));
          final existingPartB = _tasks.firstWhere((t) => t.id == '${newT.id}_B', orElse: () => TaskModel(id: '', wJ: 0));
          
          if (existingPartA.id.isNotEmpty && existingPartB.id.isNotEmpty) {
            final double oldTotalWj = existingPartA.wJ + existingPartB.wJ;
            if ((oldTotalWj - newT.wJ).abs() > 0.01) {
              final double ratio = newT.wJ / oldTotalWj;
              mergedList.add(existingPartA.copyWith(wJ: existingPartA.wJ * ratio, venditore: newT.venditore));
              mergedList.add(existingPartB.copyWith(wJ: existingPartB.wJ * ratio, venditore: newT.venditore));
            } else {
              mergedList.add(existingPartA.copyWith(venditore: newT.venditore));
              mergedList.add(existingPartB.copyWith(venditore: newT.venditore));
            }
          } else {
            final existingT = _tasks.firstWhere((t) => t.id == newT.id, orElse: () => TaskModel(id: '', wJ: 0));
            if (existingT.id.isNotEmpty) {
              mergedList.add(existingT.copyWith(
                wJ: newT.wJ,
                idCommessa: newT.idCommessa,
                idLavorazione: newT.idLavorazione,
                venditore: newT.venditore,
              ));
            } else {
              mergedList.add(newT);
            }
          }
        }
        _tasks = mergedList;
      }
      
      _isDataLoaded = true;
      return true;
    } on MissingColumnsException catch (e) {
      AppLogger.warn('DATA', "MissingColumnsException rilevata per il file: ${e.filePath}");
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
    AppLogger.info('DATA', "Riprovo caricamento con mappatura personalizzata: $customMapping");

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

      if (_tasks.isEmpty) {
        _tasks = newTasks;
      } else {
        final List<TaskModel> mergedList = [];
        for (final newT in newTasks) {
          final existingPartA = _tasks.firstWhere((t) => t.id == '${newT.id}_A', orElse: () => TaskModel(id: '', wJ: 0));
          final existingPartB = _tasks.firstWhere((t) => t.id == '${newT.id}_B', orElse: () => TaskModel(id: '', wJ: 0));
          
          if (existingPartA.id.isNotEmpty && existingPartB.id.isNotEmpty) {
            final double oldTotalWj = existingPartA.wJ + existingPartB.wJ;
            if ((oldTotalWj - newT.wJ).abs() > 0.01) {
              final double ratio = newT.wJ / oldTotalWj;
              mergedList.add(existingPartA.copyWith(wJ: existingPartA.wJ * ratio, venditore: newT.venditore));
              mergedList.add(existingPartB.copyWith(wJ: existingPartB.wJ * ratio, venditore: newT.venditore));
            } else {
              mergedList.add(existingPartA.copyWith(venditore: newT.venditore));
              mergedList.add(existingPartB.copyWith(venditore: newT.venditore));
            }
          } else {
            final existingT = _tasks.firstWhere((t) => t.id == newT.id, orElse: () => TaskModel(id: '', wJ: 0));
            if (existingT.id.isNotEmpty) {
              mergedList.add(existingT.copyWith(
                wJ: newT.wJ,
                idCommessa: newT.idCommessa,
                idLavorazione: newT.idLavorazione,
                venditore: newT.venditore,
              ));
            } else {
              mergedList.add(newT);
            }
          }
        }
        _tasks = mergedList;
      }

      _isDataLoaded = true;
      _needsColumnMapping = false;
      _pendingFilePath = null;
      _pendingDueDateFormatter = null;
      return true;
    } catch (e) {
      AppLogger.error('DATA', "Errore loadFile con mappatura: $e");
      _lastError = Failure("Errore durante l'applicazione della mappatura colonne: $e");
      return false;
    } finally {
      _isParsing = false;
      notifyListeners();
    }
  }

  // --- LOGICA DI VALIDAZIONE VINCOLI (DRY) ---

  bool hasValidationErrors(AppConfigState config) {
    for (var t in tasks) {
      if (validateTask(t, config) != null) {
        return true;
      }
    }
    return false;
  }

  @override
  void notifyListeners() {
    _validationCache.clear();
    super.notifyListeners();
    AppEventBus().fire(DataStateUpdatedEvent(this));
  }

  String? validateTask(TaskModel t, AppConfigState config) {
    final cacheKey = "${t.id}_${t.hours}_${t.startDateUserJ}_${t.dueDate}_${t.nMaxLocalJ}_${config.hMax}_${config.nMax}_${config.timeFence}_${config.referenceMonth}";
    if (_validationCache.containsKey(cacheKey)) {
      return _validationCache[cacheKey];
    }

    final result = _validateTaskImpl(t, config);
    _validationCache[cacheKey] = result;
    return result;
  }

  String? _validateTaskImpl(TaskModel t, AppConfigState config) {
    final start = t.startDateUserJ != null 
        ? DateTime.tryParse(t.startDateUserJ!.split('T')[0]) 
        : (config.timeFence ?? config.referenceMonth);
    
    final due = t.dueDate != null 
        ? DateTime.tryParse(t.dueDate!.split('T')[0]) 
        : null;

    if (due != null && start != null) {
      if (start.isAfter(due)) {
        return "Attenzione: La data di inizio forzata è successiva alla scadenza.";
      }
    }
    return null;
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
      
      list.removeWhere((t) => t.id == baseId || t.id == '${baseId}_A' || t.id == '${baseId}_B');
      
      int insertIndex = list.length;
      for (int i = originalIndex + 1; i < _sourceTasks.length; i++) {
        final nextId = _sourceTasks[i].id;
        final idx = list.indexWhere((t) => t.id == nextId || t.id == '${nextId}_A');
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

  void discardSandbox() {
    if (!_isSandboxActive) return;
    _isSandboxActive = false;
    _draftTasks = [];
    notifyListeners();
  }
}

