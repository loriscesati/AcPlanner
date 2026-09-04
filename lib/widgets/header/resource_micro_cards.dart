import 'package:flutter/material.dart';
import '../../state/data_state.dart';
import '../../state/app_config_state.dart';
import '../shared/dialog_frame.dart';
import '../dialogs/business_parameters_dialog.dart';
import 'package:provider/provider.dart';
import '../../state/solver_state.dart';

class ResourceMicroCards extends StatelessWidget {
  final DataState data;
  final AppConfigState config;

  const ResourceMicroCards({
    super.key,
    required this.data,
    required this.config,
  });

  void _openBusinessParameters(BuildContext context) {
    AppDialog.show(context: context, child: const BusinessParametersDialog());
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final solver = context.watch<SolverState>();
    final kpi = solver.kpiResult;

    final workload = kpi.totalNeededDays > 0 
        ? kpi.totalNeededDays.toDouble() 
        : data.calculateTotalWorkloadDays(config.hMax);
        
    final capacity = kpi.totalPlannedDays > 0 
        ? kpi.totalPlannedDays.toDouble() 
        : data.calculateTotalCapacityDays(
            nMax: config.nMax,
            referenceMonth: config.referenceMonth,
          );

    final ratio = capacity > 0 ? (workload / capacity) : 0.0;
    final percentage = (ratio * 100).toStringAsFixed(0);
    final isOverloaded = ratio > 1.0;
    final progressColor = isOverloaded
        ? colorScheme.error
        : (ratio > 0.85 ? Colors.amber.shade800 : Colors.teal);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. TECNICI (Badge Style - Azzurro come KPI Saturazione)
        _ResourceCard(
          icon: Icons.person_3_rounded,
          value: '${config.nMax}',
          color: colorScheme.secondary,
          tooltip:
              'Tecnici aziendali disponibili: ${config.nMax}. Clicca per aprire i Parametri Aziendali.',
          onTap: () => _openBusinessParameters(context),
        ),
        const SizedBox(width: 10),

        // 2. FURGONI (Badge Style - Verde)
        _ResourceCard(
          icon: Icons.directions_car_filled_rounded,
          value: '${config.vansCount}',
          color: Colors.teal,
          tooltip:
              'Flotta furgoni disponibile: ${config.vansCount}. Clicca per aprire i Parametri Aziendali.',
          onTap: () => _openBusinessParameters(context),
        ),

        if (data.isDataLoaded) const SizedBox(width: 10),
        if (data.isDataLoaded)
          _ResourceCard(
            icon: isOverloaded
                ? Icons.data_thresholding_rounded
                : Icons.auto_graph_rounded,
            value: '$percentage%',
            color: progressColor,
            showProgress: true,
            progressRatio: ratio.clamp(0.0, 1.0),
            tooltip:
                'Carico mensile stimato: ${workload.toStringAsFixed(0)}gg su ${capacity.toStringAsFixed(0)}gg ($percentage%)',
          ),
      ],
    );
  }
}

class _ResourceCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final Color color;
  final String tooltip;
  final VoidCallback? onTap;
  final bool showProgress;
  final double progressRatio;

  const _ResourceCard({
    required this.icon,
    required this.value,
    required this.color,
    required this.tooltip,
    this.onTap,
    this.showProgress = false,
    this.progressRatio = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Cerchio contenitore icona
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: color.withValues(alpha: 0.35),
                      width: 1.5,
                    ),
                  ),
                  child: Center(child: Icon(icon, size: 20, color: color)),
                ),

                // Notification Badge Android Style (In alto a destra)
                Positioned(
                  top: -2,
                  right: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      minHeight: 18,
                    ),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.4),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        value,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (showProgress) const SizedBox(height: 2),
          if (showProgress)
            SizedBox(
              width: 36,
              height: 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: progressRatio,
                  backgroundColor: color.withValues(alpha: 0.2),
                  color: color,
                ),
              ),
            ),
        ],
      ),
    );

    return Tooltip(
      message: tooltip,
      child: onTap != null
          ? InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(24),
              child: content,
            )
          : content,
    );
  }
}
