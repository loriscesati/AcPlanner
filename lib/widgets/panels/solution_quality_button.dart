import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/solver_state.dart';
import '../../state/data_state.dart';
import '../../models/planner_models.dart';
import '../../state/app_config_state.dart';
import '../shared/dialog_frame.dart';

/// Bottone compatto che mostra le metriche di qualità in un popover al click.
class SolutionQualityButton extends StatelessWidget {
  final LastRunSummary summary;

  const SolutionQualityButton({super.key, required this.summary});

  void _showQualityPopover(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final solver = context.read<SolverState>();
    final kpi = solver.kpiResult;

    // Giornate non sfruttate (idle technician-days)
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

          final demoCount = mod?.demo ?? 0;
          final meccanicoCount = mod?.meccanico ?? 0;
          final double cap = (config.vansCount - demoCount - meccanicoCount)
              .clamp(0, config.vansCount)
              .toDouble();

          if (cap > 0.0) {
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
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "Metriche calcolate dal Solver V2",
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                children: [
                  _buildMetricRow(
                    context,
                    "Cantieri Completati",
                    "${summary.completedTasks} su ${summary.startedTasks} iniziati",
                    Icons.task_alt_rounded,
                  ),
                  const SizedBox(height: 8),
                  _buildMetricRow(
                    context,
                    "Giornate Uomo Inverse (Spreco)",
                    "$idleTechDays giornate perse",
                    Icons.trending_down_rounded,
                  ),
                  const SizedBox(height: 8),
                  _buildMetricRow(
                    context,
                    "Giorni Flotta Furgoni Satura",
                    "$daysVansSaturated giorni",
                    Icons.local_shipping_rounded,
                  ),
                  if (kpi.tasksWithMultiBlock != null) ...[
                    const SizedBox(height: 8),
                    _buildMetricRow(
                      context,
                      "Cantieri Frammentati",
                      "${kpi.tasksWithMultiBlock} cantieri",
                      Icons.call_split_rounded,
                      onTap: () {
                        final dataState = context.read<DataState>();
                        final frags = _calculateMultiBlockDetails(
                          solver.schedule ?? [],
                          dataState,
                        );
                        if (frags.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                "Nessun cantiere frammentato rilevato.",
                              ),
                            ),
                          );
                          return;
                        }

                        Navigator.pop(context);
                        AppDialog.show(
                          context: context,
                          child: BaseDialogFrame(
                            width: 500,
                            height: 400,
                            onClose: () => Navigator.pop(context),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  "Dettaglio Frammentazioni",
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Expanded(
                                  child: ListView.separated(
                                    itemCount: frags.length,
                                    separatorBuilder:
                                        (ctx, i) =>
                                            const Divider(height: 1),
                                    itemBuilder: (ctx, i) {
                                      final f = frags[i];
                                      return ListTile(
                                        dense: true,
                                        title: Text(
                                          "Cantiere ${f.taskId}",
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        subtitle: Text(
                                          "Spezzato in ${f.numBlocks} blocchi (${f.nonWorkingDaysInBetween} gg persi tra un blocco e l'altro)",
                                        ),
                                        trailing: Icon(
                                          Icons.warning_amber_rounded,
                                          color: Colors.amber.shade800,
                                          size: 20,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                  if (kpi.alignmentToTargetTeamNonTerminal != null) ...[
                    const SizedBox(height: 8),
                    _buildMetricRow(
                      context,
                      "Allineamento Team Target",
                      "${(kpi.alignmentToTargetTeamNonTerminal! * 100).toStringAsFixed(1)}%",
                      Icons.group_rounded,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<_MultiBlockTaskInfo> _calculateMultiBlockDetails(
    List<ScheduleEntry> schedule,
    DataState data,
  ) {
    if (schedule.isEmpty) return [];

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
