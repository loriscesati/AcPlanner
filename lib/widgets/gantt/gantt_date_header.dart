import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/planner_models.dart';
import '../../state/layout_state.dart';
import '../../state/solver_state.dart';
import '../../state/app_config_state.dart';


class GanttDateHeader extends StatelessWidget {
  final DateTime date;
  final int rowIndex;
  final Map<DateTime, DayCapacityModifiers> modifiers;
  final bool isHovered;
  final VoidCallback? onAction;

  const GanttDateHeader({
    super.key,
    required this.date,
    required this.rowIndex,
    required this.modifiers,
    required this.isHovered,
    this.onAction,
  });

  double _getPersonnelCapacity(DateTime targetDate, Map<DateTime, DayCapacityModifiers> modifiers, AppConfigState config) {
    final normalized = DateTime(targetDate.year, targetDate.month, targetDate.day);
    final mod = modifiers[normalized];
    if (mod?.straordinario != null) {
      return mod!.straordinario!.numTecnici.toDouble();
    }
    if (targetDate.weekday == DateTime.sunday) return 0.0;
    if (mod != null && mod.chiusuraAziendale) return 0.0;
    if (targetDate.weekday == DateTime.saturday) return 0.0;

    final int effectiveNMax = (config.nMax 
      - (mod?.tecnicoIndisponibile ?? 0) 
      - (mod?.demo ?? 0) 
    ).clamp(0, config.nMax);
    return effectiveNMax.toDouble();
  }

  double _getScheduledPersonnel(DateTime targetDate, List<ScheduleEntry>? schedule) {
    if (schedule == null) return 0.0;
    final normalized = DateTime(targetDate.year, targetDate.month, targetDate.day);
    return schedule.where((e) => DateTime(e.date.year, e.date.month, e.date.day) == normalized).length.toDouble();
  }



  double _getScheduledVans(DateTime targetDate, List<ScheduleEntry>? schedule) {
    if (schedule == null) return 0.0;
    final normalized = DateTime(targetDate.year, targetDate.month, targetDate.day);
    final dayEntries = schedule.where((e) => DateTime(e.date.year, e.date.month, e.date.day) == normalized).toList();

    // Raggruppa i tecnici allocati per ciascun cantiere (taskId)
    final Map<String, int> techsPerTask = {};
    for (final entry in dayEntries) {
      if (entry.taskId.isEmpty || entry.taskId == '__idle__') continue;
      techsPerTask[entry.taskId] = (techsPerTask[entry.taskId] ?? 0) + 1;
    }

    // Per ogni cantiere, calcola i furgoni: (tecnici + 2) ~/ 3
    int totalVans = 0;
    techsPerTask.forEach((taskId, techsCount) {
      totalVans += (techsCount + 2) ~/ 3;
    });

    return totalVans.toDouble();
  }

  double _getVansCapacity(DateTime targetDate, Map<DateTime, DayCapacityModifiers> modifiers, AppConfigState config) {
    final normalized = DateTime(targetDate.year, targetDate.month, targetDate.day);
    final mod = modifiers[normalized];
    final demoCount = mod?.demo ?? 0;
    final meccanicoCount = mod?.meccanico ?? 0;
    return (config.vansCount - demoCount - meccanicoCount).clamp(0, config.vansCount).toDouble();
  }



  @override
  Widget build(BuildContext context) {
    final dayNames = ["LUN", "MAR", "MER", "GIO", "VEN", "SAB", "DOM"];
    final isWeekend = date.weekday >= 6;
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final mod = modifiers[normalizedDate];
    final hasOvertime = mod?.straordinario != null;
    final isClosed = mod?.chiusuraAziendale ?? false;

    final layout = context.watch<LayoutState>();
    final solver = context.watch<SolverState>();
    final config = context.watch<AppConfigState>();
    final viewMode = layout.calendarViewMode;
    final schedule = solver.schedule;

    Color textColor = Colors.grey[700]!;
    Color bgColor = rowIndex.isEven ? const Color(0xFFF8F8F8) : Colors.white;

    double sat = 0.0;
    String labelSuffix = "";
    if (viewMode == GanttCalendarViewMode.saturation) {
      final double cap = _getPersonnelCapacity(date, modifiers, config);
      final double scheduled = _getScheduledPersonnel(date, schedule);
      sat = cap > 0.0 ? (scheduled / cap).clamp(0.0, 1.0) : 0.0;
      labelSuffix = " (${scheduled.toInt()}/${cap.toInt()})";
    } else if (viewMode == GanttCalendarViewMode.vans) {
      final double cap = _getVansCapacity(date, modifiers, config);
      final double scheduled = _getScheduledVans(date, schedule);
      sat = cap > 0.0 ? (scheduled / cap).clamp(0.0, 1.0) : 0.0;
      labelSuffix = " (${scheduled.toInt()}/${cap.toInt()})";
    }

    if (viewMode != GanttCalendarViewMode.none && sat > 0.0) {
      final colorScheme = Theme.of(context).colorScheme;
      final targetColor = viewMode == GanttCalendarViewMode.saturation
          ? colorScheme.secondary
          : colorScheme.tertiary;
      // Curva esponenziale (quadratica): sat = 1.0 -> 1.0; 0.9 -> 0.81; 0.8 -> 0.64
      final double satExponential = sat * sat;
      final double targetAlpha = (satExponential * 0.8).clamp(0.05, 0.8);
      bgColor = Color.lerp(bgColor, targetColor, targetAlpha)!;
    } else if ((isWeekend || isClosed) && !hasOvertime) {
      textColor = Colors.grey[400]!;
      bgColor = const Color(0xFFEEEEEE);
    }

    if (isHovered) {
      bgColor = Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5);
    }

    return GestureDetector(
      onDoubleTap: onAction,
      onLongPress: onAction,
      child: Tooltip(
        message: hasOvertime 
            ? "Straordinario Attivo" 
            : (viewMode != GanttCalendarViewMode.none 
                ? "Saturazione: ${(sat * 100).toStringAsFixed(0)}%$labelSuffix" 
                : "Doppio click per gestire"),
        child: Container(
          alignment: Alignment.center,
          color: bgColor,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    date.day.toString().padLeft(2, '0'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  if (hasOvertime) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.amber,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        "${mod!.straordinario!.numTecnici}t${mod.straordinario!.mezzaGiornata ? '½' : ''}",
                        style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: Colors.black),
                      ),
                    ),
                  ],
                ],
              ),
              Text(
                viewMode != GanttCalendarViewMode.none
                    ? "${dayNames[date.weekday - 1]}$labelSuffix"
                    : dayNames[date.weekday - 1],
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  color: viewMode != GanttCalendarViewMode.none && sat > 0.0
                      ? Theme.of(context).colorScheme.primary
                      : textColor.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
