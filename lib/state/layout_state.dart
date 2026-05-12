import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import '../core/app_logger.dart';
import '../services/gantt_layout_engine.dart';
import 'solver_state.dart';
import 'data_state.dart';
import 'app_config_state.dart';

class ProjectDetail {
  final String id;
  final double plannedHours;
  final double totalHours;
  final bool isStarted;
  final bool isCompletedReal;
  final bool isCompletedSolver;
  final double progressReal;
  final String? dueDate;
  
  double get progress => progressReal.clamp(0.0, 1.0);
  
  bool get isEomOverride => isCompletedSolver && !isCompletedReal;
  
  ProjectDetail({
    required this.id,
    required this.plannedHours,
    required this.totalHours,
    required this.isStarted,
    required this.isCompletedReal,
    required this.isCompletedSolver,
    required this.progressReal,
    this.dueDate,
  });
}
class LayoutState extends ChangeNotifier {
  GanttLayoutResult? _ganttLayoutResult;
  int _lastFingerprint = 0;

  // KPI Fields
  double _saturationPercentage = 0.0;
  double _completionPercentage = 0.0;
  int _completedProjectsCount = 0;
  int _totalProjectsCount = 0;
  bool _isCapacityZero = false;
  bool _isTaskTotalZero = false;
  List<ProjectDetail> _projects = [];

  // Getters
  GanttLayoutResult? get ganttLayout => _ganttLayoutResult;
  
  double get saturationPercentage => _saturationPercentage;
  double get completionPercentage => _completionPercentage;
  int get completedProjectsCount => _completedProjectsCount;
  int get totalProjectsCount => _totalProjectsCount;
  List<ProjectDetail> get projects => _projects;

  String get saturationText => _isCapacityZero ? "—" : "${(_saturationPercentage * 100).toStringAsFixed(1)}%";
  String get completionText => _isTaskTotalZero ? "—" : "${(_completionPercentage * 100).toStringAsFixed(1)}%";
  String get projectsText => "$_completedProjectsCount / $_totalProjectsCount";

  void update(SolverState solver, DataState data, AppConfigState config) {
    final formattedResults = solver.formattedResults;
    if (formattedResults == null || formattedResults.isEmpty) {
      if (_ganttLayoutResult != null) {
        _ganttLayoutResult = null;
        _lastFingerprint = 0;
        notifyListeners();
      }
      return;
    }

    final fingerprint = formattedResults.length ^ 
                        formattedResults.first.hashCode ^ 
                        data.modifiers.length ^ 
                        config.nMax;
                        
    if (fingerprint == _lastFingerprint && _ganttLayoutResult != null) return;
    _lastFingerprint = fingerprint;

    _computeNewLayout(formattedResults, data, config.nMax);
    _calculateKpis(formattedResults, data, config);
    AppLogger.info('KPI', '[LAYOUT_STATE_UPDATE] kpiUpdated=true ganttUpdated=true fingerprint=$_lastFingerprint');
    notifyListeners();
  }

  void _calculateKpis(List<Map<String, dynamic>> formattedResults, DataState data, AppConfigState config) {
    // 1. Ore pianificate (da formattedResults)
    double orePianificate = 0;
    final Map<String, bool> taskACompletedReal = {};
    final Map<String, bool> taskACompletedSolver = {};
    final Map<String, double> progressRealByBaseId = {};
    final Map<String, double> plannedById = {};
    final Set<String> baseIdsInResults = {};
    // Per audit: tracciamento task individuali e split
    final Map<String, List<String>> childTasksByBaseId = {};

    for (var dayData in formattedResults) {
      final slots = dayData['slots'] as List;
      for (var lane in slots) {
        if (lane == null || lane is! List) continue;
        
        // Iteriamo su tutti i task nella corsia (Multi-task support)
        for (var taskObj in lane) {
          final tid = taskObj['task_id'] as String?;
          if (tid == null) continue;
          
          final hours = (taskObj['hours'] as num?)?.toDouble() ?? 0.0;
          final isCompReal = taskObj['is_completed_real'] as bool? ?? false;
          final isCompSolver = taskObj['is_completed_solver'] as bool? ?? false;
          final progReal = (taskObj['progress_real'] as num?)?.toDouble() ?? 0.0;
          
          orePianificate += hours;

          final baseId = tid.replaceAll(RegExp(r'_[AB]$'), '');
          baseIdsInResults.add(baseId);
          plannedById[baseId] = (plannedById[baseId] ?? 0) + hours;
          // FIX: usa max() per aggregare progressRealByBaseId su split task (spec: "media/max su ID base")
          progressRealByBaseId[baseId] = (progressRealByBaseId[baseId] ?? 0.0) > progReal
              ? progressRealByBaseId[baseId]!
              : progReal;
          
          // Traccia child tasks per audit
          childTasksByBaseId.putIfAbsent(baseId, () => []);
          if (!childTasksByBaseId[baseId]!.contains(tid)) {
            childTasksByBaseId[baseId]!.add(tid);
          }

          if (tid.endsWith("_A") || !tid.contains("_")) {
             if (isCompReal) taskACompletedReal[baseId] = true;
             if (isCompSolver) taskACompletedSolver[baseId] = true;
          }
          
          // [KPI_EOM_CHECK] per ogni entry
          if (isCompSolver != isCompReal) {
            AppLogger.trace('KPI', '[KPI_EOM_CHECK] taskId=$tid isCompletedSolver=$isCompSolver isCompletedReal=$isCompReal monthEndOverrideDetected=${isCompSolver && !isCompReal}');
          }
        }
      }
    }

    // 2. Capacità Teorica
    double capacitaTeorica = _calculateTheoreticalCapacity(data, config);
    _isCapacityZero = capacitaTeorica <= 0;
    _saturationPercentage = _isCapacityZero ? 0.0 : (orePianificate / capacitaTeorica).clamp(0.0, 1.0);

    // 3. Ore Richieste (da DataState, raggruppando per baseId)
    final Map<String, double> requiredByBaseId = {};
    final Map<String, String?> dueDateByBaseId = {};
    
    for (var task in data.tasks) {
      final baseId = task.id.replaceAll(RegExp(r'_[AB]$'), '');
      requiredByBaseId[baseId] = (requiredByBaseId[baseId] ?? 0) + task.hours;
      dueDateByBaseId[baseId] ??= task.dueDate;
    }

    double oreRichieste = requiredByBaseId.values.fold(0, (sum, h) => sum + h);
    _isTaskTotalZero = oreRichieste <= 0;
    _completionPercentage = _isTaskTotalZero ? 0.0 : (orePianificate / oreRichieste).clamp(0.0, 1.0);

    // 4. Cantieri (basato su formattedResults come da richiesta)
    _totalProjectsCount = baseIdsInResults.length;
    _completedProjectsCount = baseIdsInResults.where((id) => taskACompletedReal[id] == true).length;
    
    // 5. Lista dettagliata progetti per il panel
    final List<ProjectDetail> projectList = [];
    final List<String> sortedBaseIds = baseIdsInResults.toList()..sort();
    
    for (var id in sortedBaseIds) {
      final planned = plannedById[id] ?? 0;
      final total = requiredByBaseId[id] ?? planned; // Fallback se non in DataState
      final progReal = progressRealByBaseId[id] ?? 0.0;
      final isCompReal = taskACompletedReal[id] == true;
      final isCompSolver = taskACompletedSolver[id] == true;
      final children = childTasksByBaseId[id] ?? [];
      
      projectList.add(ProjectDetail(
        id: id,
        plannedHours: planned,
        totalHours: total,
        isStarted: planned > 0,
        isCompletedReal: isCompReal,
        isCompletedSolver: isCompSolver,
        progressReal: progReal,
        dueDate: dueDateByBaseId[id],
      ));

      // [KPI_TASK_RAW] log per ogni progetto
      AppLogger.trace('KPI', '[KPI_TASK_RAW] taskId=$id baseId=$id Wj=${total.toStringAsFixed(2)} plannedOrDoneHours=${planned.toStringAsFixed(2)} progressReal=${progReal.toStringAsFixed(4)} isCompletedReal=$isCompReal');
      
      // [KPI_TASK_SPLIT] log per split tasks
      if (children.length > 1) {
        AppLogger.trace('KPI', '[KPI_TASK_SPLIT] baseId=$id childTasks=$children aggregatedHours=${planned.toStringAsFixed(2)} aggregatedTarget=${total.toStringAsFixed(2)} aggregatedProgress=${progReal.toStringAsFixed(4)} aggregatedCompleted=$isCompReal');
      }

      // [KPI_ASSERT] progress range
      final progressPct = progReal * 100;
      if (progressPct < 0 || progressPct > 100) {
        AppLogger.warn('KPI', '[KPI_ASSERT] baseId=$id issue=progress_out_of_range value=$progressPct');
      }
      
      // [KPI_ASSERT] completion consistency
      if (isCompReal && progReal < 0.99) {
        AppLogger.warn('KPI', '[KPI_ASSERT] baseId=$id issue=completed_but_low_progress progressReal=$progReal');
      }
    }
    _projects = projectList;
    
    // [KPI_ASSERT] completedProjects <= totalProjects
    assert(_completedProjectsCount <= _totalProjectsCount, 
      'completedProjects ($_completedProjectsCount) > totalProjects ($_totalProjectsCount)');

    // [KPI_ASSERT] plannedHours vs totalCapacity
    if (orePianificate > capacitaTeorica && capacitaTeorica > 0) {
      AppLogger.warn('KPI', '[KPI_ASSERT] WARNING plannedHours=${orePianificate.toStringAsFixed(2)} > totalCapacity=${capacitaTeorica.toStringAsFixed(2)}');
    }

    // [KPI_HEADER] summary
    AppLogger.info('KPI_HEADER', 'totalCapacity=${capacitaTeorica.toStringAsFixed(2)} plannedHours=${orePianificate.toStringAsFixed(2)} saturationPct=${(_saturationPercentage * 100).toStringAsFixed(1)} completedProjects=$_completedProjectsCount totalProjects=$_totalProjectsCount progressMetric=${(_completionPercentage * 100).toStringAsFixed(1)}');
  }

  double _calculateTheoreticalCapacity(DataState data, AppConfigState config) {
    final firstDay = DateTime(config.referenceMonth.year, config.referenceMonth.month, 1);
    final lastDay = DateTime(config.referenceMonth.year, config.referenceMonth.month + 1, 0);
    double total = 0;

    for (int i = 0; i < lastDay.day; i++) {
      final date = DateTime(firstDay.year, firstDay.month, 1 + i);
      final mod = data.modifiers[date];

      if (mod?.straordinario != null) {
        total += mod!.straordinario!.numTecnici * 
                (mod.straordinario!.mezzaGiornata ? config.hMax / 2 : config.hMax);
        continue;
      }
      if (date.weekday == DateTime.sunday) continue;
      if (mod != null && mod.chiusuraAziendale) continue;
      if (date.weekday == DateTime.saturday) continue;

      int effectiveNMax = (config.nMax 
        - (mod?.tecnicoIndisponibile ?? 0) 
        - (mod?.demo ?? 0) 
        - (mod?.meccanico ?? 0)
      ).clamp(0, config.nMax);
      
      total += effectiveNMax * config.hMax;
    }
    return total;
  }

  void _computeNewLayout(List<Map<String, dynamic>> formattedResults, DataState data, int nMax) {
    final Map<DateTime, List<AbsenceCell>> absencesByDay = {};
    
    data.modifiers.forEach((date, mod) {
      final normalizedDate = DateTime(date.year, date.month, date.day);
      final List<AbsenceCell> dayAbsences = [];
      
      if (mod.chiusuraAziendale) {
        // Se chiuso, riempiamo tutto con Chiusura
        for (int i = 0; i < nMax; i++) {
          dayAbsences.add(AbsenceCell(
            techId: "All",
            type: GanttCellType.companyClose,
            label: "Chiusura",
          ));
        }
      } else {
        // Aggiungi le varie tipologie (globali per il giorno)
        for (int i = 0; i < mod.tecnicoIndisponibile; i++) {
          dayAbsences.add(AbsenceCell(techId: "All", type: GanttCellType.absence, label: "Assente"));
        }
        for (int i = 0; i < mod.demo; i++) {
          dayAbsences.add(AbsenceCell(techId: "All", type: GanttCellType.demo, label: "Demo"));
        }
        for (int i = 0; i < mod.meccanico; i++) {
          dayAbsences.add(AbsenceCell(techId: "All", type: GanttCellType.holiday, label: "Meccanico"));
        }
      }
      
      if (dayAbsences.isNotEmpty) {
        absencesByDay[normalizedDate] = dayAbsences;
      }
    });

    _ganttLayoutResult = GanttLayoutEngine().compute(
      formattedResults: formattedResults,
      nMax: nMax,
      absencesByDay: absencesByDay,
    );
  }
}
