import 'package:flutter/material.dart';
import '../../core/app_logger.dart';
import '../shared/app_notification.dart';
import '../shared/app_standard_button.dart';
import 'package:provider/provider.dart';
import 'dart:math' as math;
import '../../core/keys.dart';
import '../../state/solver_state.dart';
import '../../state/data_state.dart';
import '../../state/app_config_state.dart';
import '../../state/layout_state.dart';
import '../../state/drafting_state.dart';
import 'gantt_layout_engine.dart';
import '../dialogs/resource_management_dialog.dart';
import 'gantt_zoom_controls.dart';
import 'gantt_canvas_chart.dart';
import 'gantt_controls_bar.dart';
import 'gantt_wip_panel.dart';
import 'gantt_date_presentation.dart';
import 'package:flutter/gestures.dart';
import '../../core/date_utils.dart';

import '../../models/planner_models.dart';

class GanttChart extends StatefulWidget {
  final GanttLayoutResult layout;

  const GanttChart({super.key, required this.layout});

  @override
  State<GanttChart> createState() => _GanttChartState();
}

class _GanttChartState extends State<GanttChart> {
  late final FocusNode _focusNode = FocusNode();

  late int _visibleColumns;

  final _layoutEngine = GanttLayoutEngine();

  /// Currently selected cells (supports single-cell and block selection).
  Set<GanttCellSelected> _selectedCells = {};


  OverlayEntry? _canvasTooltipEntry;
  ({int day, int slot})? _currentCanvasHoverCell;
  int? _currentCanvasHoverDateIndex;
  List<GanttCanvasDateRow> _canvasDateRows = const [];

  String? _lastFocusedTaskId;
  GanttCanvasFocusTarget? _canvasFocusTarget;

  late GanttLayoutResult _currentLayout;

  void _removeCanvasTooltip() {
    _canvasTooltipEntry?.remove();
    _canvasTooltipEntry?.dispose();
    _canvasTooltipEntry = null;
  }

  @override
  void initState() {
    super.initState();
    _visibleColumns =
        widget.layout.totalCols; // Default zoom showing all columns
    _currentLayout = widget.layout;
  }

  @override
  void didUpdateWidget(GanttChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.layout != widget.layout) {
      _currentLayout = widget.layout;
      _removeCanvasTooltip();
      _currentCanvasHoverCell = null;
      _currentCanvasHoverDateIndex = null;
      _lastFocusedTaskId = null;
      _canvasFocusTarget = null;
    }
  }

  @override
  void dispose() {
    _removeCanvasTooltip();
    _currentCanvasHoverCell = null;
    _currentCanvasHoverDateIndex = null;
    _focusNode.dispose();
    super.dispose();
  }

  void updateGanttView() {
    final tasks = context.read<DataState>().tasks;
    final solver = context.read<SolverState>();
    final config = context.read<AppConfigState>();

    final newLayout = GanttLayoutEngine.calculate(
      tasks: tasks,
      schedule: solver.schedule,
      nMax: config.nMax,
      modifiers: context.read<DataState>().modifiers,
    );

    setState(() {
      _currentLayout = newLayout;
    });
  }


  /// Selects a single task cell and logs the action.
  void _selectCell(String taskId, DateTime date, int colIndex) {
    assert(
      colIndex >= 0 && colIndex < widget.layout.totalCols,
      'colIndex ($colIndex) must be in [0, ${widget.layout.totalCols - 1}]',
    );
    final newSelection = GanttCellSelected(
      taskId: taskId,
      date: date,
      colIndex: colIndex,
    );
    if (_selectedCells.length == 1 && _selectedCells.first == newSelection) {
      return;
    }
    setState(() {
      _selectedCells = {
        GanttCellSelected(taskId: taskId, date: date, colIndex: colIndex),
      };
    });
    AppLogger.trace(
      'GANTT',
      '[CELL_SELECT] taskId=$taskId date=${date.toIso8601String().split('T')[0]} colIndex=$colIndex action=selected',
    );
  }

  /// Selects all slots of the same taskId on the same day (block selection).
  void _selectBlockDay(String taskId, DateTime date) {
    final Set<GanttCellSelected> block = {};
    final dayIndex = widget.layout.days.indexWhere(
      (dayLayout) => dayLayout.date == date,
    );
    if (dayIndex != -1) {
      final day = widget.layout.days[dayIndex];
      for (final cell in day.cells) {
        if (cell.taskId == taskId && cell.type == GanttCellType.task) {
          block.add(
            GanttCellSelected(
              taskId: taskId,
              date: date,
              colIndex: cell.colIndex,
            ),
          );
        }
      }
    }
    assert(
      block.every(
        (selectedCell) =>
            selectedCell.taskId == taskId && selectedCell.date == date,
      ),
      'All block-selected cells must share the same taskId and date',
    );
    setState(() {
      _selectedCells = block;
    });
    final slots = block.map((selectedCell) => selectedCell.colIndex).toList()
      ..sort();
    AppLogger.trace(
      'GANTT',
      '[BLOCK_SELECT_DAY] taskId=$taskId date=${date.toIso8601String().split('T')[0]} selectedSlots=$slots',
    );
  }

  /// Selects all cells of [taskId] across days (cross-day block).
  void _selectBlockCross(int row, int col) {
    final selection = _layoutEngine.computeBlockCrossSelection(
      layoutResult: widget.layout,
      tapRow: row - 1,
      tapCol: col,
      tasks: context.read<DataState>().tasks,
    );

    if (selection.isEmpty) return;

    final first = selection.first;
    final day = widget.layout.days[first.$1];
    final cell = day.cells.firstWhere(
      (layoutCell) => layoutCell.colIndex == first.$2,
    );
    final taskId = cell.taskId!;

    final Set<GanttCellSelected> block = selection
        .map(
          (pair) => GanttCellSelected(
            taskId: taskId,
            date: widget.layout.days[pair.$1].date,
            colIndex: pair.$2,
          ),
        )
        .toSet();

    setState(() {
      _selectedCells = block;
    });
  }

  /// Clears the current cell selection and logs the action.
  void _clearSelection() {
    final solver = context.read<SolverState>();
    if (_selectedCells.isEmpty && solver.selectedTaskId == null) return;
    setState(() => _selectedCells = {});
    if (solver.selectedTaskId != null) {
      solver.setSelectedTask(null);
    }
    AppLogger.trace(
      'GANTT',
      '[CELL_SELECT] taskId=null date=null colIndex=null action=cleared',
    );
  }


  /// Gestisce il tap sinistro proveniente dal Gantt Canvas riusando la logica di selezione esistente.
  void _handleCanvasCellTap(int dayIndex, int slotIndex, bool isAltPressed) {
    _removeCanvasTooltip();
    _currentCanvasHoverCell = null;
    if (!_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
    if (dayIndex < 0 || dayIndex >= _currentLayout.days.length) return;
    final dayLayout = _currentLayout.days[dayIndex];
    final cell = _getCellAt(dayLayout, slotIndex);

    final bool isTaskCell =
        cell != null && cell.type == GanttCellType.task && cell.taskId != null;

    if (isTaskCell) {
      context.read<SolverState>().setSelectedTask(cell.taskId!);
      if (isAltPressed) {
        _selectBlockCross(dayIndex + 1, slotIndex);
      } else {
        _selectCell(cell.taskId!, dayLayout.date, slotIndex);
      }
    } else {
      _clearSelection();
    }
  }

  /// Gestisce il doppio click proveniente dal Gantt Canvas riusando la logica di selezione del blocco del giorno
  /// e aprendo l'EndDrawer come nel ramo legacy.
  void _handleCanvasCellDoubleTap(int dayIndex, int slotIndex) {
    if (context.read<DraftingState?>()?.isDraftMode == true) return;
    if (dayIndex < 0 || dayIndex >= _currentLayout.days.length) return;
    final dayLayout = _currentLayout.days[dayIndex];
    final cell = _getCellAt(dayLayout, slotIndex);

    final bool isTaskCell =
        cell != null && cell.type == GanttCellType.task && cell.taskId != null;

    if (isTaskCell) {
      context.read<SolverState>().setSelectedTask(cell.taskId!);
      _selectBlockDay(cell.taskId!, dayLayout.date);
      scaffoldKey.currentState?.openEndDrawer();
    } else {
      _clearSelection();
    }
  }

  /// Gestisce il doppio click proveniente dalla sidebar date del Gantt Canvas
  /// aprendo il ResourceManagementDialog per la data corrispondente, esattamente
  /// come nel ramo legacy.
  void _handleCanvasDateDoubleTap(int dayIndex) {
    if (dayIndex < 0 || dayIndex >= _currentLayout.days.length) {
      return;
    }

    assert(() {
      assert(dayIndex >= 0);
      assert(dayIndex < _currentLayout.days.length);
      return true;
    }());

    final date = _currentLayout.days[dayIndex].date;
    final formattedDate =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

    _showUnavailabilityDialog(date);
  }

  /// Gestisce il click destro proveniente dal Gantt Canvas riusando il menu contestuale legacy
  /// e il dialog di indisponibilità/gestione risorse per celle non-task.
  void _handleCanvasCellSecondaryTap(
    int dayIndex,
    int slotIndex,
    Offset globalPosition,
  ) {
    if (dayIndex < 0 || dayIndex >= _currentLayout.days.length) return;
    final dayLayout = _currentLayout.days[dayIndex];
    final cell = _getCellAt(dayLayout, slotIndex);

    final bool isTaskCell =
        cell != null && cell.type == GanttCellType.task && cell.taskId != null;

    final String action;
    if (isTaskCell) {
      action = 'menu';
    } else if (cell == null || cell.type == GanttCellType.nullSlot) {
      action = 'unavailability';
    } else {
      // Cella speciale (es. chiusura, weekend, ecc.)
      final date = dayLayout.date;
      final isWeekend = date.weekday >= 6;
      final data = context.read<DataState>();
      final mod = data.modifiers[DateTime(date.year, date.month, date.day)];
      final hasOvertime = mod?.straordinario != null;
      final isClosed = mod?.chiusuraAziendale ?? false;

      final bool isRestrictedDay = isWeekend || isClosed;
      final int numWorkingTechs = hasOvertime
          ? mod!.straordinario!.numTecnici
          : 0;
      final bool isCellExcluded =
          isRestrictedDay && (!hasOvertime || slotIndex >= numWorkingTechs);

      action = isCellExcluded ? 'unavailability' : 'ignored';
    }

    if (action == 'menu') {
      _showTaskContextMenu(
        context,
        globalPosition,
        cell!.taskId!,
        dayLayout.date,
      );
    } else if (action == 'unavailability') {
      _showUnavailabilityDialog(dayLayout.date);
    }
  }

  void _showCanvasTooltip(String text, Offset globalPosition) {
    if (!mounted) return;
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    _canvasTooltipEntry = OverlayEntry(
      builder: (context) {
        final screenSize = MediaQuery.sizeOf(context);
        double left = globalPosition.dx + 12.0;
        double top = globalPosition.dy + 16.0;
        if (left + 160.0 > screenSize.width) {
          left = math.max(8.0, globalPosition.dx - 170.0);
        }
        if (top + 40.0 > screenSize.height) {
          top = math.max(8.0, globalPosition.dy - 36.0);
        }

        return Positioned(
          left: left,
          top: top,
          child: IgnorePointer(
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8.0,
                  vertical: 4.0,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B).withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(4.0),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 4.0,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Text(
                  text,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.0,
                    fontFamily: 'Outfit',
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_canvasTooltipEntry!);
  }

  void _handleCanvasHover(
    int? dayIndex,
    int? slotIndex,
    Offset globalPosition,
  ) {
    if (dayIndex == null || slotIndex == null) {
      if (_currentCanvasHoverCell != null) {
        _currentCanvasHoverCell = null;
        _removeCanvasTooltip();
      }
      return;
    }

    if (_currentCanvasHoverCell?.day == dayIndex &&
        _currentCanvasHoverCell?.slot == slotIndex) {
      return;
    }

    _currentCanvasHoverDateIndex = null;
    _currentCanvasHoverCell = (day: dayIndex, slot: slotIndex);
    _removeCanvasTooltip();

    if (dayIndex < 0 || dayIndex >= _currentLayout.days.length) {
      return;
    }

    final dayLayout = _currentLayout.days[dayIndex];
    final cell = _getCellAt(dayLayout, slotIndex);

    final String kind;
    final String? tooltipText;

    if (cell == null || cell.type == GanttCellType.nullSlot) {
      kind = 'empty';
      tooltipText = null;
    } else if (cell.type == GanttCellType.error ||
        (cell.errorMsg != null && cell.errorMsg!.isNotEmpty)) {
      kind = 'error';
      tooltipText = cell.errorMsg ?? 'Inconsistenza rilevata';
    } else if (cell.type == GanttCellType.holiday ||
        cell.type == GanttCellType.absence ||
        cell.type == GanttCellType.demo ||
        cell.type == GanttCellType.companyClose) {
      kind = 'special';
      tooltipText = (cell.absenceLabel != null && cell.absenceLabel!.isNotEmpty)
          ? cell.absenceLabel!
          : cell.type.name.toUpperCase();
    } else if (cell.type == GanttCellType.task && cell.taskId != null) {
      kind = 'task';
      tooltipText = null;
    } else {
      kind = 'empty';
      tooltipText = null;
    }

    if (tooltipText != null) {
      _showCanvasTooltip(tooltipText, globalPosition);
    }
  }

  void _handleCanvasDateHover(int? dayIndex, Offset globalPosition) {
    if (dayIndex == null) {
      if (_currentCanvasHoverDateIndex != null) {
        _currentCanvasHoverDateIndex = null;
        _removeCanvasTooltip();
      }
      return;
    }

    if (_currentCanvasHoverDateIndex == dayIndex) {
      return;
    }

    _currentCanvasHoverCell = null;
    _currentCanvasHoverDateIndex = dayIndex;
    _removeCanvasTooltip();

    if (dayIndex < 0 || dayIndex >= _currentLayout.days.length) {
      return;
    }

    assert(() {
      assert(dayIndex >= 0);
      assert(dayIndex < _currentLayout.days.length);
      assert(dayIndex < _canvasDateRows.length);
      final rDate = _canvasDateRows[dayIndex].date;
      final lDate = _currentLayout.days[dayIndex].date;
      assert(
        rDate.year == lDate.year &&
            rDate.month == lDate.month &&
            rDate.day == lDate.day,
      );
      return true;
    }());

    final row = _canvasDateRows[dayIndex];
    final String? tooltipText =
        (row.tooltipText != null && row.tooltipText!.isNotEmpty)
        ? row.tooltipText
        : null;

    if (tooltipText != null) {
      _showCanvasTooltip(tooltipText, globalPosition);
    }
  }

  void _handleZoomIn() {
    if (_visibleColumns > 2) {
      setState(() => _visibleColumns--);
    }
  }

  void _handleZoomOut() {
    if (_visibleColumns < _currentLayout.totalCols) {
      setState(() => _visibleColumns++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedTaskId = context.select<SolverState, String?>(
      (solverState) => solverState.selectedTaskId,
    );

    if (selectedTaskId != _lastFocusedTaskId) {
      _lastFocusedTaskId = selectedTaskId;
      if (selectedTaskId != null) {
        int? targetDayIndex;
        int? targetSlotIndex;
        for (int d = 0; d < _currentLayout.days.length; d++) {
          final day = _currentLayout.days[d];
          for (final cell in day.cells) {
            if (cell.type == GanttCellType.task &&
                cell.taskId == selectedTaskId) {
              targetDayIndex = d;
              targetSlotIndex = cell.colIndex;
              break;
            }
          }
          if (targetDayIndex != null) break;
        }

        if (targetDayIndex != null && targetSlotIndex != null) {
          assert(() {
            assert(targetDayIndex! >= 0);
            assert(targetSlotIndex! >= 0);
            assert(targetDayIndex! < _currentLayout.days.length);
            assert(targetSlotIndex! < _currentLayout.totalCols);
            return true;
          }());
          _canvasFocusTarget = GanttCanvasFocusTarget(
            dayIndex: targetDayIndex,
            slotIndex: targetSlotIndex,
          );
        } else {
          _canvasFocusTarget = null;
        }
      } else {
        _canvasFocusTarget = null;
      }
    }
    final modifiers = context
        .select<DataState, Map<DateTime, DayCapacityModifiers>>(
          (dataState) => dataState.modifiers,
        );
    final config = context.watch<AppConfigState>();
    final calendarViewMode = context.select<LayoutState, GanttCalendarViewMode>(
      (layoutState) => layoutState.calendarViewMode,
    );
    final schedule = context.select<SolverState, List<ScheduleEntry>?>(
      (solverState) => solverState.schedule,
    );
    final lockedTaskIds = context.select<DataState, Set<String>>(
      (dataState) => dataState.lockedTaskIds,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        const dateColWidth = 100.0;
        final activeVisibleCols = math.max(
          1,
          math.min(_visibleColumns, _currentLayout.totalCols),
        );
        final colWidth = math.max(
          60.0,
          (constraints.maxWidth - dateColWidth - 16) / activeVisibleCols,
        );

        final Set<int> monthSeparatorRows = <int>{};
        for (int i = 1; i < _currentLayout.days.length; i++) {
          if (_currentLayout.days[i].date.month !=
              _currentLayout.days[i - 1].date.month) {
            monthSeparatorRows.add(i);
          }
        }

        final dataState = context.read<DataState>();
        final Map<int, GanttCanvasDayType> nonWorkingDays =
            <int, GanttCanvasDayType>{};
        final List<GanttCanvasDateRow> dateRows = <GanttCanvasDateRow>[];
        for (
          int dayIndex = 0;
          dayIndex < _currentLayout.days.length;
          dayIndex++
        ) {
          final day = _currentLayout.days[dayIndex];
          final normalizedDate = DateTime(
            day.date.year,
            day.date.month,
            day.date.day,
          );
          final bool isWeekend = day.date.weekday >= DateTime.saturday;
          final bool isCompanyClosure =
              day.cells.any(
                (cell) => cell.type == GanttCellType.companyClose,
              ) ||
              (dataState.modifiers[normalizedDate]?.chiusuraAziendale ?? false);

          dateRows.add(
            GanttDatePresentation.buildCalendarDayPresentation(
              date: day.date,
              rowIndex: dayIndex,
              isWeekend: isWeekend,
              isCompanyClosure: isCompanyClosure,
              modifiers: modifiers,
              config: config,
              schedule: schedule,
              viewMode: calendarViewMode,
              colorScheme: Theme.of(context).colorScheme,
            ),
          );

          if (isCompanyClosure) {
            nonWorkingDays[dayIndex] = GanttCanvasDayType.companyClosure;
          } else if (isWeekend) {
            nonWorkingDays[dayIndex] = GanttCanvasDayType.weekend;
          }
        }

        assert(() {
          assert(
            dateRows.length == _currentLayout.days.length,
            'Canvas date rows length mismatch',
          );
          for (int i = 0; i < dateRows.length; i++) {
            final rDate = dateRows[i].date;
            final lDate = _currentLayout.days[i].date;
            assert(
              rDate.year == lDate.year &&
                  rDate.month == lDate.month &&
                  rDate.day == lDate.day,
              'Canvas date row date mismatch at index $i: $rDate vs $lDate',
            );
          }
          return true;
        }());

        _canvasDateRows = dateRows;

        final unplannedTasks = _getUnplannedTasks(context);
        final hasUnplanned = unplannedTasks.isNotEmpty;

        return Focus(
          focusNode: _focusNode,
          autofocus: true,
          child: Column(
            children: [
              const GanttControlsBar(),
              Expanded(
                child: Stack(
                  alignment: Alignment.topLeft,
                  children: [
                    Positioned.fill(
                      child: GanttCanvasChart(
                        dayCount: _currentLayout.days.length,
                        slotCount: _currentLayout.totalCols,
                        technicianColumnWidth: colWidth,
                        monthSeparatorRows: monthSeparatorRows,
                        colorScheme: Theme.of(context).colorScheme,
                        nonWorkingDays: nonWorkingDays,
                        dateRows: dateRows,
                        layout: _currentLayout,
                        selectedTaskId: selectedTaskId,
                        selectedCells: _selectedCells,
                        lockedTaskIds: lockedTaskIds,
                        focusTarget: _canvasFocusTarget,
                        onCanvasCellTap: _handleCanvasCellTap,
                        onCanvasCellDoubleTap: _handleCanvasCellDoubleTap,
                        onCanvasCellSecondaryTap:
                            _handleCanvasCellSecondaryTap,
                        onCanvasHover: _handleCanvasHover,
                        onDateDoubleTap: _handleCanvasDateDoubleTap,
                        onDateHover: _handleCanvasDateHover,
                      ),
                    ),

                    // Zoom Controller
                    Positioned(
                      bottom: 20,
                      right: 20,
                      child: GanttZoomControls(
                        visibleColumns: _visibleColumns,
                        totalCols: _currentLayout.totalCols,
                        onZoomIn: _handleZoomIn,
                        onZoomOut: _handleZoomOut,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasUnplanned) GanttWipPanel(unplannedTasks: unplannedTasks),
            ],
          ),
        );
      },
    );
  }

  GanttCellLayout? _getCellAt(GanttDayLayout day, int colIndex) {
    for (final cell in day.cells) {
      if (cell.colIndex == colIndex) return cell;
    }
    return null;
  }

  void _showUnavailabilityDialog(DateTime date) {
    showDialog(
      context: context,
      builder: (context) => const ResourceManagementDialog(),
    );
  }

  void _showTaskContextMenu(
    BuildContext context,
    Offset position,
    String taskId,
    DateTime date,
  ) {
    assert(() {
      assert(taskId.isNotEmpty);
      return true;
    }());

    final dataState = context.read<DataState>();

    final task = dataState.tasks.firstWhere(
      (taskModel) => taskModel.id == taskId,
      orElse: () => dataState.tasks.firstWhere(
        (taskModel) => taskModel.id.normalizedTaskId == taskId.normalizedTaskId,
        orElse: () => dataState.tasks.first,
      ),
    );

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
          onTap: () => _pickStartDate(context, task, date),
          child: const LabelIcon(
            Icons.play_circle_outline_rounded,
            "Inizia il cantiere il...",
          ),
        ),
        PopupMenuItem(
          onTap: () => _pickDueDate(context, task, date),
          child: const LabelIcon(
            Icons.event_available_rounded,
            "Finisci il cantiere entro il...",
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
                    ? date.toIso8601String().split('T')[0]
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

  Future<void> _pickStartDate(
    BuildContext context,
    TaskModel task,
    DateTime date,
  ) async {
    final dataState = context.read<DataState>();
    final solverState = context.read<SolverState>();

    DateTime initialDate;
    if (task.startDateUserJ != null) {
      initialDate = DateTime.parse(task.startDateUserJ!);
    } else {
      final firstEntry = solverState.schedule
          ?.where((entry) => entry.taskId == task.id)
          .reduce(
            (firstEntry, secondEntry) =>
                firstEntry.date.isBefore(secondEntry.date)
                ? firstEntry
                : secondEntry,
          );
      initialDate = firstEntry?.date ?? date;
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      helpText: "Seleziona Data Inizio per ${task.id.formattedTaskId}",
    );

    if (!context.mounted) return;

    if (picked != null) {
      dataState.updateTaskProperty(
        task.id,
        (t) => t.copyWith(
          startDateUserJ: picked.toIso8601String().split('T')[0],
          isFixed: true,
          isManualModification: true,
        ),
      );

      AppNotification.showWarning(
        context,
        "Cantiere ${task.id} fissato per iniziare il ${picked.day}/${picked.month}/${picked.year}. In attesa di ottimizzazione.",
      );
    }
  }

  Future<void> _pickDueDate(
    BuildContext context,
    TaskModel task,
    DateTime date,
  ) async {
    final dataState = context.read<DataState>();

    DateTime initialDate = task.dueDate != null
        ? DateTime.parse(task.dueDate!)
        : date;

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      helpText: "Seleziona Scadenza per ${task.id.formattedTaskId}",
    );

    if (!context.mounted) return;

    if (picked != null) {
      dataState.updateTaskProperty(
        task.id,
        (t) => t.copyWith(
          dueDate: picked.toIso8601String().split('T')[0],
          isManualModification: true,
        ),
      );

      AppNotification.showWarning(
        context,
        "Scadenza cantiere ${task.id} impostata al ${picked.day}/${picked.month}/${picked.year}. In attesa di ottimizzazione.",
      );
    }
  }

  List<TaskModel> _getUnplannedTasks(BuildContext context) {
    final data = context.read<DataState>();
    final solver = context.read<SolverState>();
    if (!data.isDataLoaded) return [];

    final schedule = solver.schedule ?? [];

    // Raccogliamo le date visibili formattandole per evitare problemi di fuso orario/ore
    final visibleDateStrings = widget.layout.days
        .map(
          (c) =>
              "${c.date.year}-${c.date.month.toString().padLeft(2, '0')}-${c.date.day.toString().padLeft(2, '0')}",
        )
        .toSet();

    return data.tasks.where((task) {
      if (task.oreTot <= 0) return false;

      // Un cantiere è considerato "Non Pianificato (WIP)" in questa vista se non ha
      // nemmeno un'ora assegnata all'interno delle date attualmente visibili.
      final hasVisibleHours = schedule.any((entry) {
        if (entry.taskId != task.id || entry.hours <= 0) return false;
        final dateStr =
            "${entry.date.year}-${entry.date.month.toString().padLeft(2, '0')}-${entry.date.day.toString().padLeft(2, '0')}";
        return visibleDateStrings.contains(dateStr);
      });

      return !hasVisibleHours;
    }).toList();
  }

}

class LabelIcon extends StatelessWidget {
  final IconData icon;
  final String label;
  const LabelIcon(this.icon, this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 13),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}
