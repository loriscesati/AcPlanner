import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:provider/provider.dart';
import '../../models/planner_models.dart';
import '../../state/solver_state.dart';
import '../../core/keys.dart';
import '../../core/app_logger.dart';

class GanttWipPanel extends StatefulWidget {
  final List<TaskModel> unplannedTasks;

  const GanttWipPanel({
    super.key,
    required this.unplannedTasks,
  });

  @override
  State<GanttWipPanel> createState() => _GanttWipPanelState();
}

class _GanttWipPanelState extends State<GanttWipPanel> {
  final ScrollController _wipScrollController = ScrollController();
  bool _isWipExpanded = false;

  @override
  void dispose() {
    _wipScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final unplannedTasks = widget.unplannedTasks;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: 1.0,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: colorScheme.surfaceContainerLow,
            child: InkWell(
              onTap: () {
                setState(() {
                  _isWipExpanded = !_isWipExpanded;
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.pending_actions_rounded,
                      color: colorScheme.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        "Cantieri Non Pianificati (WIP)",
                        style: TextStyle(
                          fontFamily: 'Neuropol',
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                          letterSpacing: 0.2,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colorScheme.primary.withValues(alpha: 0.15),
                        ),
                      ),
                      child: Text(
                        "${unplannedTasks.length}",
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _isWipExpanded ? "Nascondi" : "Mostra",
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 6),
                    RotationTransition(
                      turns: AlwaysStoppedAnimation(_isWipExpanded ? 0.5 : 0.0),
                      child: Icon(
                        Icons.keyboard_arrow_up_rounded,
                        color: colorScheme.onSurfaceVariant,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            child: Container(
              height: _isWipExpanded ? 135.0 : 0.0,
              width: double.infinity,
              color: colorScheme.surface,
              child: _isWipExpanded
                  ? Listener(
                      onPointerSignal: (pointerSignal) {
                        if (pointerSignal is PointerScrollEvent) {
                          final double delta = pointerSignal.scrollDelta.dy;
                          if (delta != 0) {
                            final double newOffset =
                                (_wipScrollController.offset + delta).clamp(
                                  0.0,
                                  _wipScrollController.position.maxScrollExtent,
                                );
                            _wipScrollController.jumpTo(newOffset);
                          }
                        }
                      },
                      child: Scrollbar(
                        controller: _wipScrollController,
                        thumbVisibility: true,
                        trackVisibility: true,
                        child: ListView.builder(
                          controller: _wipScrollController,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(
                            20,
                            12,
                            20,
                            20,
                          ),
                          itemCount: unplannedTasks.length,
                          itemBuilder: (context, index) {
                            final task = unplannedTasks[index];
                            final Color priorityColor = task.priorita <= 3
                                ? const Color(0xFF0288D1)
                                : task.priorita <= 6
                                ? const Color(0xFFFFA000)
                                : const Color(0xFFD32F2F);
                            return _WipTaskCard(
                              task: task,
                              priorityColor: priorityColor,
                              colorScheme: colorScheme,
                              onTap: () {
                                final solver = context.read<SolverState>();
                                solver.setSelectedTask(task.id);
                                scaffoldKey.currentState?.openEndDrawer();
                                AppLogger.trace(
                                  'GANTT',
                                  '[WIP_CARD_CLICK] taskId=${task.id} opened_drawer=true',
                                );
                              },
                            );
                          },
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

class _WipTaskCard extends StatefulWidget {
  final TaskModel task;
  final Color priorityColor;
  final ColorScheme colorScheme;
  final VoidCallback onTap;

  const _WipTaskCard({
    required this.task,
    required this.priorityColor,
    required this.colorScheme,
    required this.onTap,
  });

  @override
  State<_WipTaskCard> createState() => _WipTaskCardState();
}

class _WipTaskCardState extends State<_WipTaskCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final colorScheme = widget.colorScheme;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 220,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _isHovered
                ? colorScheme.primary.withValues(alpha: 0.5)
                : colorScheme.outlineVariant.withValues(alpha: 0.7),
            width: _isHovered ? 1.5 : 1.0,
          ),
          boxShadow: _isHovered
              ? [
                  BoxShadow(
                    color: colorScheme.shadow.withValues(alpha: 0.05),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 5,
                    child: Container(color: widget.priorityColor),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                task.id,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: -0.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 4),
                            if (task.isFixed || task.preemptionLock) ...[
                              Tooltip(
                                message: "Data fissata / Cantiere bloccato",
                                child: Icon(
                                  Icons.lock_rounded,
                                  size: 14,
                                  color: colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 14,
                              color: colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Icon(
                              Icons.access_time_rounded,
                              size: 13,
                              color: colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.7,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              "${task.hours.toStringAsFixed(1)} h richieste",
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.calendar_today_rounded,
                              size: 13,
                              color: colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.7,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                task.dueDate != null
                                    ? "Scadenza: ${task.dueDate}"
                                    : "Nessuna scadenza",
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 11,
                                  color: colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.8),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

