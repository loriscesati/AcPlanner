import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import '../core/app_logger.dart';
import '../models/planner_models.dart';
import '../core/failure.dart';
import '../services/excel_parser_service.dart';

class DataState extends ChangeNotifier {
  List<String> _headers = [];
  List<TaskModel> _tasks = [];
  bool _isDataLoaded = false;
  final Map<DateTime, DayCapacityModifiers> _modifiers = {};
  Failure? _lastError;

  // Getters
  List<String> get headers => _headers;
  List<TaskModel> get tasks => _tasks;
  bool get isDataLoaded => _isDataLoaded;
  Map<DateTime, DayCapacityModifiers> get modifiers => _modifiers;
  Failure? get lastError => _lastError;

  void loadTasks(List<String> headers, List<TaskModel> tasks) {
    _headers = headers;
    _tasks = tasks;
    _isDataLoaded = true;
    _lastError = null;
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

  void updateTaskProperty(String taskId, TaskModel Function(TaskModel) updater) {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index != -1) {
      _tasks[index] = updater(_tasks[index]);
      notifyListeners();
    }
  }

  /// Applica l'azione di drop validata al modello dati (Prompt 3B).
  /// Applica l'azione di drop validata al modello dati (Prompt 3B).
  void applyDropAction({
    required String taskId,
    required DateTime targetDate,
    required bool isHardConstraint,
  }) {
    final index = _tasks.indexWhere((t) => t.id == taskId);
    if (index == -1) return;

    final task = _tasks[index];
    final dateStr = targetDate.toIso8601String().split('T')[0];
    final isSplit = taskId.contains(RegExp(r'_[AB]$'));

    if (isHardConstraint) {
      // 🔒 Fissa: IsFixed=true, StartDateUserj=targetDay
      final oldIsFixed = task.isFixed;
      final oldStart = task.startDateUserJ;
      
      _tasks[index] = task.copyWith(
        isFixed: true,
        startDateUserJ: dateStr,
        preferredStartDate: null,
      );
      
      AppLogger.info('DATA', '[DND_EDIT_HARD] taskId=$taskId targetDate=$dateStr splitOnly=$isSplit');
      AppLogger.info('DATA', '[DND_EDIT_HARD] oldIsFixed=$oldIsFixed oldStartDate=$oldStart');
      AppLogger.info('DATA', '[DND_DATA_CHANGED] taskId=$taskId mode=hard newState=Fixed($dateStr)');
    } else {
      // 📌 Mobile: preferredStartDate=targetDay, IsFixed=false (NON toccare se era già true)
      final oldPreferred = task.preferredStartDate;
      
      _tasks[index] = task.copyWith(
        isFixed: task.isFixed, // Mantieni se già true come da richiesta
        preferredStartDate: targetDate,
        startDateUserJ: task.isFixed ? task.startDateUserJ : null, // Se mobile e non fisso, puliamo lo start hard
      );
      
      AppLogger.info('DATA', '[DND_EDIT_SOFT] taskId=$taskId targetDate=$dateStr splitOnly=$isSplit');
      AppLogger.info('DATA', '[DND_EDIT_SOFT] oldPreferredDate=$oldPreferred');
      AppLogger.info('DATA', '[DND_DATA_CHANGED] taskId=$taskId mode=soft newState=Preferred($dateStr)');
    }

    AppLogger.trace('DATA', '[DATA_CHANGED_AT] timestamp=${DateTime.now().toIso8601String()} taskId=$taskId');
    notifyListeners();
  }

  Future<bool> loadFile(String filePath, String? Function(dynamic) dueDateFormatter) async {
    _lastError = null;
    AppLogger.info('DATA', "Caricamento locale del file: $filePath");
    
    try {
      final rawRows = ExcelParserService.readExcelRows(filePath);
      AppLogger.info('DATA', "Ricevute ${rawRows.length} righe dal file Excel.");
      
      final tasks = ExcelParserService.parseTasks(rawRows, dueDateFormatter);
      AppLogger.info('DATA', "Parsati ${tasks.length} task validi.");

      if (rawRows.isNotEmpty) {
        _headers = rawRows.first.keys.toList();
      }
      
      _tasks = tasks;
      _isDataLoaded = true;
      notifyListeners();
      return true;
    } catch (e) {
      AppLogger.error('DATA', "Errore loadFile locale: $e");
      _lastError = Failure("Errore durante la lettura del file Excel: $e");
      notifyListeners();
      return false;
    }
  }
}
