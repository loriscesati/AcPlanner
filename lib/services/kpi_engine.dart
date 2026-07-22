import '../models/planner_models.dart';
import '../state/app_config_state.dart';
import '../core/constants.dart';
import '../core/app_logger.dart';

/// OWNER_CANDIDATE: KpiResult (Data model per i KPI del planner)
class KpiResult {
  final double plannedHours;
  final double theoreticalCapacity;
  final double saturationIndex;
  final double completionRate;
  final int completedTasks;
  final int totalProjects;
  final double vansAvailable;
  final int vansTotal;
  final double vansUtilization;
  final bool warningMezzi;
  final bool isCapacityZero;
  final bool isTaskTotalZero;
  final int totalNeededDays;
  final int totalPlannedDays;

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
    required this.totalProjects,
    required this.vansAvailable,
    required this.vansTotal,
    required this.vansUtilization,
    required this.warningMezzi,
    required this.isCapacityZero,
    required this.isTaskTotalZero,
    required this.totalNeededDays,
    required this.totalPlannedDays,
    this.tasksWithMultiBlock,
    this.avgBlocksPerStartedTask,
    this.alignmentToTargetTeamNonTerminal,
  });

  factory KpiResult.fromMap(Map<String, dynamic> map) {
    // Helper local per il parsing robusto dei tipi (double, int, bool)
    double parseDouble(dynamic v) {
      if (v == null) return 0.0;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString()) ?? 0.0;
    }

    int parseInt(dynamic v) {
      if (v == null) return 0;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString()) ?? 0;
    }

    bool parseBool(dynamic v) {
      if (v == null) return false;
      if (v is bool) return v;
      if (v is num) return v != 0;
      final s = v.toString().toLowerCase();
      return s == 'true' || s == '1';
    }

    return KpiResult(
      plannedHours: parseDouble(map['plannedHours']),
      theoreticalCapacity: parseDouble(map['theoreticalCapacity']),
      saturationIndex: parseDouble(map['saturationIndex']),
      completionRate: parseDouble(map['completionRate']),
      completedTasks: parseInt(map['completedTasks']),
      totalProjects: parseInt(map['totalProjects']),
      vansAvailable: parseDouble(map['vansAvailable']),
      vansTotal: parseInt(map['vansTotal']),
      vansUtilization: parseDouble(map['vansUtilization']),
      warningMezzi: parseBool(map['warningMezzi']),
      isCapacityZero: parseBool(map['isCapacityZero']),
      isTaskTotalZero: parseBool(map['isTaskTotalZero']),
      totalNeededDays: parseInt(map['totalNeededDays']),
      totalPlannedDays: parseInt(map['totalPlannedDays']),
      tasksWithMultiBlock: map['tasksWithMultiBlock'] != null
          ? parseInt(map['tasksWithMultiBlock'])
          : null,
      avgBlocksPerStartedTask: map['avgBlocksPerStartedTask'] != null
          ? parseDouble(map['avgBlocksPerStartedTask'])
          : null,
      alignmentToTargetTeamNonTerminal:
          map['alignmentToTargetTeamNonTerminal'] != null
          ? parseDouble(map['alignmentToTargetTeamNonTerminal'])
          : null,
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

    if (backendKpis != null) {
      return KpiResult.fromMap(backendKpis);
    }

    // Default/Fallback se i dati non sono ancora stati calcolati dal backend
    return KpiResult(
      plannedHours: 0.0,
      theoreticalCapacity: 0.0,
      saturationIndex: 0.0,
      completionRate: 0.0,
      completedTasks: 0,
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
    );
  }

  /// Metodo di supporto per calcoli esterni retro-compatibili (Inoltra alla logica core)
  static ({double percentage, int planned, int needed})
  computeScheduleProgress({
    required List<TaskModel> tasks,
    required List<ScheduleEntry>? schedule,
    required AppConfigState config,
  }) {
    if (schedule == null || schedule.isEmpty || tasks.isEmpty) {
      return (percentage: 0.0, planned: 0, needed: 0);
    }

    // Simula la logica principale per estrarre solo il progresso
    final result = calculate(
      tasks: tasks,
      schedule: schedule,
      config: config,
      modifiers: {}, // I modifier non impattano il progresso dei task
    );

    return (
      percentage: result.completionRate,
      planned: result.totalPlannedDays,
      needed: result.totalNeededDays,
    );
  }
}
