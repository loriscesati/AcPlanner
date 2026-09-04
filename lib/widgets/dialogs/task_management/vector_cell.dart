import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../models/planner_models.dart';
import '../../../state/app_config_state.dart';
import '../../../state/data_state.dart';
import '../../../theme.dart';
import '../../../core/app_design_tokens.dart';
import 'vector_edit_dialog.dart';
import '../../shared/dialog_frame.dart';

class VectorCell extends StatefulWidget {
  final TaskModel task;
  final List<int> defaultVector;
  final DataState data;
  final Color rowTextColor;
  final ColorScheme colorScheme;

  const VectorCell({
    super.key,
    required this.task,
    required this.defaultVector,
    required this.data,
    required this.rowTextColor,
    required this.colorScheme,
  });

  @override
  State<VectorCell> createState() => _VectorCellState();
}

class _VectorCellState extends State<VectorCell> {
  void _openEditDialog() {
    final config = context.read<AppConfigState>();
    AppDialog.show<void>(
      context: context,
      child: VectorEditDialog(
        task: widget.task,
        defaultVector: widget.defaultVector,
        data: widget.data,
        hMax: config.hMax,
        overtimeLimit: config.overtimeLimit,
        colorScheme: widget.colorScheme,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigState>();

    final List<int> rawTheoreticalVector = widget.task.calculateRequiredWorkforceVector(
      hMax: config.hMax,
      overtimeLimit: config.overtimeLimit,
      ignoreCustom: true,
      rawTheoretical: true,
    );

    final List<int> activeVector = widget.task.customVector ?? widget.task.calculateRequiredWorkforceVector(
      hMax: config.hMax,
      overtimeLimit: config.overtimeLimit,
      ignoreCustom: true,
    );

    final int rawSum = rawTheoreticalVector.fold(0, (a, b) => a + b);
    final int activeSum = activeVector.fold(0, (a, b) => a + b);

    Color vectorColor = widget.rowTextColor;
    if (activeSum > rawSum) {
      vectorColor = widget.colorScheme.secondary; // Blu per eccesso di personale
    } else if (activeSum < rawSum) {
      final ganttColors = Theme.of(context).extension<GanttThemeColors>();
      vectorColor = ganttColors?.warningSem ?? widget.colorScheme.primary; // Giallo/Arancio per straordinari
    }

    final displayText = activeVector.join(', ');
    final effectiveColor = vectorColor.withValues(alpha: 0.75);

    String tooltipMessage = "Composizione della squadra standard senza straordinari";
    if (activeSum > rawSum) {
      tooltipMessage = "Blu: Squadra allargata rispetto alla stima teorica";
    } else if (activeSum < rawSum) {
      tooltipMessage = "Arancione: Richiede l'uso di straordinari per completare le ore";
    }

    return SizedBox(
      height: 34,
      child: Tooltip(
        message: tooltipMessage,
        child: InkWell(
          onTap: _openEditDialog,
          borderRadius: AppBorderRadius.radiusM,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: vectorColor.withValues(alpha: 0.05),
              borderRadius: AppBorderRadius.radiusM,
              border: Border.all(
                color: vectorColor.withValues(alpha: 0.25),
                width: 1.0,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    displayText,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: effectiveColor,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  Icons.edit_rounded,
                  size: 14,
                  color: vectorColor.withValues(alpha: 0.45),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
