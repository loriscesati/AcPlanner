import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../state/solver_state.dart';
import '../state/layout_state.dart';
import '../state/data_state.dart';
import '../core/date_utils.dart';
import 'gantt_cell_painters.dart';
import '../services/gantt_layout_engine.dart';

class TaskCellContent extends StatefulWidget {
  final GanttCellLayout cell;
  final DateTime date;
  final double colWidth;
  final double rowHeight;
  final VoidCallback? onCellSelected;
  final VoidCallback? onBlockSelected;
  final VoidCallback? onBlockCrossSelected;

  const TaskCellContent({
    super.key,
    required this.cell,
    required this.date,
    required this.colWidth,
    required this.rowHeight,
    this.onCellSelected,
    this.onBlockSelected,
    this.onBlockCrossSelected,
  });

  @override
  State<TaskCellContent> createState() => _TaskCellContentState();
}

class _TaskCellContentState extends State<TaskCellContent> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final cell = widget.cell;
    final layout = context.read<LayoutState>();
    final baseId = cell.taskId!.normalizedTaskId;
    final project = layout.projects.cast<ProjectDetail?>().firstWhere(
      (p) => p?.id == baseId,
      orElse: () => null,
    );

    final taskColor = taskColorFromId(
      cell.taskId!,
      Theme.of(context).colorScheme,
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: () {
          // Alt+click → cross-day block selection
          final isAltPressed =
              HardwareKeyboard.instance.logicalKeysPressed.contains(
                LogicalKeyboardKey.altLeft,
              ) ||
              HardwareKeyboard.instance.logicalKeysPressed.contains(
                LogicalKeyboardKey.altRight,
              );
          context.read<SolverState>().setSelectedTask(
            cell.taskId!.normalizedTaskId,
          );
          if (isAltPressed) {
            widget.onBlockCrossSelected?.call();
          } else {
            widget.onCellSelected?.call();
          }
        },
        onDoubleTap: () {
          context.read<SolverState>().setSelectedTask(
            cell.taskId!.normalizedTaskId,
          );
          widget.onBlockSelected?.call();
        },
        onSecondaryTapDown: (details) =>
            _showTaskContextMenu(context, details.globalPosition),
        child: Padding(
          padding: EdgeInsets.only(
            left: 2,
            right: 2,
            top: cell.isFirstDay ? 3 : 0,
            bottom: cell.isLastDay ? 3 : 0,
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: cell.spanCols * widget.colWidth,
            height: widget.rowHeight,
            decoration: BoxDecoration(
              color: _isHovered ? taskColor.withValues(alpha: 0.9) : taskColor,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(cell.isFirstDay ? 6.0 : 0),
                topRight: Radius.circular(cell.isFirstDay ? 6.0 : 0),
                bottomLeft: Radius.circular(cell.isLastDay ? 6.0 : 0),
                bottomRight: Radius.circular(cell.isLastDay ? 6.0 : 0),
              ),
              border: Border.all(
                color: _isHovered
                    ? Colors.white.withValues(alpha: 0.8)
                    : taskColor.withValues(alpha: 0.3),
                width: _isHovered ? 2 : 1,
              ),
              boxShadow: _isHovered
                  ? [
                      BoxShadow(
                        color: taskColor.withValues(alpha: 0.4),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : [],
            ),
            child: Stack(
              children: [
                if (cell.showCompletionBorder)
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    height: 3,
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Color(0xFFE53935),
                        borderRadius: BorderRadius.only(
                          bottomLeft: Radius.circular(6.0),
                          bottomRight: Radius.circular(6.0),
                        ),
                      ),
                    ),
                  ),

                if (!cell.isFirstDay)
                  Positioned(
                    left: 8,
                    top: 0,
                    bottom: 0,
                    right: 8,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        cell.taskId!,
                        style: TextStyle(
                          color: Colors.black.withValues(alpha: 0.05),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          overflow: TextOverflow.ellipsis,
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ),

                if (cell.isFirstDay)
                  Positioned(
                    left: 8,
                    top: 0,
                    bottom: 0,
                    right: 40,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        cell.taskId!.formattedTaskId,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          overflow: TextOverflow.ellipsis,
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ),

                if (cell.isLastDay)
                  Positioned(
                    right: 8,
                    bottom: 5,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          (project?.isCompletedReal ?? false)
                              ? Icons.check_circle_outline
                              : Icons.arrow_forward_rounded,
                          color: Colors.white.withValues(alpha: 0.9),
                          size: 13,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${cell.hours?.toStringAsFixed(1)}h',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showTaskContextMenu(BuildContext context, Offset position) {
    final dataState = context.read<DataState>();
    final solverState = context.read<SolverState>();
    final task = dataState.tasks.firstWhere((t) => t.id == widget.cell.taskId);

    showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: <PopupMenuEntry<dynamic>>[
        PopupMenuItem(
          onTap: () => solverState.setSelectedTask(task.id),
          child: const LabelIcon(Icons.info_outline, "Apri dettagli task"),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          onTap: () => _updateTaskDate(context, -1),
          child: const LabelIcon(
            Icons.arrow_back,
            "Anticipa di 1 gg lavorativo",
          ),
        ),
        PopupMenuItem(
          onTap: () => _updateTaskDate(context, 1),
          child: const LabelIcon(
            Icons.arrow_forward,
            "Posticipa di 1 gg lavorativo",
          ),
        ),
        PopupMenuItem(
          onTap: () => _updateTaskDate(context, -2),
          child: const LabelIcon(
            Icons.keyboard_double_arrow_left,
            "Anticipa di 2 gg lavorativi",
          ),
        ),
        PopupMenuItem(
          onTap: () => _updateTaskDate(context, 2),
          child: const LabelIcon(
            Icons.keyboard_double_arrow_right,
            "Posticipa di 2 gg lavorativi",
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          onTap: () => _showCustomDaysDialog(context, isAnticipate: true),
          child: const LabelIcon(
            Icons.calendar_month,
            "Anticipa di N giorni (calendario)...",
          ),
        ),
        PopupMenuItem(
          onTap: () => _showCustomDaysDialog(context, isAnticipate: false),
          child: const LabelIcon(
            Icons.edit_calendar,
            "Posticipa di N giorni (calendario)...",
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          onTap: () {
            dataState.updateTaskProperty(
              task.id,
              (t) => t.copyWith(
                isFixed: !t.isFixed,
                startDateUserJ: !t.isFixed
                    ? widget.date.toIso8601String().split('T')[0]
                    : t.startDateUserJ,
                isManualModification: true,
              ),
            );
          },
          child: LabelIcon(
            task.isFixed ? Icons.lock_open : Icons.lock,
            task.isFixed ? "Rendi data flessibile" : "Fissa a questa data",
          ),
        ),
      ],
    );
  }

  void _updateTaskDate(BuildContext context, int workingDaysOffset) {
    final dataState = context.read<DataState>();
    final solverState = context.read<SolverState>();
    final task = dataState.tasks.firstWhere((t) => t.id == widget.cell.taskId);

    // 1. Identifica la data base
    DateTime currentBase;
    if (task.startDateUserJ != null) {
      currentBase = DateTime.parse(task.startDateUserJ!);
    } else {
      // Se non ha una data preferita, cerchiamo il primo giorno in cui compare nel Gantt attuale
      final firstEntry = solverState.schedule
          ?.where((e) => e.taskId == task.id)
          .reduce((a, b) => a.date.isBefore(b.date) ? a : b);
      currentBase = firstEntry?.date ?? widget.date;
    }

    // 2. Calcola la nuova data saltando i giorni non lavorativi (Domeniche)
    DateTime newDate = addWorkingDays(currentBase, workingDaysOffset);

    // 3. Aggiorna il modello
    dataState.updateTaskProperty(
      task.id,
      (t) => t.copyWith(
        startDateUserJ: newDate.toIso8601String().split('T')[0],
        isManualModification: true,
      ),
    );

    final actionText = workingDaysOffset > 0 ? "posticipato" : "anticipato";
    final daysText = workingDaysOffset.abs() == 1
        ? "1 giorno"
        : "${workingDaysOffset.abs()} giorni";

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          "Task ${task.id} $actionText di $daysText al ${newDate.day}/${newDate.month}. In attesa di ottimizzazione.",
        ),
        backgroundColor: Colors.orange[800],
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _showCustomDaysDialog(
    BuildContext context, {
    required bool isAnticipate,
  }) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAnticipate ? "Anticipa Task" : "Posticipa Task"),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: "Numero di giorni"),
          keyboardType: TextInputType.number,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Annulla"),
          ),
          ElevatedButton(
            onPressed: () {
              final days = int.tryParse(controller.text);
              if (days != null && days > 0) {
                _updateTaskDate(context, isAnticipate ? -days : days);
              }
              Navigator.pop(context);
            },
            child: const Text("Conferma"),
          ),
        ],
      ),
    );
  }
}
