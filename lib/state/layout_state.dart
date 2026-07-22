import 'package:flutter/material.dart';
import '../widgets/gantt/gantt_layout_engine.dart';
import '../models/planner_models.dart';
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
  final int workingDaysNeeded;
  final int workingDaysPlanned;
  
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
    this.workingDaysNeeded = 0,
    this.workingDaysPlanned = 0,
  });
}
enum GanttCalendarViewMode {
  none,
  saturation,
  vans,
}

class LayoutState extends ChangeNotifier {
  GanttLayoutResult? _ganttLayoutResult;
  int _lastFingerprint = 0;
  bool _showKpis = true;
  GanttCalendarViewMode _calendarViewMode = GanttCalendarViewMode.none;

  GanttCalendarViewMode get calendarViewMode => _calendarViewMode;

  void setCalendarViewMode(GanttCalendarViewMode mode) {
    if (_calendarViewMode == mode) {
      _calendarViewMode = GanttCalendarViewMode.none;
    } else {
      _calendarViewMode = mode;
    }
    notifyListeners();
  }

  // KPI Fields (cached projects list)
  List<ProjectDetail> _projects = [];

  // Getters
  GanttLayoutResult? get ganttLayout => _ganttLayoutResult;
  bool get showKpis => _showKpis;

  void toggleKpis() {
    _showKpis = !_showKpis;
    notifyListeners();
  }
  
  double get saturationPercentage => (_solver?.kpiResult.saturationIndex ?? 0.0) / 100.0;
  double get completionPercentage => _solver?.kpiResult.completionRate ?? 0.0;
  int get completedProjectsCount => _solver?.kpiResult.completedTasks ?? 0;
  int get totalProjectsCount => _solver?.kpiResult.totalProjects ?? 0;
  int get totalNeededDays => _solver?.kpiResult.totalNeededDays ?? 0;
  int get totalPlannedDays => _solver?.kpiResult.totalPlannedDays ?? 0;
  List<ProjectDetail> get projects => _projects;

  String get saturationText => (_solver?.kpiResult.isCapacityZero ?? true) ? "—" : "${((_solver?.kpiResult.saturationIndex ?? 0.0)).toStringAsFixed(1)}%";
  String get completionText => (_solver?.kpiResult.isTaskTotalZero ?? true) ? "—" : "${((_solver?.kpiResult.completionRate ?? 0.0) * 100).toStringAsFixed(1)}%";
  String get projectsText => "${_solver?.kpiResult.completedTasks ?? 0} / ${_solver?.kpiResult.totalProjects ?? 0}";

  SolverState? _solver;
  DataState? _data;
  AppConfigState? _config;

  void setDependencies(SolverState solver, DataState data, AppConfigState config) {
    _solver = solver;
    _data = data;
    _config = config;
  }

  void handleConfigUpdated(AppConfigState config) {
    _config = config;
    _refreshLayout();
  }

  void handleDataUpdated(DataState data) {
    _data = data;
    _refreshLayout();
  }

  void handleSolverUpdated(SolverState solver) {
    _solver = solver;
    _refreshLayout();
  }

  void _refreshLayout() {
    if (_solver == null || _data == null || _config == null) return;
    
    final formattedResults = _solver!.formattedResults;
    if (formattedResults == null || formattedResults.isEmpty) {
      if (_ganttLayoutResult != null) {
        _ganttLayoutResult = null;
        _lastFingerprint = 0;
        notifyListeners();
      }
      return;
    }

    int scheduleHash = 0;
    if (_solver!.schedule != null) {
      for (var entry in _solver!.schedule!) {
        scheduleHash ^= entry.date.hashCode ^ entry.taskId.hashCode ^ entry.hours.hashCode;
      }
    }

    final fingerprint = formattedResults.length ^ 
                        scheduleHash ^ 
                        _data!.modifiers.length ^ 
                        _config!.nMax;
                        
    if (fingerprint == _lastFingerprint && _ganttLayoutResult != null) return;
    _lastFingerprint = fingerprint;

    if (_solver!.backendGanttGrid != null) {
      _ganttLayoutResult = GanttLayoutEngine.parseGrid(_solver!.backendGanttGrid!);
    } else {
      final inputModel = _prepareInputModel(formattedResults, _data!, _config!.nMax);
      _ganttLayoutResult = GanttLayoutEngine().compute(inputModel);
    }
    
    _calculateKpis(formattedResults, _data!, _config!);
    notifyListeners();
  }



  void _calculateKpis(List<Map<String, dynamic>> formattedResults, DataState data, AppConfigState config) {
    if (_solver == null) return;
    _projects = [];
    final Map<String, List<TaskModel>> families = {};
    for (var task in data.tasks) {
      final baseId = task.id;
      final len = baseId.length;
      String actualBaseId = baseId;
      if (len > 2 && baseId.codeUnitAt(len - 2) == 95) {
        final lastChar = baseId.codeUnitAt(len - 1);
        if (lastChar == 65 || lastChar == 66) {
          actualBaseId = baseId.substring(0, len - 2);
        }
      }
      families.putIfAbsent(actualBaseId, () => []).add(task);
    }

    final sortedBaseIds = families.keys.toList()..sort();
    
    final Map<String, Set<String>> plannedDaysMap = {};
    final Map<String, double> plannedHoursMap = {};
    
    if (_solver!.schedule != null) {
      for (var entry in _solver!.schedule!) {
        plannedDaysMap.putIfAbsent(entry.taskId, () => {}).add(entry.date.toIso8601String().split('T')[0]);
        plannedHoursMap[entry.taskId] = (plannedHoursMap[entry.taskId] ?? 0.0) + entry.hours;
      }
    }

    for (var id in sortedBaseIds) {
      final familyTasks = families[id]!;
      double totalHours = familyTasks.fold(0.0, (sum, t) => sum + t.hours);
      bool isCompSolver = familyTasks.every((t) => t.isCompletedSolver);
      bool isCompReal = familyTasks.every((t) => t.isCompletedReal);
      
      double sumProg = familyTasks.fold(0.0, (sum, t) => sum + t.progressReal);
      double progReal = familyTasks.isNotEmpty ? (sumProg / familyTasks.length).clamp(0.0, 1.0) : 0.0;

      int neededDays = 0;
      int plannedDays = 0;
      double plannedHours = 0.0;
      String? dueDate;

      for (var t in familyTasks) {
        neededDays += t.workingDaysNeeded;
        plannedDays += plannedDaysMap[t.id]?.length ?? 0;
        plannedHours += plannedHoursMap[t.id] ?? 0.0;
        dueDate ??= t.dueDate;
      }

      _projects.add(ProjectDetail(
        id: id,
        plannedHours: plannedHours,
        totalHours: totalHours,
        isStarted: plannedDays > 0,
        isCompletedReal: isCompReal,
        isCompletedSolver: isCompSolver,
        progressReal: progReal,
        dueDate: dueDate,
        workingDaysNeeded: neededDays,
        workingDaysPlanned: plannedDays,
      ));
    }
  }

  GanttInputModel _prepareInputModel(List<Map<String, dynamic>> formattedResults, DataState data, int nMax) {
    final absencesByDay = GanttLayoutEngine.buildAbsencesMap(data.modifiers, nMax);
    return GanttInputModel(
      formattedResults: formattedResults,
      nMax: nMax,
      absencesByDay: absencesByDay,
    );
  }
}
