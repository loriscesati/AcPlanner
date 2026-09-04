import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/solver_state.dart';
import '../../state/layout_state.dart';
import '../../theme.dart';
import 'stat_card.dart';
import 'solution_quality_button.dart';

/// Dashboard Strip — riga KPI dedicata, separata dall'header.
/// Sostituisce il vecchio HeaderStatsRow che era inline nella command bar.
class DashboardStrip extends StatelessWidget {
  const DashboardStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final solver = context.watch<SolverState>();
    final layout = context.watch<LayoutState>();
    final colorScheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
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
                const SizedBox(width: 8),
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
                const SizedBox(width: 8),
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
                if (solver.lastRunSummary != null) ...[
                  const SizedBox(width: 8),
                  SolutionQualityButton(summary: solver.lastRunSummary!),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
