import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/solver_state.dart';
import '../../state/data_state.dart';
import '../../state/app_config_state.dart';
import '../../models/planner_models.dart';
import '../../theme.dart';
import '../../core/app_logger.dart';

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
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              children: [
                _ProgressSection(
                  progress: progress,
                  planned: planned,
                  total: task.oreTot,
                  colorScheme: colorScheme,
                ),
                const SizedBox(height: 24),
                _GeneralInfoSection(task: task),
                const SizedBox(height: 24),
                _ConstraintsSection(task: task, dataState: data),
                if (solver.solverDiagnostics != null) ...[
                  const SizedBox(height: 24),
                  _SolverDiagnosticsSection(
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
              const Spacer(),
              if (context.watch<DataState>().isTaskModified(task.id))
                IconButton(
                  tooltip: "Ripristina valori originali Excel",
                  icon: Icon(Icons.settings_backup_restore_rounded, size: 20, color: colorScheme.primary),
                  onPressed: () {
                    context.read<DataState>().restoreOriginalTask(task.id);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text("Cantiere ${task.id} ripristinato ai valori originali."),
                        duration: const Duration(seconds: 2),
                      ),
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
          Text(
            task.id,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.5),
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

class _ProgressSection extends StatelessWidget {
  final double progress;
  final double planned;
  final double total;
  final ColorScheme colorScheme;

  const _ProgressSection({
    required this.progress,
    required this.planned,
    required this.total,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    final percentVal = (progress * 100).toStringAsFixed(0);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      color: colorScheme.surfaceContainerLow.withValues(alpha: 0.3),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "AVANZAMENTO",
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: colorScheme.primary, letterSpacing: 0.8),
                ),
                Text(
                  "$percentVal%",
                  style: TextStyle(fontWeight: FontWeight.w900, color: colorScheme.primary, fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                valueColor: AlwaysStoppedAnimation<Color>(progress >= 0.99 ? Colors.green : colorScheme.primary),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "${planned.toStringAsFixed(1)}h pianificate su ${total.toStringAsFixed(1)}h totali", 
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _GeneralInfoSection extends StatelessWidget {
  final TaskModel task;

  const _GeneralInfoSection({required this.task});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final config = context.watch<AppConfigState>();
    final solver = context.watch<SolverState>();

    // 1. Vettore Tecnici Richiesti
    final double hMax = config.hMax;
    final List<int> vector = task.calculateRequiredWorkforceVector(
      hMax: hMax,
      overtimeLimit: config.overtimeLimit,
    );
    final tecniciVectorStr = vector.isNotEmpty ? vector.join(', ') : "${task.nTecnici}";

    // 2. Date di inizio/fine e durata
    final planned = solver.getPianificate(task.id);
    final progress = task.oreTot > 0 ? (planned / task.oreTot).clamp(0.0, 1.0) : 0.0;
    final isDone = progress >= 0.99;

    final taskEntries = solver.schedule?.where((e) => e.taskId == task.id).toList();
    DateTime? firstDay;
    DateTime? lastDay;
    if (taskEntries != null && taskEntries.isNotEmpty) {
      final dates = taskEntries.map((e) => e.date).toList()..sort();
      firstDay = dates.first;
      lastDay = dates.last;
    }

    final startDayStr = firstDay != null 
        ? "${firstDay.day.toString().padLeft(2, '0')}/${firstDay.month.toString().padLeft(2, '0')}/${firstDay.year}"
        : "Non pianificato";

    String durataStr = "Cantiere non pianificato";
    if (firstDay != null && lastDay != null) {
      if (isDone) {
        final diff = lastDay.difference(firstDay).inDays + 1;
        durataStr = "$diff gg";
      } else {
        durataStr = "Cantiere non finito";
      }
    }

    int splits = 0;
    if (taskEntries != null && taskEntries.isNotEmpty) {
      final workedDates = taskEntries
          .map((e) => DateTime(e.date.year, e.date.month, e.date.day))
          .toSet()
          .toList()
        ..sort();
      
      for (int i = 0; i < workedDates.length - 1; i++) {
        final d1 = workedDates[i];
        final d2 = workedDates[i + 1];
        
        final diffDays = d2.difference(d1).inDays;
        if (diffDays > 1) {
          bool hasWorkableGap = false;
          for (int offset = 1; offset < diffDays; offset++) {
            final intermediate = d1.add(Duration(days: offset));
            if (intermediate.weekday != DateTime.saturday && intermediate.weekday != DateTime.sunday) {
              hasWorkableGap = true;
              break;
            }
          }
          if (hasWorkableGap) {
            splits++;
          }
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(context, "INFO GENERALI"),
        const SizedBox(height: 10),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              children: [
                _buildInfoTile(context, Icons.people_outline, "Tecnici Richiesti", tecniciVectorStr, colorScheme),
                const Divider(height: 16, thickness: 0.5),
                _buildInfoTile(context, Icons.date_range_rounded, "Giorno Inizio Cantiere", startDayStr, colorScheme),
                const Divider(height: 16, thickness: 0.5),
                _buildInfoTile(context, Icons.hourglass_empty_rounded, "Durata Cantiere", durataStr, colorScheme),
                const Divider(height: 16, thickness: 0.5),
                _buildInfoTile(context, Icons.splitscreen_rounded, "Separazione", "$splits ${splits == 1 ? 'volta' : 'volte'}", colorScheme),
                const Divider(height: 16, thickness: 0.5),
                _buildInfoTile(context, Icons.sell_outlined, "Venditore", task.venditore ?? "N/D", colorScheme),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Text(
      title,
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.0, color: Theme.of(context).colorScheme.primary),
    );
  }

  Widget _buildInfoTile(BuildContext context, IconData icon, String label, String value, ColorScheme colorScheme) {
    return Row(
      children: [
        Icon(icon, size: 16, color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7)),
        const SizedBox(width: 10),
        Text(label, style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13)),
        const Spacer(),
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
      ],
    );
  }
}

class _ConstraintsSection extends StatelessWidget {
  final TaskModel task;
  final DataState dataState;

  const _ConstraintsSection({
    required this.task,
    required this.dataState,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ganttColors = Theme.of(context).extension<GanttThemeColors>()!;
    final config = context.watch<AppConfigState>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "CONFIGURAZIONE E VINCOLI",
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.0, color: colorScheme.primary),
        ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildInfoSlider(
                  context,
                  label: "Priorità",
                  subtitle: "Importanza nel solver",
                  value: task.priorita.toDouble(),
                  min: 0,
                  max: 10,
                  divisions: 10,
                  suffix: "pt",
                  icon: Icons.priority_high_rounded,
                  tooltip: "Più è alta, più il solver cercherà di non ritardare questo cantiere.",
                  onChanged: (v) => dataState.updateTaskProperty(task.id, (t) => t.copyWith(priorita: v.toInt())),
                ),
                const Divider(height: 24),
                _buildDateFixedSection(context, config, colorScheme, ganttColors),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDateFixedSection(BuildContext context, AppConfigState config, ColorScheme colorScheme, GanttThemeColors ganttColors) {
    final timeFence = config.timeFence;
    final referenceMonth = config.referenceMonth;

    DateTime? selectedDate;
    if (task.startDateUserJ != null) {
      try {
        selectedDate = DateTime.parse(task.startDateUserJ!);
      } catch (_) {}
    }

    final selectedDateMidnight = selectedDate != null ? DateTime(selectedDate.year, selectedDate.month, selectedDate.day) : null;
    final timeFenceMidnight = timeFence != null ? DateTime(timeFence.year, timeFence.month, timeFence.day) : null;
    final lastDay = DateTime(referenceMonth.year, referenceMonth.month + 1, 0);
    final lastDayMidnight = DateTime(lastDay.year, lastDay.month, lastDay.day);

    final showTimeFenceWarning = selectedDateMidnight != null && 
        timeFenceMidnight != null && 
        selectedDateMidnight.isBefore(timeFenceMidnight);

    final showHorizonWarning = selectedDateMidnight != null && 
        selectedDateMidnight.isAfter(lastDayMidnight);

    final timeFenceStr = timeFenceMidnight != null ? "${timeFenceMidnight.day}/${timeFenceMidnight.month}/${timeFenceMidnight.year}" : "";
    final fineMeseStr = "${lastDayMidnight.day}/${lastDayMidnight.month}/${lastDayMidnight.year}";

    final now = DateTime.now();
    final DateTime startCountingDate;
    if (now.year == referenceMonth.year && now.month == referenceMonth.month) {
      startCountingDate = DateTime(now.year, now.month, now.day);
    } else {
      startCountingDate = DateTime(referenceMonth.year, referenceMonth.month, 1);
    }

    int remainingWorkingDays = 0;
    for (int i = 0; ; i++) {
      final date = startCountingDate.add(Duration(days: i));
      if (date.isAfter(lastDayMidnight)) break;
      if (date.weekday != DateTime.saturday && date.weekday != DateTime.sunday) {
        remainingWorkingDays++;
      }
    }

    final maxDev = task.maxDeviationJ ?? 0;
    final showFlexibilityWarning = maxDev > remainingWorkingDays;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.calendar_month_rounded, size: 16, color: colorScheme.primary.withValues(alpha: 0.7)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Inizio Vincolato", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  Text(task.isFixed ? "Data Fissa" : "Data Flessibile", style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            Switch(
              value: task.isFixed,
              onChanged: (v) => dataState.updateTaskProperty(task.id, (t) => t.copyWith(isFixed: v, maxDeviationJ: v ? 0 : t.maxDeviationJ)),
            ),
          ],
        ),
        if (!task.isFixed) ...[
          const SizedBox(height: 12),
          _buildInfoSlider(
            context,
            label: "Flessibilità",
            subtitle: "Scostamento consentito",
            value: (task.maxDeviationJ ?? 0).toDouble(),
            min: 0,
            max: 14,
            divisions: 14,
            suffix: "gg",
            icon: Icons.unfold_more_rounded,
            tooltip: "Giorni di scostamento consentiti rispetto alla data preferita.",
            onChanged: (v) => dataState.updateTaskProperty(task.id, (t) => t.copyWith(maxDeviationJ: v.toInt())),
          ),
          if (showFlexibilityWarning)
            Container(
              margin: const EdgeInsets.only(top: 8, bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: ganttColors.warningSem.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: ganttColors.warningSem.withValues(alpha: 0.2)),
              ),
              child: Text(
                "⚠️ Deviazione superiore ai giorni lavorabili ($remainingWorkingDays gg).",
                style: TextStyle(fontSize: 10, color: ganttColors.warningSem, height: 1.3),
              ),
            ),
        ],
        if (task.isFixed || (task.maxDeviationJ ?? 0) > 0 || task.startDateUserJ != null) ...[
          const SizedBox(height: 12),
          InkWell(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: DateTime.now(),
                firstDate: DateTime(2024),
                lastDate: DateTime(2030),
              );
              if (!context.mounted) return;
              if (picked != null) {
                dataState.updateTaskProperty(task.id, (t) => t.copyWith(startDateUserJ: picked.toIso8601String().split('T')[0]));
              }
            },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colorScheme.primary.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.date_range_rounded, size: 14),
                  const SizedBox(width: 8),
                  Text(task.startDateUserJ ?? "Seleziona Data Preferita", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  const Spacer(),
                  const Icon(Icons.edit_calendar_outlined, size: 14),
                ],
              ),
            ),
          ),
          if (showTimeFenceWarning)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: ganttColors.warningSem.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: ganttColors.warningSem.withValues(alpha: 0.2)),
              ),
              child: Text(
                "⚠️ Data precedente alla Time Fence ($timeFenceStr).",
                style: TextStyle(fontSize: 10, color: ganttColors.warningSem, height: 1.3),
              ),
            ),
          if (showHorizonWarning)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colorScheme.error.withValues(alpha: 0.2)),
              ),
              child: Text(
                "⛔ Fuori orizzonte mese. Seleziona entro $fineMeseStr.",
                style: TextStyle(fontSize: 10, color: colorScheme.error, height: 1.3),
              ),
            ),
        ],
      ],
    );
  }
}

class _SolverDiagnosticsSection extends StatelessWidget {
  final String taskId;
  final Map<String, dynamic>? solverDiagnostics;

  const _SolverDiagnosticsSection({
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

Widget _buildInfoSlider(
  BuildContext context, {
  required String label,
  required String subtitle,
  required double value,
  required double min,
  required double max,
  required String suffix,
  required String tooltip,
  required IconData icon,
  int? divisions,
  ValueChanged<double>? onChanged,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  final isDisabled = onChanged == null;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Icon(
            icon,
            size: 14,
            color: (isDisabled ? colorScheme.onSurfaceVariant : colorScheme.primary).withValues(alpha: 0.7),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: isDisabled ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5) : null,
            ),
          ),
          const SizedBox(width: 4),
          _buildInfoIcon(context, tooltip),
          const Spacer(),
          Text(
            "${value.toStringAsFixed(value == value.toInt() ? 0 : 1)} $suffix",
            style: TextStyle(
              fontWeight: FontWeight.w900,
              color: isDisabled ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5) : colorScheme.primary,
              fontSize: 12,
            ),
          ),
        ],
      ),
      Text(subtitle, style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant.withValues(alpha: isDisabled ? 0.4 : 0.8))),
      const SizedBox(height: 2),
      SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 3,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        ),
        child: Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions ?? ((max - min) * 10).toInt(),
          onChanged: onChanged,
        ),
      ),
    ],
  );
}

Widget _buildInfoIcon(BuildContext context, String message) {
  final colorScheme = Theme.of(context).colorScheme;
  return Tooltip(
    message: message,
    triggerMode: TooltipTriggerMode.tap,
    padding: const EdgeInsets.all(12),
    margin: const EdgeInsets.symmetric(horizontal: 24),
    decoration: BoxDecoration(
      color: colorScheme.onSurface,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Icon(Icons.info_outline_rounded, size: 12, color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6)),
  );
}
