import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/layout_state.dart';
import '../state/app_config_state.dart';

class ProjectsPanel extends StatelessWidget {
  const ProjectsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final layout = context.watch<LayoutState>();
    
    final projects = layout.projects;
    
    final completed = projects.where((p) => p.isCompletedReal).toList();
    final inProgress = projects.where((p) => p.isStarted && !p.isCompletedReal).toList();
    final todo = projects.where((p) => !p.isStarted).toList();

    return Stack(
      children: [
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
                border: Border(left: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.3), width: 1)),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 320,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context, completed.length, inProgress.length, todo.length),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  children: [
                    _buildSection(context, "DA FARE", todo, Colors.red),
                    const SizedBox(height: 24),
                    _buildSection(context, "IN CORSO", inProgress, Colors.orange),
                    const SizedBox(height: 24),
                    _buildSection(context, "COMPLETATI", completed, Colors.green),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, int comp, int prog, int todo) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 48, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "Cantieri",
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildCompactBadge(context, "✅", comp, Colors.green),
              const SizedBox(width: 12),
              _buildCompactBadge(context, "🔶", prog, Colors.orange),
              const SizedBox(width: 12),
              _buildCompactBadge(context, "⚠️", todo, Colors.red),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCompactBadge(BuildContext context, String icon, int count, Color color) {
    return Row(
      children: [
        Text(icon, style: const TextStyle(fontSize: 12)),
        const SizedBox(width: 4),
        Text(
          "$count",
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: color,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  Widget _buildSection(BuildContext context, String title, List<ProjectDetail> items, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.0,
            color: color,
          ),
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          const Text(
            "— Nessuno —",
            style: TextStyle(fontSize: 12, color: Colors.grey, fontStyle: FontStyle.italic),
          )
        else
          ...items.map((p) => _buildProjectRow(context, p)),
      ],
    );
  }

  Widget _buildProjectRow(BuildContext context, ProjectDetail project) {
    final colorScheme = Theme.of(context).colorScheme;
    
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  project.id,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                project.isEomOverride 
                  ? "In corso (continua mese prossimo)" 
                  : "${(project.progress * 100).toInt()}%",
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: project.isEomOverride ? Colors.orange : colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: project.progress,
              minHeight: 4,
              backgroundColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              valueColor: AlwaysStoppedAnimation<Color>(
                project.isCompletedReal ? Colors.green : (project.isStarted ? Colors.orange : Colors.red.withValues(alpha: 0.3)),
              ),
            ),
          ),
          if (project.dueDate != null) ...[
            const SizedBox(height: 4),
            _buildDueDateLabel(context, project.dueDate!),
          ],
        ],
      ),
    );
  }

  Widget _buildDueDateLabel(BuildContext context, String dueDate) {
    Color labelColor = Colors.grey;
    try {
      final date = DateTime.parse(dueDate);
      final today = DateTime.now();
      final config = context.read<AppConfigState>();
      final lastDayOfMonth = DateTime(config.referenceMonth.year, config.referenceMonth.month + 1, 0);
      
      if (date.isBefore(today)) {
        labelColor = Colors.red;
      } else if (date.isBefore(lastDayOfMonth.add(const Duration(days: 1))) && date.isAfter(lastDayOfMonth.subtract(const Duration(days: 7)))) {
        labelColor = Colors.orange;
      }
    } catch (_) {}

    return Row(
      children: [
        Icon(Icons.calendar_today_rounded, size: 10, color: labelColor),
        const SizedBox(width: 4),
        Text(
          dueDate,
          style: TextStyle(fontSize: 10, color: labelColor, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}
