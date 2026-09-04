import 'package:flutter/material.dart';
import '../../core/app_logger.dart';

class SolverDiagnosticsSection extends StatelessWidget {
  final String taskId;
  final Map<String, dynamic>? solverDiagnostics;

  const SolverDiagnosticsSection({
    super.key,
    required this.taskId,
    required this.solverDiagnostics,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (solverDiagnostics == null) {
      return const SizedBox.shrink();
    }

    final tasksMap = solverDiagnostics!['tasks'] as Map<String, dynamic>?;
    if (tasksMap == null || !tasksMap.containsKey(taskId)) {
      return const SizedBox.shrink();
    }

    final taskDiag = tasksMap[taskId] as Map<String, dynamic>?;
    if (taskDiag == null) {
      return const SizedBox.shrink();
    }

    assert(!taskDiag.containsKey('colIndex'), 'Sanity check: task details diagnostic has colIndex');
    assert(!taskDiag.containsKey('technicianIndex'), 'Sanity check: task details diagnostic has technicianIndex');
    assert(!taskDiag.containsKey('technicianId'), 'Sanity check: task details diagnostic has technicianId');

    final targetTech = taskDiag['targetTech'] ?? 0;
    final workedDays = taskDiag['workedDays'] ?? 0;
    final numBlocks = taskDiag['numBlocks'] ?? 0;
    final terminalDayTechs = taskDiag['terminalDayTechs'];
    final isCompletedSolver = taskDiag['isCompletedSolver'] ?? false;
    final isCompletedReal = taskDiag['isCompletedReal'] ?? false;

    AppLogger.info('SOLVER', 'TASK_DETAILS_V2_DIAGNOSTICS_RENDERED task=$taskId');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "DIAGNOSTICA SOLVER V2",
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.0, color: colorScheme.primary),
        ),
        const SizedBox(height: 10),
        Card(
          elevation: 0,
          color: colorScheme.secondaryContainer.withValues(alpha: 0.1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colorScheme.secondaryContainer.withValues(alpha: 0.2)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildDiagRow(context, "Target Tecnici", "$targetTech"),
                const Divider(height: 12, thickness: 0.3),
                _buildDiagRow(context, "Blocchi Distinti", "$numBlocks"),
                const Divider(height: 12, thickness: 0.3),
                _buildDiagRow(context, "Giorni Lavorati", "$workedDays"),
                if (terminalDayTechs != null) ...[
                  const Divider(height: 12, thickness: 0.3),
                  _buildDiagRow(context, "Team Ultimo Giorno", "$terminalDayTechs"),
                ],
                const Divider(height: 12, thickness: 0.3),
                _buildDiagRow(
                  context,
                  "Stato Solver",
                  isCompletedSolver ? "Completato" : (workedDays > 0 ? "Avviato" : "Non Avviato"),
                  valueColor: isCompletedSolver
                      ? colorScheme.tertiary
                      : (workedDays > 0 ? colorScheme.secondary : colorScheme.onSurfaceVariant),
                ),
                const Divider(height: 12, thickness: 0.3),
                _buildDiagRow(
                  context,
                  "Completato Reale",
                  isCompletedReal ? "Sì" : "No",
                  valueColor: isCompletedReal ? Colors.green : Colors.red,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDiagRow(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 12,
            color: valueColor ?? colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}
