import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/planner_models.dart';
import '../../state/data_state.dart';
import '../../state/app_config_state.dart';
import '../../theme.dart';
import '../shared/dialog_frame.dart';

class ConstraintsSection extends StatelessWidget {
  final TaskModel task;
  final DataState dataState;

  const ConstraintsSection({
    super.key,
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
                if (task.isTrasferta ?? false) {
                  final int durationDays = task.calculateRequiredWorkforceVector(hMax: config.hMax).length;
                  final int availableDays = picked.weekday >= 6 ? 0 : 6 - picked.weekday;
                  if (durationDays > availableDays) {
                    final int remaining = durationDays - availableDays;
                    final formattedStr = "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
                    AppDialog.show(
                      context: context,
                      child: BaseDialogFrame(
                        width: 450,
                        onClose: () => Navigator.pop(context),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text("Azione non consentita", style: TextStyle(color: Colors.red, fontSize: 18, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 16),
                            Text("Il cantiere ${task.id} non può iniziare il $formattedStr, in quanto essendo in trasferta e durando $durationDays giorni lavorativi sforerebbe. Rimarrebbero quindi $remaining giorni lavorativi fuori dalla trasferta.", style: const TextStyle(fontSize: 14, height: 1.4)),
                          ],
                        ),
                      ),
                    );
                    return;
                  }
                }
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
