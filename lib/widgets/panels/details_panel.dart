import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/solver_state.dart';
import '../../state/data_state.dart';
import '../../models/planner_models.dart';

class DetailsPanel extends StatelessWidget {
  const DetailsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final solver = context.watch<SolverState>();
    final data = context.watch<DataState>();
    
    final taskId = solver.selectedTaskId;
    if (taskId == null) {
      return Container(
        width: 400,
        color: colorScheme.surface,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.touch_app_outlined, size: 48, color: colorScheme.onSurfaceVariant.withValues(alpha: 0.2)),
              const SizedBox(height: 16),
              Text(
                "Seleziona un task nel Gantt\nper vederne i dettagli",
                textAlign: TextAlign.center,
                style: TextStyle(color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5)),
              ),
            ],
          ),
        ),
      );
    }

    final task = data.tasks.firstWhere((t) => t.id == taskId);
    final planned = solver.getPianificate(taskId);
    final progress = planned / task.oreTot;
    final isDone = progress >= 0.99;

    return Container(
      width: 400,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(left: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5))),
      ),
      child: Column(
        children: [
          _buildHeader(context, task, isDone, colorScheme),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                _buildProgressSection(context, progress, planned, task.oreTot, colorScheme),
                const SizedBox(height: 40),
                _buildSectionHeader(context, "INFO GENERALI"),
                const SizedBox(height: 16),
                _buildInfoTile(context, Icons.business_center_outlined, "Progetto", task.idCommessa ?? "N/D"),
                _buildInfoTile(context, Icons.precision_manufacturing_outlined, "Lavorazione", task.idLavorazione ?? "N/D"),
                _buildInfoTile(context, Icons.people_outline, "Tecnici Richiesti", "${task.nTecnici}"),
                _buildInfoTile(context, Icons.calendar_today_outlined, "Deadline", task.deadlineJ ?? "Infinita"),
                const SizedBox(height: 40),
                _buildSectionHeader(context, "VINCOLI E PRIORITÀ"),
                const SizedBox(height: 24),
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
                  onChanged: (v) => data.updateTaskProperty(task.id, (t) => t.copyWith(priorita: v.toInt())),
                ),
                const SizedBox(height: 32),
                _buildPreemptionLockSection(context, task, data, colorScheme),
                const SizedBox(height: 24),
                _buildDateFixedSection(context, task, data, colorScheme),
                const SizedBox(height: 40),
                const Divider(),
                const SizedBox(height: 40),
                _buildSectionHeader(context, "CONFIGURAZIONE SOLVER"),
                const SizedBox(height: 24),
                _buildInfoSlider(
                  context, 
                  label: "Penalty Delay", 
                  subtitle: "Costo ritardo (ore/gg)", 
                  value: task.penaltyDelay ?? 2.0, 
                  min: 0.1, 
                  max: 10.0, 
                  suffix: "", 
                  icon: Icons.timer_off_outlined,
                  tooltip: "Penalità per ogni ora di ritardo rispetto alla deadline.",
                  onChanged: (v) => data.updateTaskProperty(task.id, (t) => t.copyWith(penaltyDelay: v))
                ),
                const SizedBox(height: 32),
                _buildInfoSlider(
                  context, 
                  label: "Penalty Split", 
                  subtitle: "Costo spezzettamento", 
                  value: task.penaltySplit ?? 5.0, 
                  min: 0.1, 
                  max: 20.0, 
                  suffix: "", 
                  icon: Icons.call_split_rounded,
                  tooltip: "Penalità applicata ogni volta che il task viene interrotto.",
                  onChanged: (v) => data.updateTaskProperty(task.id, (t) => t.copyWith(penaltySplit: v))
                ),
              ],
            ),
          ),
          _buildFooter(context),
        ],
      ),
    );
  }

  Widget _buildPreemptionLockSection(BuildContext context, TaskModel task, DataState data, ColorScheme colorScheme) {
    return _buildSettingCard(
      context,
      title: "Continuità Forzata",
      subtitle: "Evita frammentazione temporale",
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: task.preemptionLock,
            onChanged: (v) => data.updateTaskProperty(task.id, (t) => t.copyWith(preemptionLock: v)),
            title: const Text("Lavoro Continuo Obbligatorio (No-Gap)", style: TextStyle(fontSize: 13)),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorScheme.errorContainer.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colorScheme.error.withValues(alpha: 0.2)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 16, color: colorScheme.error),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    "Attenzione: Forza il solver a completare il cantiere in giorni consecutivi senza interruzioni. Se ci sono molte assenze o scadenze ravvicinate, può rendere il piano irrisolvibile.",
                    style: TextStyle(fontSize: 11, color: colorScheme.error, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, TaskModel task, bool isDone, ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
      color: isDone ? colorScheme.tertiary.withValues(alpha: 0.05) : colorScheme.primaryContainer.withValues(alpha: 0.1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isDone ? colorScheme.tertiary : colorScheme.secondary,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  isDone ? "COMPLETATO" : "IN CORSO",
                  style: TextStyle(color: colorScheme.onPrimary, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => context.read<SolverState>().setSelectedTask(null),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            task.id,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: -0.5),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressSection(BuildContext context, double progress, double planned, double total, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text("AVANZAMENTO PIANIFICATO", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: colorScheme.onSurfaceVariant)),
            Text("${(progress * 100).toStringAsFixed(0)}%", style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 12,
            backgroundColor: colorScheme.surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: 8),
        Text("${planned.toStringAsFixed(1)}h pianificate su ${total.toStringAsFixed(1)}h totali", 
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant)),
      ],
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Text(title, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.2, color: Theme.of(context).colorScheme.primary));
  }

  Widget _buildInfoTile(BuildContext context, IconData icon, String label, String value) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 14)),
          const Spacer(),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        ],
      ),
    );
  }

  Widget _buildSettingCard(BuildContext context, {required String title, required String subtitle, required Widget child}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          Text(subtitle, style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  Widget _buildDateFixedSection(BuildContext context, TaskModel task, DataState data, ColorScheme colorScheme) {
    return _buildSettingCard(
      context, 
      title: "Data Fissa", 
      subtitle: "Blocca l'inizio su un giorno", 
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: task.isFixed,
            onChanged: (v) => data.updateTaskProperty(task.id, (t) => t.copyWith(isFixed: v, maxDeviationJ: v ? 0 : t.maxDeviationJ)),
            title: Text(task.isFixed ? "Data Fissa" : "Data Flessibile", style: const TextStyle(fontSize: 13)),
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
              tooltip: "Numero di giorni di scostamento consentiti rispetto alla data preferita.",
              onChanged: (v) => data.updateTaskProperty(task.id, (t) => t.copyWith(maxDeviationJ: v.toInt())),
            ),
          ],
          if (task.isFixed || (task.maxDeviationJ ?? 0) > 0 || task.startDateUserJ != null)
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: DateTime.now(),
                  firstDate: DateTime(2024),
                  lastDate: DateTime(2030),
                );
                if (picked != null) {
                  data.updateTaskProperty(task.id, (t) => t.copyWith(startDateUserJ: picked.toIso8601String().split('T')[0]));
                }
              },
              child: Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_month_rounded, size: 16),
                    const SizedBox(width: 12),
                    Text(task.startDateUserJ ?? "Seleziona Data", style: const TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    const Icon(Icons.chevron_right_rounded, size: 16),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: FilledButton(
        onPressed: () => context.read<SolverState>().setSelectedTask(null),
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 56),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: const Text("CONFERMA E CHIUDI", style: TextStyle(fontWeight: FontWeight.bold)),
      ),
    );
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
              size: 16,
              color: (isDisabled ? colorScheme.onSurfaceVariant : colorScheme.primary).withValues(alpha: 0.7),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: isDisabled ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5) : null,
              ),
            ),
            const SizedBox(width: 6),
            _buildInfoIcon(context, tooltip),
            const Spacer(),
            Text(
              "${value.toStringAsFixed(value == value.toInt() ? 0 : 1)} $suffix",
              style: TextStyle(
                fontWeight: FontWeight.w900,
                color: isDisabled ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5) : colorScheme.primary,
                fontSize: 13,
              ),
            ),
          ],
        ),
        Text(subtitle, style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant.withValues(alpha: isDisabled ? 0.4 : 1.0))),
        const SizedBox(height: 4),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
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
      child: Icon(Icons.info_outline_rounded, size: 14, color: colorScheme.onSurfaceVariant),
    );
  }
}
