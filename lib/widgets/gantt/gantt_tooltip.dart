
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/layout_state.dart';
import '../../models/planner_models.dart';
import '../../state/data_state.dart';
import '../../theme.dart';

class GanttTaskTooltip extends StatefulWidget {
  final String taskId;
  final DateTime date;
  final double dayHours;
  final int dayTechs;
  final Widget child;

  const GanttTaskTooltip({
    super.key,
    required this.taskId,
    required this.date,
    required this.dayHours,
    required this.dayTechs,
    required this.child,
  });

  @override
  State<GanttTaskTooltip> createState() => _GanttTaskTooltipState();
}

class _GanttTaskTooltipState extends State<GanttTaskTooltip> {
  final _overlayController = OverlayPortalController();
  final _link = LayerLink();
  bool _isHovered = false;

  void _onEnter(PointerEvent details) {
    setState(() => _isHovered = true);
    // Piccolo delay per evitare popup aggressivi durante lo scroll veloce
    Future.delayed(const Duration(milliseconds: 300), () {
      if (_isHovered && mounted) {
        _overlayController.show();
      }
    });
  }

  void _onExit(PointerEvent details) {
    setState(() => _isHovered = false);
    _overlayController.hide();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: _onEnter,
      onExit: _onExit,
      child: CompositedTransformTarget(
        link: _link,
        child: OverlayPortal(
          controller: _overlayController,
          overlayChildBuilder: (context) => _buildTooltip(context),
          child: widget.child,
        ),
      ),
    );
  }

  Widget _buildTooltip(BuildContext context) {
    final data = context.read<DataState>();
    final layout = context.read<LayoutState>();
    
    final task = data.tasks.firstWhere((t) => t.id == widget.taskId, 
      orElse: () => TaskModel(id: widget.taskId, wJ: 0));
    
    final baseId = widget.taskId.replaceAll(RegExp(r'_[AB]$'), '');
    final project = layout.projects.cast<ProjectDetail?>().firstWhere((p) => p?.id == baseId, orElse: () => null);

    final colorScheme = Theme.of(context).colorScheme;
    final taskColor = _getTaskColor(widget.taskId);

    return Positioned(
      width: 280,
      child: CompositedTransformFollower(
        link: _link,
        targetAnchor: Alignment.topCenter,
        followerAnchor: Alignment.bottomCenter,
        offset: const Offset(0, -8),
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: taskColor.withValues(alpha: 0.3), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.15),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(task, taskColor),
                const Divider(height: 16),
                _buildInfoRow(Icons.calendar_today_outlined, "Scadenza", task.dueDate ?? "N/D"),
                _buildInfoRow(Icons.timer_outlined, "Carico Totale", "${task.hours.toStringAsFixed(1)} h"),
                _buildInfoRow(Icons.engineering_outlined, "Oggi (${widget.date.day}/${widget.date.month})", 
                  "${widget.dayHours.toStringAsFixed(1)} h con ${widget.dayTechs} tec."),
                const SizedBox(height: 8),
                _buildStatusBadges(task, project),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(TaskModel task, Color color) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            task.id,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (task.isFixed || task.preemptionLock)
          Icon(Icons.lock_outline_rounded, size: 14, color: Colors.orange[800]),
      ],
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 12, color: Colors.grey[600]),
          const SizedBox(width: 6),
          Text("$label:", style: TextStyle(fontSize: 11, color: Colors.grey[600])),
          const Spacer(),
          Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildStatusBadges(TaskModel task, ProjectDetail? project) {
    final status = _calculateStatus(task);
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        if (project != null && project.isEomOverride)
          const _Badge(label: "CONTINUA MESE PROSSIMO", color: Colors.orange)
        else if (project != null && project.isCompletedReal)
          const _Badge(label: "COMPLETATO", color: Colors.green)
        else
          _Badge(label: status.label, color: status.color),
          
        if (task.isFixed) const _Badge(label: "FIXED", color: Colors.blue),
        if (task.preemptionLock) const _Badge(label: "NO-PREEMPT", color: Colors.purple),
        if (task.isManualModification) const _Badge(label: "MODIFICATO", color: Colors.orange),
      ],
    );
  }

  _TaskStatus _calculateStatus(TaskModel task) {
    if (task.dueDate == null) return _TaskStatus("PROGRAMMATO", Colors.grey);
    
    try {
      final due = DateTime.parse(task.dueDate!);
      final diff = due.difference(widget.date).inDays;
      
      if (diff < 0) return _TaskStatus("RITARDO", Colors.red);
      if (diff <= 2) return _TaskStatus("URGENTE", Colors.orange);
      return _TaskStatus("IN TEMPO", Colors.green);
    } catch (_) {
      return _TaskStatus("PIANIFICATO", Colors.blueGrey);
    }
  }

  Color _getTaskColor(String taskId) {
    final index = taskId.hashCode.abs() % PlanningColors.highContrastPalette.length;
    return PlanningColors.highContrastPalette[index];
  }
}

class _TaskStatus {
  final String label;
  final Color color;
  _TaskStatus(this.label, this.color);
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;
  const _Badge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }
}
