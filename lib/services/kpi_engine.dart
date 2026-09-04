import '../models/planner_models.dart';
import '../state/app_config_state.dart';
import '../core/constants.dart';
import '../core/app_logger.dart';
import '../core/date_utils.dart';

/// OWNER_CANDIDATE: KpiResult (Data model per i KPI del planner)
class KpiResult {
  final double plannedHours;
  final double theoreticalCapacity;
  final double saturationIndex;
  final double completionRate;
  final int completedTasks;
  final int startedTasks;
  final int totalProjects;
  final double vansAvailable;
  final int vansTotal;
  final double vansUtilization;
  final bool warningMezzi;
  final bool isCapacityZero;
  final bool isTaskTotalZero;
  final int totalNeededDays;
  final int totalPlannedDays;
  final List<ProjectDetail> projects;

  // New Solver V2 diagnostics KPIs
  final int? tasksWithMultiBlock;
  final double? avgBlocksPerStartedTask;
  final double? alignmentToTargetTeamNonTerminal;

  const KpiResult({
    required this.plannedHours,
    required this.theoreticalCapacity,
    required this.saturationIndex,
    required this.completionRate,
    required this.completedTasks,
    required this.startedTasks,
    required this.totalProjects,
    required this.vansAvailable,
    required this.vansTotal,
    required this.vansUtilization,
    required this.warningMezzi,
    required this.isCapacityZero,
    required this.isTaskTotalZero,
    required this.totalNeededDays,
    required this.totalPlannedDays,
    required this.projects,
    this.tasksWithMultiBlock,
    this.avgBlocksPerStartedTask,
    this.alignmentToTargetTeamNonTerminal,
  });

  static const empty = KpiResult(
    plannedHours: 0.0,
    theoreticalCapacity: 0.0,
    saturationIndex: 0.0,
    completionRate: 0.0,
    completedTasks: 0,
    startedTasks: 0,
    totalProjects: 0,
    vansAvailable: 0.0,
    vansTotal: 0,
    vansUtilization: 1.0,
    warningMezzi: false,
    isCapacityZero: false,
    isTaskTotalZero: false,
    totalNeededDays: 0,
    totalPlannedDays: 0,
    projects: [],
  );

  factory KpiResult.fromMap(Map<String, dynamic> map) {
    return KpiResult(
      plannedHours: TaskModel.parseAsDouble(map['plannedHours']),
      theoreticalCapacity: TaskModel.parseAsDouble(map['theoreticalCapacity']),
      saturationIndex: TaskModel.parseAsDouble(map['saturationIndex']),
      completionRate: TaskModel.parseAsDouble(map['completionRate']),
      completedTasks: TaskModel.parseAsInt(map['completedTasks']),
      startedTasks: TaskModel.parseAsInt(map['startedTasks']),
      totalProjects: TaskModel.parseAsInt(map['totalProjects']),
      vansAvailable: TaskModel.parseAsDouble(map['vansAvailable']),
      vansTotal: TaskModel.parseAsInt(map['vansTotal']),
      vansUtilization: TaskModel.parseAsDouble(map['vansUtilization']),
      warningMezzi: TaskModel.parseAsBool(map['warningMezzi']),
      isCapacityZero: TaskModel.parseAsBool(map['isCapacityZero']),
      isTaskTotalZero: TaskModel.parseAsBool(map['isTaskTotalZero']),
      totalNeededDays: TaskModel.parseAsInt(map['totalNeededDays']),
      totalPlannedDays: TaskModel.parseAsInt(map['totalPlannedDays']),
      tasksWithMultiBlock: map['tasksWithMultiBlock'] != null
          ? TaskModel.parseAsInt(map['tasksWithMultiBlock'])
          : null,
      avgBlocksPerStartedTask: map['avgBlocksPerStartedTask'] != null
          ? TaskModel.parseAsDouble(map['avgBlocksPerStartedTask'])
          : null,
      alignmentToTargetTeamNonTerminal:
          map['alignmentToTargetTeamNonTerminal'] != null
          ? TaskModel.parseAsDouble(map['alignmentToTargetTeamNonTerminal'])
          : null,
      projects: const [], // Backend currently doesn't send this, we will calculate it
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KpiResult &&
          runtimeType == other.runtimeType &&
          plannedHours == other.plannedHours &&
          theoreticalCapacity == other.theoreticalCapacity &&
          saturationIndex == other.saturationIndex &&
          completionRate == other.completionRate &&
          completedTasks == other.completedTasks &&
          startedTasks == other.startedTasks &&
          totalProjects == other.totalProjects &&
          vansAvailable == other.vansAvailable &&
          vansTotal == other.vansTotal &&
          vansUtilization == other.vansUtilization &&
          warningMezzi == other.warningMezzi &&
          isCapacityZero == other.isCapacityZero &&
          isTaskTotalZero == other.isTaskTotalZero &&
          totalNeededDays == other.totalNeededDays &&
          totalPlannedDays == other.totalPlannedDays &&
          tasksWithMultiBlock == other.tasksWithMultiBlock &&
          avgBlocksPerStartedTask == other.avgBlocksPerStartedTask &&
          alignmentToTargetTeamNonTerminal ==
              other.alignmentToTargetTeamNonTerminal;

  @override
  int get hashCode => Object.hashAll([
    plannedHours,
    theoreticalCapacity,
    saturationIndex,
    completionRate,
    completedTasks,
    startedTasks,
    totalProjects,
    vansAvailable,
    vansTotal,
    vansUtilization,
    warningMezzi,
    isCapacityZero,
    isTaskTotalZero,
    totalNeededDays,
    totalPlannedDays,
    tasksWithMultiBlock,
    avgBlocksPerStartedTask,
    alignmentToTargetTeamNonTerminal,
  ]);
}

/// OWNER_CANDIDATE: KpiEngine (Owner canonico del calcolo dei KPI)
class KpiEngine {
  /// OWNER_CANDIDATE: KpiEngine (Metodo canonico di calcolo KPI del Planner)
  static KpiResult calculate({
    required List<TaskModel> tasks,
    required List<ScheduleEntry>? schedule,
    required AppConfigState config,
    required Map<DateTime, DayCapacityModifiers> modifiers,
    Map<String, dynamic>? solverDiagnostics,
    Map<String, dynamic>? backendKpis,
  }) {
    AppLogger.trace(
      'KPI',
      'KPIENGINE_CANONICAL_RECALC (Backend Delegated). backendKpis null? ${backendKpis == null}. Contenuto: $backendKpis',
    );

    int startedT = 0;
    if (solverDiagnostics != null) {
      final global = solverDiagnostics['global'] as Map<String, dynamic>?;
      if (global != null) {
        startedT = global['startedTasks'] as int? ?? 0;
      }
    } else if (schedule != null) {
      final Set<String> activeTaskIds = schedule.map((e) => e.taskId).toSet();
      startedT = activeTaskIds.length;
    }

    if (backendKpis != null) {
      final kpi = KpiResult.fromMap(backendKpis);
      return KpiResult(
        plannedHours: kpi.plannedHours,
        theoreticalCapacity: kpi.theoreticalCapacity,
        saturationIndex: kpi.saturationIndex,
        completionRate: kpi.completionRate,
        completedTasks: kpi.completedTasks,
        startedTasks: backendKpis.containsKey('startedTasks') ? kpi.startedTasks : startedT,
        totalProjects: kpi.totalProjects,
        vansAvailable: kpi.vansAvailable,
        vansTotal: kpi.vansTotal,
        vansUtilization: kpi.vansUtilization,
        warningMezzi: kpi.warningMezzi,
        isCapacityZero: kpi.isCapacityZero,
        isTaskTotalZero: kpi.isTaskTotalZero,
        totalNeededDays: kpi.totalNeededDays,
        totalPlannedDays: kpi.totalPlannedDays,
        tasksWithMultiBlock: kpi.tasksWithMultiBlock,
        avgBlocksPerStartedTask: kpi.avgBlocksPerStartedTask,
        alignmentToTargetTeamNonTerminal: kpi.alignmentToTargetTeamNonTerminal,
        projects: _calculateProjects(tasks, schedule),
      );
    }

    // Default/Fallback se i dati non sono ancora stati calcolati dal backend
    return KpiResult(
      plannedHours: 0.0,
      theoreticalCapacity: 0.0,
      saturationIndex: 0.0,
      completionRate: 0.0,
      completedTasks: 0,
      startedTasks: startedT,
      totalProjects: tasks.length,
      vansAvailable: config.vansCount.toDouble(),
      vansTotal: config.vansCount,
      vansUtilization: 0.0,
      warningMezzi:
          config.nMax > (config.vansCount * kKpiFleetWarningMultiplier),
      isCapacityZero: true,
      isTaskTotalZero: tasks.isEmpty,
      totalNeededDays: 0,
      totalPlannedDays: 0,
      projects: _calculateProjects(tasks, schedule),
    );
  }

  static List<ProjectDetail> _calculateProjects(List<TaskModel> tasks, List<ScheduleEntry>? schedule) {
    final List<ProjectDetail> projects = [];
    final Map<String, List<TaskModel>> families = {};
    for (var task in tasks) {
      final actualBaseId = task.id.normalizedTaskId;
      families.putIfAbsent(actualBaseId, () => []).add(task);
    }

    final sortedBaseIds = families.keys.toList()..sort();
    
    final Map<String, Set<String>> plannedDaysMap = {};
    final Map<String, double> plannedHoursMap = {};
    
    if (schedule != null) {
      for (var entry in schedule) {
        plannedDaysMap.putIfAbsent(entry.taskId, () => {}).add(entry.date.toIso8601String().split('T')[0]);
        plannedHoursMap[entry.taskId] = (plannedHoursMap[entry.taskId] ?? 0.0) + entry.hours;
      }
    }

    for (var id in sortedBaseIds) {
      final familyTasks = families[id]!;
      double totalHours = familyTasks.fold(0.0, (sum, t) => sum + t.wJ);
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

      projects.add(ProjectDetail(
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
    return projects;
  }
}
