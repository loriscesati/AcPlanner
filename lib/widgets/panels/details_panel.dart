import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/solver_state.dart';
import '../../state/data_state.dart';
import '../../state/app_config_state.dart';
import '../../models/planner_models.dart';
import '../../theme.dart';

part 'details_panel_builders.dart';

class DetailsPanel extends StatelessWidget {
  const DetailsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final solver = context.watch<SolverState>();
    final data = context.watch<DataState>();
    
    final selectedId = solver.selectedTaskId;
    final task = selectedId != null 
        ? data.tasks.firstWhere((t) => t.id == selectedId, orElse: () => TaskModel(id: '', wJ: 0))
        : null;

    if (task == null) {
      return Container(
        width: 450,
        color: colorScheme.surface,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.touch_app_outlined, size: 48, color: colorScheme.onSurface.withValues(alpha: 0.1)),
              const SizedBox(height: 16),
              Text(
                "Seleziona un cantiere dal grafico\nper vederne i dettagli",
                textAlign: TextAlign.center,
                style: TextStyle(color: colorScheme.onSurface.withValues(alpha: 0.4), fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    final plannedHours = solver.schedule
        ?.where((e) => e.taskId.startsWith(task.id))
        .fold(0.0, (sum, e) => sum + e.hours) ?? 0.0;
    
    final totalRequired = task.hours;
    final progress = totalRequired > 0 ? (plannedHours / totalRequired).clamp(0.0, 1.0) : 0.0;
    final isDone = progress >= 0.99;

    return Stack(
      children: [
        // Glassmorphism Backdrop
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              decoration: BoxDecoration(
                color: colorScheme.surface.withValues(alpha: 0.8),
                border: Border(left: BorderSide(color: colorScheme.onSurface.withValues(alpha: 0.1), width: 1.5)),
              ),
            ),
          ),
        ),
        
        // Content
        SizedBox(
          width: 450,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context, task, isDone, colorScheme),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildProgressSection(context, progress, plannedHours, totalRequired, colorScheme),
                      const SizedBox(height: 32),
                      _buildSectionHeader(context, "INFORMAZIONI GENERALI"),
                      const SizedBox(height: 16),
                      _buildInfoTile(context, Icons.event_note_rounded, "Scadenza", task.dueDate ?? "Non impostata"),
                      _buildInfoTile(context, Icons.timer_outlined, "Tempo Viaggio", "${task.travelTime}h / intervento"),
                      
                      const SizedBox(height: 32),
                      _buildSectionHeader(context, "CONFIGURAZIONE IA"),
                      const SizedBox(height: 16),
                      _buildSettingCard(
                        context,
                        title: "Priorità Cantiere",
                        subtitle: "Aumenta l'urgenza per il solvitore",
                        child: _buildCounter(
                          value: task.localPriorityBoost,
                          step: 50.0,
                          onChanged: (v) => data.updateTaskProperty(task.id, (t) => t.copyWith(localPriorityBoost: v)),
                          color: PlanningColors.highContrastPalette[40],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildSettingCard(
                        context,
                        title: "Team Massimo",
                        subtitle: "Limite tecnici in contemporanea",
                        child: _buildCounter(
                          value: (task.nMaxLocalJ ?? context.read<AppConfigState>().nMax).toDouble(),
                          step: 1.0,
                          onChanged: (v) => data.updateTaskProperty(task.id, (t) => t.copyWith(nMaxLocalJ: v.toInt())),
                          color: colorScheme.secondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildDateFixedSection(context, task, data, colorScheme),
                      const SizedBox(height: 16),
                      _buildPreemptionLockSection(context, task, data, colorScheme),
                    ],
                  ),
                ),
              ),
              _buildFooter(context),
            ],
          ),
        ),
      ],
    );
  }

}
