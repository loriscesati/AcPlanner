import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/solver_state.dart';
import '../../state/layout_state.dart';
import '../../state/data_state.dart';
import '../../models/planner_models.dart';
import '../../state/app_config_state.dart';
import '../../core/date_utils.dart';
import '../../theme.dart';
import '../shared/dialog_frame.dart';

class StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final double progress;
  final String subtitle;
  final String? subtitle2;
  final String tooltip;
  final VoidCallback? onTap;
  final bool isSelected;

  const StatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.progress,
    required this.subtitle,
    this.subtitle2,
    required this.tooltip,
    this.onTap,
    this.isSelected = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return MouseRegion(
      cursor: onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 210,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected
                ? color.withValues(alpha: 0.05)
                : colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? color
                  : (onTap != null
                        ? color.withValues(alpha: 0.3)
                        : color.withValues(alpha: 0.1)),
              width: isSelected ? 2.5 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: color.withValues(
                  alpha: isSelected ? 0.15 : (onTap != null ? 0.08 : 0.04),
                ),
                blurRadius: isSelected ? 16 : 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              TweenAnimationBuilder<double>(
                duration: const Duration(milliseconds: 800),
                curve: Curves.easeOutCubic,
                tween: Tween(begin: 0, end: progress),
                builder: (context, val, _) {
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 52,
                        height: 52,
                        child: CircularProgressIndicator(
                          value: val.clamp(0.01, 1.0),
                          strokeWidth: 6,
                          backgroundColor: color.withValues(alpha: 0.1),
                          valueColor: AlwaysStoppedAnimation<Color>(color),
                          strokeCap: StrokeCap.round,
                        ),
                      ),
                      Text(
                        title.contains("CHIUDI")
                            ? value
                            : "${(val * 100).toInt()}%",
                        style: TextStyle(
                          fontSize:
                              (title.contains("CHIUDI") && value.length > 2)
                              ? 12
                              : 14,
                          fontWeight: FontWeight.w900,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 12, color: color),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.2,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        InfoIcon(tooltip: tooltip),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.6,
                        ),
                      ),
                    ),
                    if (subtitle2 != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle2!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class InfoIcon extends StatelessWidget {
  final String tooltip;
  const InfoIcon({super.key, required this.tooltip});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (tooltip.isEmpty) return const SizedBox.shrink();
    return Tooltip(
      message: tooltip,
      textStyle: TextStyle(fontSize: 12, color: colorScheme.onSurface),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: colorScheme.onSurface.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(
        Icons.info_outline_rounded,
        size: 14,
        color: Theme.of(
          context,
        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );
  }
}

/// Dashboard Strip — riga KPI dedicata, separata dall'header.
/// Sostituisce il vecchio HeaderStatsRow che era inline nella command bar.
class DashboardStrip extends StatelessWidget {
  const DashboardStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final solver = context.watch<SolverState>();
    final layout = context.watch<LayoutState>();
    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              StatCard(
                title: "SATURAZIONE",
                value: solver.isCapacityZero
                    ? "—"
                    : "${solver.currentSaturation.toStringAsFixed(1)}%",
                icon: Icons.speed_rounded,
                color: colorScheme.secondary,
                progress: solver.currentSaturation / 100.0,
                subtitle: "Carico lavoro tecnici",
                tooltip:
                    "Indica quanto tempo lavorativo dei tecnici è occupato rispetto alla capacità totale.",
                isSelected:
                    layout.calendarViewMode == GanttCalendarViewMode.saturation,
                onTap: () => layout.setCalendarViewMode(
                  GanttCalendarViewMode.saturation,
                ),
              ),
              StatCard(
                title: "FURGONI",
                value: solver.vansText,
                icon: Icons.local_shipping_outlined,
                color: colorScheme.tertiary,
                progress: solver.vansUtilization,
                subtitle: "Media furgoni liberi",
                subtitle2: solver.vansText,
                tooltip:
                    "Media di furgoni non impegnati nell'intero orizzonte temporale schedulato.",
                isSelected:
                    layout.calendarViewMode == GanttCalendarViewMode.vans,
                onTap: () =>
                    layout.setCalendarViewMode(GanttCalendarViewMode.vans),
              ),
              StatCard(
                title: "CANTIERI CHIUSI",
                value: "${solver.completedTasksCount}",
                icon: Icons.task_alt_rounded,
                color: PlanningColors.highContrastPalette[40],
                progress: solver.totalProjectsCount > 0
                    ? solver.completedTasksCount / solver.totalProjectsCount
                    : 0.0,
                subtitle: "Su ${solver.totalProjectsCount} totali",
                tooltip: layout.ganttLayout == null
                    ? "Esegui prima un'ottimizzazione."
                    : "Numero di cantieri completati (almeno Task A chiusa) rispetto al totale.",
                onTap: null,
              ),
              if (solver.lastRunSummary != null)
                _SolutionQualityButton(summary: solver.lastRunSummary!),
            ],
          ),
        ),
      ],
    );
  }
}

/// Bottone compatto che mostra le metriche di qualità in un popover al click.
/// Sostituisce il vecchio SolutionQualityPanel inline che causava layout shift.
class _SolutionQualityButton extends StatelessWidget {
  final LastRunSummary summary;

  const _SolutionQualityButton({required this.summary});

  void _showQualityPopover(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final solver = context.read<SolverState>();
    final kpi = solver.kpiResult;

    // Giornate non sfruttate (idle technician-days)
    // Mostra direttamente la somma delle differenze di tutti i giorni,
    // calcolate esattamente con la logica della KPI "Saturazione" nel calendario.
    int idleTechDays = 0;
    if (solver.schedule != null) {
      final data = context.read<DataState>();
      final config = context.read<AppConfigState>();

      final Set<DateTime> datesInSchedule = solver.schedule!
          .map((e) => DateTime(e.date.year, e.date.month, e.date.day))
          .toSet();

      if (datesInSchedule.isNotEmpty) {
        final DateTime firstDate = datesInSchedule.reduce(
          (a, b) => a.isBefore(b) ? a : b,
        );
        final int primaryMonth = firstDate.month;
        final int primaryYear = firstDate.year;
        final int daysInMonth = DateTime(primaryYear, primaryMonth + 1, 0).day;

        for (int i = 1; i <= daysInMonth; i++) {
          final DateTime dayDate = DateTime(primaryYear, primaryMonth, i);
          final normalized = DateTime(dayDate.year, dayDate.month, dayDate.day);
          final mod = data.modifiers[normalized];

          // Calcolo capacità esattamente speculare a GanttDateHeader
          double cap = 0.0;
          if (mod?.straordinario != null) {
            cap = mod!.straordinario!.numTecnici.toDouble();
          } else if (dayDate.weekday == DateTime.sunday) {
            cap = 0.0;
          } else if (mod != null && mod.chiusuraAziendale) {
            cap = 0.0;
          } else if (dayDate.weekday == DateTime.saturday) {
            cap = 0.0;
          } else {
            final int effectiveNMax =
                (config.nMax -
                        (mod?.tecnicoIndisponibile ?? 0) -
                        (mod?.demo ?? 0))
                    .clamp(0, config.nMax);
            cap = effectiveNMax.toDouble();
          }

          if (cap > 0.0) {
            // Conteggio dei tecnici pianificati per cantiere reale nello schedule
            final double scheduled = solver.schedule!
                .where(
                  (e) =>
                      DateTime(e.date.year, e.date.month, e.date.day) ==
                      normalized,
                )
                .length
                .toDouble();

            final int idleToday = (cap - scheduled).clamp(0.0, cap).toInt();
            idleTechDays += idleToday;
          }
        }
      }
    }

    // Giorni furgoni saturi: giorni in cui la saturazione dei furgoni ha raggiunto il 100%
    // (ovvero numeratore degli occupati == denominatore della capacità).
    int daysVansSaturated = 0;
    if (solver.schedule != null) {
      final data = context.read<DataState>();
      final config = context.read<AppConfigState>();

      final Set<DateTime> datesInSchedule = solver.schedule!
          .map((e) => DateTime(e.date.year, e.date.month, e.date.day))
          .toSet();

      if (datesInSchedule.isNotEmpty) {
        final DateTime firstDate = datesInSchedule.reduce(
          (a, b) => a.isBefore(b) ? a : b,
        );
        final int primaryMonth = firstDate.month;
        final int primaryYear = firstDate.year;
        final int daysInMonth = DateTime(primaryYear, primaryMonth + 1, 0).day;

        for (int i = 1; i <= daysInMonth; i++) {
          final DateTime dayDate = DateTime(primaryYear, primaryMonth, i);
          final normalized = DateTime(dayDate.year, dayDate.month, dayDate.day);
          final mod = data.modifiers[normalized];

          // Calcolo capacità furgoni speculare a GanttDateHeader
          final demoCount = mod?.demo ?? 0;
          final meccanicoCount = mod?.meccanico ?? 0;
          final double cap = (config.vansCount - demoCount - meccanicoCount)
              .clamp(0, config.vansCount)
              .toDouble();

          if (cap > 0.0) {
            // Conteggio furgoni occupati (numero di cantieri distinti attivi) speculare a GanttDateHeader
            final double scheduled = solver.schedule!
                .where(
                  (e) =>
                      DateTime(e.date.year, e.date.month, e.date.day) ==
                      normalized,
                )
                .map((e) => e.taskId)
                .toSet()
                .length
                .toDouble();

            if (scheduled >= cap) {
              daysVansSaturated++;
            }
          }
        }
      }
    }

    AppDialog.show(
      context: context,
      child: BaseDialogFrame(
        width: 450,
        height: 380,
        onClose: () => Navigator.pop(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.analytics_rounded,
                    color: colorScheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "QUALITÀ SOLUZIONE",
                      style: TextStyle(
                        fontFamily: 'Neuropol',
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      "Indicatori dell'ultimo run",
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 24),
            _buildMetricRow(
              context,
              "Cantieri completati",
              "${summary.completedTasks}/${kpi.totalProjects}",
              Icons.check_circle_outline_rounded,
            ),
            const SizedBox(height: 12),
            _buildMetricRow(
              context,
              "Task frammentati",
              "${summary.tasksWithMultiBlock}",
              Icons.view_column_rounded,
              onTap: summary.tasksWithMultiBlock > 0
                  ? () => _showMultiBlockDetailsDialog(context)
                  : null,
            ),
            const SizedBox(height: 12),
            _buildMetricRow(
              context,
              "Giornate non sfruttate",
              "$idleTechDays gg-tecnico",
              Icons.person_off_rounded,
            ),
            const SizedBox(height: 12),
            _buildMetricRow(
              context,
              "Giornate furgoni limitati",
              "$daysVansSaturated gg",
              Icons.local_shipping_outlined,
            ),
          ],
        ),
      ),
    );
  }

  void _showMultiBlockDetailsDialog(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final list = _getMultiBlockTasks(context);

    AppDialog.show(
      context: context,
      child: BaseDialogFrame(
        width: 500,
        height: 480,
        onClose: () => Navigator.pop(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.view_column_rounded,
                    color: colorScheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "CANTIERI MULTIBLOCCO",
                        style: TextStyle(
                          fontFamily: 'Neuropol',
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        "Elenco dei cantieri frammentati",
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Expanded(
              child: list.isEmpty
                  ? const Center(
                      child: Text("Nessun cantiere multiblocco rilevato."),
                    )
                  : ListView.separated(
                      itemCount: list.length,
                      separatorBuilder: (context, index) =>
                          const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = list[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.taskId.formattedTaskId,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    "Volte di frammentazione: ${item.numBlocks - 1}",
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    "Giorni non lavorativi in mezzo: ${item.nonWorkingDaysInBetween}",
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<_MultiBlockTaskInfo> _getMultiBlockTasks(BuildContext context) {
    final solver = context.read<SolverState>();
    final data = context.read<DataState>();
    final schedule = solver.schedule;
    if (schedule == null || schedule.isEmpty) return [];

    final dates = schedule.map((e) => e.date).toList()..sort();
    if (dates.isEmpty) return [];
    final start = dates.first;
    final end = dates.last;

    final List<DateTime> workableDays = [];
    DateTime curr = start;
    while (!curr.isAfter(end)) {
      final isWeekend = curr.weekday >= 6;
      final mod = data.modifiers[DateTime(curr.year, curr.month, curr.day)];
      final isClosed = mod?.chiusuraAziendale ?? false;
      final hasOvertime = mod?.straordinario != null;

      bool isWorkable = true;
      if (isWeekend || isClosed) {
        if (!hasOvertime) {
          isWorkable = false;
        }
      }
      if (isWorkable) {
        workableDays.add(DateTime(curr.year, curr.month, curr.day));
      }
      curr = curr.add(const Duration(days: 1));
    }

    final workableDaysSet = workableDays
        .map((d) => DateTime(d.year, d.month, d.day))
        .toSet();

    final Map<String, List<ScheduleEntry>> scheduleByTask = {};
    for (var entry in schedule) {
      scheduleByTask.putIfAbsent(entry.taskId, () => []).add(entry);
    }

    final List<_MultiBlockTaskInfo> result = [];

    scheduleByTask.forEach((tid, entries) {
      final workedDates =
          entries
              .map((e) => DateTime(e.date.year, e.date.month, e.date.day))
              .toSet()
              .toList()
            ..sort();
      if (workedDates.isEmpty) return;

      int blocks = 0;
      for (int i = 0; i < workableDays.length; i++) {
        final d = workableDays[i];
        final isWorked = workedDates.contains(d);
        if (isWorked) {
          if (i == 0) {
            blocks++;
          } else {
            final prevD = workableDays[i - 1];
            final prevWorked = workedDates.contains(prevD);
            if (!prevWorked) {
              blocks++;
            }
          }
        }
      }

      if (blocks > 1) {
        final firstD = workedDates.first;
        final lastD = workedDates.last;
        int nonWorkingInBetween = 0;

        DateTime temp = firstD;
        while (!temp.isAfter(lastD)) {
          final normalizedTemp = DateTime(temp.year, temp.month, temp.day);
          if (!workableDaysSet.contains(normalizedTemp)) {
            nonWorkingInBetween++;
          }
          temp = temp.add(const Duration(days: 1));
        }

        result.add(
          _MultiBlockTaskInfo(
            taskId: tid,
            numBlocks: blocks,
            nonWorkingDaysInBetween: nonWorkingInBetween,
          ),
        );
      }
    });

    return result;
  }

  Widget _buildMetricRow(
    BuildContext context,
    String label,
    String value,
    IconData icon, {
    VoidCallback? onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final Widget content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: colorScheme.primary.withValues(alpha: 0.7),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: colorScheme.onSurface,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
          ],
        ],
      ),
    );

    if (onTap != null) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: content,
        ),
      );
    }
    return content;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _showQualityPopover(context),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colorScheme.primary.withValues(alpha: 0.2),
            ),
            boxShadow: [
              BoxShadow(
                color: colorScheme.primary.withValues(alpha: 0.06),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.analytics_rounded,
                  size: 18,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "QUALITÀ",
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    "${summary.completedTasks}/${summary.startedTasks} chiusi",
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.open_in_new_rounded,
                size: 12,
                color: colorScheme.primary.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MultiBlockTaskInfo {
  final String taskId;
  final int numBlocks;
  final int nonWorkingDaysInBetween;

  _MultiBlockTaskInfo({
    required this.taskId,
    required this.numBlocks,
    required this.nonWorkingDaysInBetween,
  });
}
