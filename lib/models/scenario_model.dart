import 'planner_models.dart';

class ScenarioModel {
  final String id;
  final String name;
  final DateTime createdAt;
  final DateTime referenceMonth;

  // Settings
  final Map<String, dynamic> settings;

  // Tasks
  final List<TaskModel> tasks;

  // Modifiers (Chiusure, ferie, demo, straordinari per ciascun giorno)
  final Map<DateTime, DayCapacityModifiers> modifiers;

  // Risultati del Solver (se presenti)
  final List<ScheduleEntry>? schedule;
  final List<Map<String, dynamic>>? formattedResults;

  // Raw JSON del backend per KPI e griglia
  final Map<String, dynamic>? backendKpis;
  final List<dynamic>? backendGanttGrid;

  // KPI cache
  final double saturationIndex;
  final double completionRate;
  final int completedTasks;
  final int totalProjects;
  final double vansAvailable;
  final int vansTotal;
  final double vansUtilization;
  final bool warningMezzi;
  final int totalNeededDays;
  final int totalPlannedDays;

  // New Quality Panel metrics
  final int? tasksWithMultiBlock;
  final double? avgBlocksPerStartedTask;
  final double? targetAlignmentRate;
  final Map<String, dynamic>? solverDiagnostics;

  const ScenarioModel({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.referenceMonth,
    required this.settings,
    required this.tasks,
    required this.modifiers,
    this.schedule,
    this.formattedResults,
    this.backendKpis,
    this.backendGanttGrid,
    required this.saturationIndex,
    required this.completionRate,
    required this.completedTasks,
    required this.totalProjects,
    required this.vansAvailable,
    required this.vansTotal,
    required this.vansUtilization,
    required this.warningMezzi,
    required this.totalNeededDays,
    required this.totalPlannedDays,
    this.tasksWithMultiBlock,
    this.avgBlocksPerStartedTask,
    this.targetAlignmentRate,
    this.solverDiagnostics,
  });

  Map<String, dynamic> toMap() {
    // Serializza modifiers trasformando le chiavi DateTime in stringhe ISO 'YYYY-MM-DD'
    final Map<String, dynamic> serializedModifiers = {};
    modifiers.forEach((date, mod) {
      final dateStr = date.toIso8601String().split('T')[0];
      serializedModifiers[dateStr] = mod.toMap(date);
    });

    return {
      'id': id,
      'name': name,
      'createdAt': createdAt.toIso8601String(),
      'referenceMonth': referenceMonth.toIso8601String(),
      'settings': settings,
      'tasks': tasks.map((t) => t.toMap()).toList(),
      'modifiers': serializedModifiers,
      'schedule': schedule?.map((e) => {
        'date': e.date.toIso8601String(),
        'technician_id': e.technicianId,
        'task_id': e.taskId,
        'hours': e.hours,
        'working_days_needed': e.workingDaysNeeded,
        'working_days_planned': e.workingDaysPlanned,
        'is_completed_real': e.isCompletedReal,
        'is_completed_solver': e.isCompletedSolver,
        'progress_real': e.progressReal,
      }).toList(),
      'formattedResults': formattedResults,
      'backendKpis': backendKpis,
      'backendGanttGrid': backendGanttGrid,
      'saturationIndex': saturationIndex,
      'completionRate': completionRate,
      'completedTasks': completedTasks,
      'totalProjects': totalProjects,
      'vansAvailable': vansAvailable,
      'vansTotal': vansTotal,
      'vansUtilization': vansUtilization,
      'warningMezzi': warningMezzi,
      'totalNeededDays': totalNeededDays,
      'totalPlannedDays': totalPlannedDays,
      'tasksWithMultiBlock': tasksWithMultiBlock,
      'avgBlocksPerStartedTask': avgBlocksPerStartedTask,
      'targetAlignmentRate': targetAlignmentRate,
      'solverDiagnostics': solverDiagnostics,
    };
  }

  factory ScenarioModel.fromMap(Map<String, dynamic> map) {
    // Deserializza modifiers
    final Map<DateTime, DayCapacityModifiers> deserializedModifiers = {};
    final rawModifiers = TaskModel.safeExtractMap(map['modifiers']);
    rawModifiers.forEach((dateStr, modMap) {
      final date = DateTime.tryParse(dateStr);
      if (date != null) {
        deserializedModifiers[date] = DayCapacityModifiers.fromMap(TaskModel.safeExtractMap(modMap));
      }
    });

    // Deserializza tasks
    final rawTasks = TaskModel.safeExtractList(map['tasks']);
    final List<TaskModel> parsedTasks = rawTasks.map((t) => TaskModel.fromMap(TaskModel.safeExtractMap(t))).toList();

    // Deserializza schedule
    final rawSchedule = map['schedule'] != null ? TaskModel.safeExtractList(map['schedule']) : null;
    final List<ScheduleEntry>? parsedSchedule = rawSchedule
        ?.map((e) => ScheduleEntry.fromMap(TaskModel.safeExtractMap(e)))
        .toList();

    // Deserializza formattedResults
    final rawFormatted = map['formattedResults'] != null ? TaskModel.safeExtractList(map['formattedResults']) : null;
    final List<Map<String, dynamic>>? parsedFormatted = rawFormatted
        ?.map((e) => TaskModel.safeExtractMap(e))
        .toList();

    return ScenarioModel(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      createdAt: DateTime.tryParse(map['createdAt']?.toString() ?? '') ?? DateTime.now(),
      referenceMonth: DateTime.tryParse(map['referenceMonth']?.toString() ?? '') ?? DateTime.now(),
      settings: TaskModel.safeExtractMap(map['settings']),
      tasks: parsedTasks,
      modifiers: deserializedModifiers,
      schedule: parsedSchedule,
      formattedResults: parsedFormatted,
      backendKpis: map['backendKpis'] != null ? Map<String, dynamic>.from(map['backendKpis'] as Map) : null,
      backendGanttGrid: map['backendGanttGrid'] as List<dynamic>?,
      saturationIndex: TaskModel.parseAsDouble(map['saturationIndex']),
      completionRate: TaskModel.parseAsDouble(map['completionRate']),
      completedTasks: TaskModel.parseAsInt(map['completedTasks']),
      totalProjects: TaskModel.parseAsInt(map['totalProjects']),
      vansAvailable: TaskModel.parseAsDouble(map['vansAvailable']),
      vansTotal: TaskModel.parseAsInt(map['vansTotal']),
      vansUtilization: TaskModel.parseAsDouble(map['vansUtilization']),
      warningMezzi: TaskModel.parseAsBool(map['warningMezzi']),
      totalNeededDays: TaskModel.parseAsInt(map['totalNeededDays']),
      totalPlannedDays: TaskModel.parseAsInt(map['totalPlannedDays']),
      tasksWithMultiBlock: map['tasksWithMultiBlock'] != null ? TaskModel.parseAsInt(map['tasksWithMultiBlock']) : null,
      avgBlocksPerStartedTask: map['avgBlocksPerStartedTask'] != null ? TaskModel.parseAsDouble(map['avgBlocksPerStartedTask']) : null,
      targetAlignmentRate: map['targetAlignmentRate'] != null ? TaskModel.parseAsDouble(map['targetAlignmentRate']) : null,
      solverDiagnostics: map['solverDiagnostics'] != null ? Map<String, dynamic>.from(map['solverDiagnostics'] as Map) : null,
    );
  }

  double get plannedHours {
    if (schedule == null) return 0.0;
    return schedule!.fold(0.0, (sum, entry) => sum + entry.hours);
  }
}
