import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/solver_state.dart';
import '../../state/data_state.dart';
import '../../models/planner_models.dart';
import '../shared/app_notification.dart';

import 'task_info_section.dart';
import 'task_constraints_section.dart';
import 'task_solver_diagnostics_section.dart';

class DetailsPanel extends StatelessWidget {
  const DetailsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final solver = context.watch<SolverState>();
    final data = context.watch<DataState>();
    
    final taskId = solver.selectedTaskId;
    if (taskId == null) {
      return _buildEmptyState(context, colorScheme);
    }

    TaskModel? task;
    try {
      task = data.tasks.firstWhere((t) => t.id == taskId);
    } catch (_) {
      if (data.tasks.isNotEmpty) {
        task = data.tasks.first;
      }
    }

    if (task == null) {
      return _buildEmptyState(context, colorScheme);
    }

    final planned = solver.getPianificate(task.id);
    final progress = task.oreTot > 0 ? (planned / task.oreTot).clamp(0.0, 1.0) : 0.0;
    final isDone = progress >= 0.99;

    return Container(
      width: 380,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(left: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.3), width: 1)),
      ),
      child: Column(
        children: [
          _buildHeader(context, task, isDone, colorScheme),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 24, 24),
              children: [
                ProgressSection(
                  progress: progress,
                  planned: planned,
                  total: task.oreTot,
                  colorScheme: colorScheme,
                ),
                const SizedBox(height: 24),
                GeneralInfoSection(task: task),
                const SizedBox(height: 24),
                ConstraintsSection(task: task, dataState: data),
                if (solver.solverDiagnostics != null) ...[
                  const SizedBox(height: 24),
                  SolverDiagnosticsSection(
                    taskId: taskId,
                    solverDiagnostics: solver.solverDiagnostics,
                  ),
                ],
              ],
            ),
          ),
          _buildFooter(context),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, ColorScheme colorScheme) {
    return Container(
      width: 380,
      color: colorScheme.surface,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.assignment_outlined, size: 48, color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3)),
            const SizedBox(height: 16),
            Text(
              "Nessun cantiere selezionato",
              style: TextStyle(fontWeight: FontWeight.bold, color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Text(
              "Clicca su un cantiere per vederne i dettagli",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, TaskModel task, bool isDone, ColorScheme colorScheme) {
    final statusLabel = isDone 
        ? "COMPLETATO" 
        : (task.isStarted ? "IN CORSO" : "DA FARE");
    
    final Color badgeColor = isDone 
        ? Colors.green 
        : (task.isStarted ? Colors.orange : Colors.grey);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 48, 16, 20),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.2))),
        color: colorScheme.surfaceContainerLowest,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(color: badgeColor, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.5),
                ),
              ),
              if (task.isFixed || task.preemptionLock) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colorScheme.primary.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_rounded, size: 12, color: colorScheme.primary),
                      const SizedBox(width: 4),
                      Text(
                        task.isFixed ? "DATA FISSA" : "BLOCCATO",
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const Spacer(),
              if (context.watch<DataState>().isTaskModified(task.id))
                IconButton(
                  tooltip: "Ripristina valori originali Excel",
                  icon: Icon(Icons.settings_backup_restore_rounded, size: 20, color: colorScheme.primary),
                  onPressed: () {
                    context.read<DataState>().restoreOriginalTask(task.id);
                    AppNotification.showInfo(
                      context,
                      "Cantiere ${task.id} ripristinato ai valori originali.",
                      duration: const Duration(seconds: 2),
                    );
                  },
                ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () => context.read<SolverState>().setSelectedTask(null),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  task.id,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.5),
                ),
              ),
              if (task.isFixed || task.preemptionLock)
                Tooltip(
                  message: task.isFixed ? "Data fissa impostata" : "Cantiere bloccato",
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(alpha: 0.3),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.lock_rounded, size: 16, color: colorScheme.primary),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.2))),
      ),
      child: FilledButton(
        onPressed: () => context.read<SolverState>().setSelectedTask(null),
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: const Text("Chiudi", style: TextStyle(fontWeight: FontWeight.bold)),
      ),
    );
  }
}
