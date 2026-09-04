import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/planner_models.dart';
import '../../state/solver_state.dart';
import '../../state/app_config_state.dart';

class ProgressSection extends StatelessWidget {
  final double progress;
  final double planned;
  final double total;
  final ColorScheme colorScheme;

  const ProgressSection({
    super.key,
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

class GeneralInfoSection extends StatelessWidget {
  final TaskModel task;

  const GeneralInfoSection({super.key, required this.task});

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
