import 'package:flutter/material.dart';
import '../../models/planner_models.dart';
import '../../state/app_config_state.dart';
import '../../state/layout_state.dart';
import 'gantt_canvas_date_sidebar.dart';

abstract final class GanttDatePresentation {
  static double getPersonnelCapacity(
    DateTime targetDate,
    Map<DateTime, DayCapacityModifiers> modifiers,
    AppConfigState config,
  ) {
    final normalized = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final mod = modifiers[normalized];
    if (mod?.straordinario != null) {
      return mod!.straordinario!.numTecnici.toDouble();
    }
    if (targetDate.weekday == DateTime.sunday) return 0.0;
    if (mod != null && mod.chiusuraAziendale) return 0.0;
    if (targetDate.weekday == DateTime.saturday) return 0.0;

    final int effectiveNMax =
        (config.nMax - (mod?.tecnicoIndisponibile ?? 0) - (mod?.demo ?? 0))
            .clamp(0, config.nMax);
    return effectiveNMax.toDouble();
  }

  static double getScheduledPersonnel(
    DateTime targetDate,
    List<ScheduleEntry>? schedule,
  ) {
    if (schedule == null) return 0.0;
    final normalized = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    return schedule
        .where(
          (e) => DateTime(e.date.year, e.date.month, e.date.day) == normalized,
        )
        .length
        .toDouble();
  }

  static double getScheduledVans(
    DateTime targetDate,
    List<ScheduleEntry>? schedule,
  ) {
    if (schedule == null) return 0.0;
    final normalized = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final dayEntries = schedule
        .where(
          (e) => DateTime(e.date.year, e.date.month, e.date.day) == normalized,
        )
        .toList();

    final Map<String, int> techsPerTask = {};
    for (final entry in dayEntries) {
      if (entry.taskId.isEmpty || entry.taskId == '__idle__') continue;
      techsPerTask[entry.taskId] = (techsPerTask[entry.taskId] ?? 0) + 1;
    }

    int totalVans = 0;
    techsPerTask.forEach((taskId, techsCount) {
      totalVans += (techsCount + 2) ~/ 3;
    });

    return totalVans.toDouble();
  }

  static double getVansCapacity(
    DateTime targetDate,
    Map<DateTime, DayCapacityModifiers> modifiers,
    AppConfigState config,
  ) {
    final normalized = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final mod = modifiers[normalized];
    final demoCount = mod?.demo ?? 0;
    final meccanicoCount = mod?.meccanico ?? 0;
    return (config.vansCount - demoCount - meccanicoCount)
        .clamp(0, config.vansCount)
        .toDouble();
  }

  static GanttCanvasDateRow buildCalendarDayPresentation({
    required DateTime date,
    required int rowIndex,
    required bool isWeekend,
    required bool isCompanyClosure,
    required Map<DateTime, DayCapacityModifiers> modifiers,
    required AppConfigState config,
    required List<ScheduleEntry>? schedule,
    required GanttCalendarViewMode viewMode,
    required ColorScheme colorScheme,
  }) {
    const dayNames = ["LUN", "MAR", "MER", "GIO", "VEN", "SAB", "DOM"];
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final mod = modifiers[normalizedDate];
    final hasOvertime = mod?.straordinario != null;
    final isClosed = isCompanyClosure || (mod?.chiusuraAziendale ?? false);

    Color textColor = Colors.grey[700]!;
    Color bgColor = rowIndex.isEven ? const Color(0xFFF8F8F8) : Colors.white;

    double sat = 0.0;
    String labelSuffix = "";
    if (viewMode == GanttCalendarViewMode.saturation) {
      final double cap = getPersonnelCapacity(date, modifiers, config);
      final double scheduled = getScheduledPersonnel(date, schedule);
      sat = cap > 0.0 ? (scheduled / cap).clamp(0.0, 1.0) : 0.0;
      labelSuffix = " (${scheduled.toInt()}/${cap.toInt()})";
    } else if (viewMode == GanttCalendarViewMode.vans) {
      final double cap = getVansCapacity(date, modifiers, config);
      final double scheduled = getScheduledVans(date, schedule);
      sat = cap > 0.0 ? (scheduled / cap).clamp(0.0, 1.0) : 0.0;
      labelSuffix = " (${scheduled.toInt()}/${cap.toInt()})";
    }

    if (viewMode != GanttCalendarViewMode.none && sat > 0.0) {
      final targetColor = viewMode == GanttCalendarViewMode.saturation
          ? colorScheme.secondary
          : colorScheme.tertiary;
      final double satExponential = sat * sat;
      final double targetAlpha = (satExponential * 0.8).clamp(0.05, 0.8);
      bgColor = Color.lerp(bgColor, targetColor, targetAlpha)!;
    } else if ((isWeekend || isClosed) && !hasOvertime) {
      textColor = Colors.grey[400]!;
      bgColor = const Color(0xFFEEEEEE);
    }

    final String dayName = dayNames[date.weekday - 1];
    final String secondaryLabel = viewMode != GanttCalendarViewMode.none
        ? "$dayName$labelSuffix"
        : dayName;

    final Color secondaryTextColor =
        viewMode != GanttCalendarViewMode.none && sat > 0.0
        ? colorScheme.primary
        : textColor.withValues(alpha: 0.7);

    final String? overtimeBadgeText = hasOvertime
        ? "${mod!.straordinario!.numTecnici}t${mod.straordinario!.mezzaGiornata ? '½' : ''}"
        : null;

    final String tooltipText = hasOvertime
        ? "Straordinario Attivo"
        : (viewMode != GanttCalendarViewMode.none
              ? "Saturazione: ${(sat * 100).toStringAsFixed(0)}%$labelSuffix"
              : "Doppio click per gestire");

    return GanttCanvasDateRow(
      date: date,
      isWeekend: isWeekend,
      isCompanyClosure: isClosed,
      heatmapBackgroundColor: bgColor,
      heatmapForegroundColor: textColor,
      secondaryTextColor: secondaryTextColor,
      secondaryLabel: secondaryLabel,
      overtimeBadgeText: overtimeBadgeText,
      tooltipText: tooltipText,
    );
  }
}

