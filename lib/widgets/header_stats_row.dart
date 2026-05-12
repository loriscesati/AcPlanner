import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/solver_state.dart';
import '../state/layout_state.dart';
import '../state/data_state.dart';
import '../state/app_config_state.dart';
import '../theme.dart';
import 'app_header.dart';

class StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final double progress;
  final String subtitle;
  final String tooltip;
  final VoidCallback? onTap;

  const StatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.progress,
    required this.subtitle,
    required this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 210,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: onTap != null ? color.withValues(alpha: 0.3) : color.withValues(alpha: 0.1)),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: onTap != null ? 0.08 : 0.04),
                blurRadius: 12,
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
                        title.contains("CHIUDI") ? value : "${(val * 100).toInt()}%",
                        style: TextStyle(
                          fontSize: (title.contains("CHIUDI") && value.length > 2) ? 12 : 14, 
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
                        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                    ),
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
          BoxShadow(color: colorScheme.onSurface.withValues(alpha: 0.1), blurRadius: 8, offset: const Offset(0, 4)),
        ],
      ),
      child: Icon(
        Icons.info_outline_rounded,
        size: 14,
        color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );
  }
}

class HeaderStatsRow extends StatelessWidget {
  final VoidCallback onShowProjects;
  const HeaderStatsRow({super.key, required this.onShowProjects});

  @override
  Widget build(BuildContext context) {
    final solver = context.watch<SolverState>();
    final layout = context.watch<LayoutState>();
    final colorScheme = Theme.of(context).colorScheme;
    
    return Row(
      children: [
        StatCard(
          title: "SATURAZIONE",
          value: layout.saturationText,
          icon: Icons.speed_rounded,
          color: colorScheme.secondary,
          progress: layout.saturationPercentage,
          subtitle: "Carico lavoro tecnici",
          tooltip: "Indica quanto tempo lavorativo dei tecnici è occupato rispetto alla capacità totale.",
        ),
        const SizedBox(width: 16),
        StatCard(
          title: "FURGONI",
          value: solver.vansText,
          icon: Icons.local_shipping_outlined,
          color: _vansColor(solver.vansRatio),
          progress: solver.vansUtilization,
          subtitle: "Furgoni liberi oggi",
          tooltip: "Percentuale di furgoni non impegnati oggi da Demo o in manutenzione.",
        ),
        const SizedBox(width: 16),
        StatCard(
          title: "AVANZAMENTO",
          value: layout.completionText,
          icon: Icons.trending_up_rounded,
          color: colorScheme.tertiary,
          progress: layout.completionPercentage,
          subtitle: "Ore fatte vs richieste",
          tooltip: "Rapporto tra ore pianificate e ore totali richieste dai task.",
        ),
        const SizedBox(width: 16),
        StatCard(
          title: "CANTIERI CHIUSI",
          value: "${layout.completedProjectsCount}",
          icon: Icons.task_alt_rounded,
          color: PlanningColors.highContrastPalette[40], 
          progress: layout.totalProjectsCount > 0 ? layout.completedProjectsCount / layout.totalProjectsCount : 0,
          subtitle: "Su ${layout.totalProjectsCount} totali",
          tooltip: layout.ganttLayout == null ? "Esegui prima un'ottimizzazione." : "Numero di cantieri completati (almeno Task A chiusa) rispetto al totale.",
          onTap: layout.ganttLayout == null ? null : onShowProjects,
        ),
        const SizedBox(width: 16),
        StatCard(
          title: "EFFICIENZA LOG.",
          value: solver.logisticEfficiencyText,
          icon: Icons.local_shipping_rounded,
          color: PlanningColors.highContrastPalette[30], 
          progress: solver.logisticEfficiency,
          subtitle: "Rapporto Lavoro/Viaggio",
          tooltip: "Qualità logistica dell'agenda basata sui tempi di spostamento.",
        ),
      ],
    );
  }

  Color _vansColor(double ratio) {
    if (ratio >= 0.5) return Colors.green;
    if (ratio >= 0.2) return Colors.orange;
    return Colors.red;
  }
}
