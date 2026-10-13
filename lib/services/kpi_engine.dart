import '../models/planner_models.dart';
import '../state/app_config_state.dart';
import '../core/app_logger.dart';

/// Data model per i KPI del planner (Owner canonico: backend/utils.py calculate_kpis_python)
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

  // Solver V2 diagnostics KPIs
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
    final rawProjects = map['projects'];
    final List<ProjectDetail> parsedProjects = (rawProjects is List)
        ? rawProjects
            .whereType<Map<String, dynamic>>()
            .map((p) => ProjectDetail(
                  id: p['id']?.toString() ?? '',
                  plannedHours: TaskModel.parseAsDouble(p['plannedHours']),
                  totalHours: TaskModel.parseAsDouble(p['totalHours']),
                  isStarted: TaskModel.parseAsBool(p['isStarted']),
                  isCompletedReal: TaskModel.parseAsBool(p['isCompletedReal']),
                  isCompletedSolver: TaskModel.parseAsBool(p['isCompletedSolver']),
                  progressReal: TaskModel.parseAsDouble(p['progressReal']),
                  dueDate: p['dueDate']?.toString(),
                  workingDaysNeeded: TaskModel.parseAsInt(p['workingDaysNeeded']),
                  workingDaysPlanned: TaskModel.parseAsInt(p['workingDaysPlanned']),
                ))
            .toList()
        : const [];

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
      projects: parsedProjects,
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

/// Parser puro e passivo per i KPI del Planner (Owner Canonico: backend/utils.py calculate_kpis_python).
class KpiEngine {
  /// Delega al 100% l'estrazione delle metriche al payload del backend (KpiResult.fromMap).
  /// Divieto assoluto di contenere logica matematica, operatori aritmetici o iteratori di calcolo.
  static KpiResult calculate({
    List<TaskModel>? tasks,
    List<ScheduleEntry>? schedule,
    AppConfigState? config,
    Map<DateTime, DayCapacityModifiers>? modifiers,
    Map<String, dynamic>? solverDiagnostics,
    Map<String, dynamic>? backendKpis,
  }) {
    AppLogger.trace(
      'KPI',
      'KPIENGINE_PASSIVE_PARSE: backendKpis=${backendKpis != null}',
    );

    if (backendKpis != null && backendKpis.isNotEmpty) {
      final map = Map<String, dynamic>.from(backendKpis);
      if (solverDiagnostics != null) {
        final global = solverDiagnostics['global'] as Map<String, dynamic>?;
        if (global != null) {
          map.putIfAbsent('startedTasks', () => global['startedTasks']);
          map.putIfAbsent('avgBlocksPerStartedTask', () => global['avgBlocksPerStartedTask']);
          map.putIfAbsent('tasksWithMultiBlock', () => global['tasksWithMultiBlock']);
        }
      }
      return KpiResult.fromMap(map);
    }

    return KpiResult.empty;
  }
}
