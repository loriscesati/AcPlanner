import '../models/planner_models.dart';
import '../state/app_config_state.dart';
import '../core/constants.dart';

class KpiResult {
  final double plannedHours;
  final double theoreticalCapacity;
  final double saturationIndex;
  final double completionRate;
  final int completedTasks;
  final int totalProjects;
  final int vansAvailable;
  final int vansTotal;
  final double vansUtilization;
  final bool warningMezzi;
  final double logisticEfficiency;
  final bool isCapacityZero;
  final bool isTaskTotalZero;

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
    required this.logisticEfficiency,
    required this.isCapacityZero,
    required this.isTaskTotalZero,
  });
}

class KpiEngine {
  /// Calcola tutti i KPI e restituisce un oggetto KpiResult immutabile.
  static KpiResult calculate({
    required List<TaskModel> tasks,
    required List<ScheduleEntry>? schedule,
    required AppConfigState config,
    required Map<DateTime, DayCapacityModifiers> modifiers,
  }) {
    // 1. Ore richieste e completamento
    final buffer = config.bufferTime;
    final totalReq = tasks.fold(0.0, (sum, t) => sum + (t.hours * buffer));
    final totalPlanned = schedule?.fold(0.0, (sum, e) => sum + e.hours) ?? 0.0;

    final bool isTaskTotalZero = totalReq <= 0;
    final double completionRate = totalReq > 0 ? (totalPlanned / totalReq).clamp(0.0, 1.0) : 0.0;

    // 2. Cantieri chiusi e Totale Progetti (Logic for split tasks)
    final Map<String, double> plannedById = {};
    if (schedule != null) {
      for (var e in schedule) {
        plannedById[e.taskId] = (plannedById[e.taskId] ?? 0.0) + e.hours;
      }
    }

    final splitThreshold = config.splitThreshold;
    int projectsCount = 0;
    int completedCount = 0;
    final Set<String> processedBaseIds = {};

    for (var task in tasks) {
      // Group by base ID (remove _A or _B if present)
      final baseId = task.id.replaceAll(RegExp(r'_[AB]$'), '');
      if (processedBaseIds.contains(baseId)) continue;
      processedBaseIds.add(baseId);

      projectsCount++;
      bool isCompleted = false;

      if (task.hours > splitThreshold) {
        // Split Task logic: Completed if Task_A is done
        final hoursA = (splitThreshold / 2.0);
        final plannedA = plannedById["${task.id}_A"] ?? 0.0;
        if (plannedA >= (hoursA * buffer) * kKpiCompletionTolerance) {
          isCompleted = true;
        }
      } else {
        // Normal task logic
        final p = plannedById[task.id] ?? 0.0;
        if (p >= (task.hours * buffer) * kKpiCompletionTolerance) {
          isCompleted = true;
        }
      }

      if (isCompleted) completedCount++;
    }

    // 3. Capacità teorica e Saturazione
    final available = _calculateTotalAvailableHours(config, modifiers);
    final bool isCapacityZero = available <= 0;
    final double saturationIndex = available > 0 ? (totalPlanned / available).clamp(0.0, 1.0) : 0.0;

    // 4. Efficienza logistica
    final travel = _calculateTotalTravelHours(schedule, config, tasks);
    final double logisticEfficiency = (totalPlanned + travel > 0) ? totalPlanned / (totalPlanned + travel) : 1.0;

    // 5. Furgoni
    final today = DateTime.now();
    final normalizedToday = DateTime(today.year, today.month, today.day);
    final modToday = modifiers[normalizedToday];

    final demosToday = modToday?.demo ?? 0;
    final meccaniciToday = modToday?.meccanico ?? 0;

    final availVans = (config.vansCount - meccaniciToday - demosToday).clamp(0, config.vansCount);

    final double vansRatio = config.vansCount > 0 ? (availVans / config.vansCount).toDouble() : 1.0;
    final double vansUtilization = vansRatio;
    final int vansAvailable = availVans;
    final int vansTotal = config.vansCount;

    // 7. Warning Mezzi (N_max > N_vans * 2)
    final bool warningMezzi = config.nMax > (config.vansCount * kKpiFleetWarningMultiplier);

    return KpiResult(
      plannedHours: totalPlanned,
      theoreticalCapacity: available,
      saturationIndex: saturationIndex,
      completionRate: completionRate,
      completedTasks: completedCount,
      totalProjects: projectsCount,
      vansAvailable: vansAvailable,
      vansTotal: vansTotal,
      vansUtilization: vansUtilization,
      warningMezzi: warningMezzi,
      logisticEfficiency: logisticEfficiency,
      isCapacityZero: isCapacityZero,
      isTaskTotalZero: isTaskTotalZero,
    );
  }

  static double _calculateTotalAvailableHours(AppConfigState config, Map<DateTime, DayCapacityModifiers> modifiers) {
    final firstDay = DateTime(config.referenceMonth.year, config.referenceMonth.month, 1);
    final lastDay = DateTime(config.referenceMonth.year, config.referenceMonth.month + 1, 0);
    double total = 0;

    for (int i = 0; i < lastDay.day; i++) {
      final date = DateTime(firstDay.year, firstDay.month, 1 + i);
      final mod = modifiers[date];

      if (mod?.straordinario != null) {
        int nOver = mod!.straordinario!.numTecnici;
        double hOver = mod.straordinario!.mezzaGiornata ? config.hMax / 2 : config.hMax;
        total += nOver * hOver;
        continue;
      }

      if (date.weekday == DateTime.sunday) continue;
      if (mod != null && mod.chiusuraAziendale) continue;
      if (date.weekday == DateTime.saturday) continue;

      int effectiveNMax = (config.nMax 
        - (mod?.tecnicoIndisponibile ?? 0) 
        - (mod?.demo ?? 0) 
        - (mod?.meccanico ?? 0)
      ).clamp(0, config.nMax).toInt();
      
      total += effectiveNMax * config.hMax;
    }
    return total;
  }

  static double _calculateTotalTravelHours(List<ScheduleEntry>? schedule, AppConfigState config, List<TaskModel> tasks) {
    if (schedule == null || schedule.isEmpty) return 0;
    double total = 0;
    
    final Map<String, List<ScheduleEntry>> grouped = {};
    for (var entry in schedule) {
      final key = "${entry.date.toIso8601String().split('T')[0]}_${entry.technicianId}";
      grouped.putIfAbsent(key, () => []).add(entry);
    }

    final travelBetween = config.travelTimeBetweenTasks;
    
    for (var entries in grouped.values) {
      for (var entry in entries) {
        final baseId = entry.taskId.replaceAll(RegExp(r'_[AB]$'), '');
        final task = tasks.firstWhere(
          (t) => t.id == baseId, 
          orElse: () => TaskModel(id: '', wJ: 0)
        );
        if (task.id.isNotEmpty) total += task.travelTime;
      }
      
      if (entries.length > 1 && config.allowMultipleTasksPerDay) {
        total += (entries.length - 1) * travelBetween;
      }
    }
    
    return total;
  }
}
