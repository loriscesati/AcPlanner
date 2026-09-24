import 'package:flutter/material.dart';
import '../../core/app_logger.dart';
import '../shared/app_notification.dart';
import 'package:provider/provider.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';
import 'dart:math' as math;
import '../../core/keys.dart';
import '../../state/solver_state.dart';
import '../../state/data_state.dart';
import '../../state/app_config_state.dart';
import '../../state/layout_state.dart';
import 'gantt_layout_engine.dart';
import '../dialogs/resource_management_dialog.dart';
import 'gantt_zoom_controls.dart';
import 'gantt_special_cell.dart';
import 'gantt_date_header.dart';
import 'gantt_cell_painters.dart';
import 'gantt_tasks_painter.dart';
import 'gantt_canvas_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import '../../core/date_utils.dart';
import 'package:collection/collection.dart';

import '../../models/planner_models.dart';
import '../../theme.dart';

class GanttChart extends StatefulWidget {
  final GanttLayoutResult layout;

  const GanttChart({super.key, required this.layout});

  @override
  State<GanttChart> createState() => _GanttChartState();
}

class _GanttChartState extends State<GanttChart> {
  static const bool _useCanvasGantt = true;

  late final ScrollController _verticalController = ScrollController();
  late final ScrollController _horizontalController = ScrollController();
  late final ScrollController _wipScrollController = ScrollController();
  late final FocusNode _focusNode = FocusNode();

  late int _visibleColumns;
  static const double rowHeight = 48.0;

  final _layoutEngine = GanttLayoutEngine();

  /// Currently selected cells (supports single-cell and block selection).
  Set<GanttCellSelected> _selectedCells = {};

  /// Whether the bottom WIP / unplanned tasks panel is expanded.
  bool _isWipExpanded = false;

  DateTime? _lastTapTime;
  int? _lastTapRow;
  int? _lastTapCol;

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
    assert(() {
      if (_useCanvasGantt) {
        debugPrint('[GANTT_CANVAS] enabled=true renderer=canvas-default');
      }
      return true;
    }());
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
    _verticalController.dispose();
    _horizontalController.dispose();
    _wipScrollController.dispose();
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

  /// Returns true if [a] and [b] have the same vector.
  bool _areVectorsCompatible(List<int> a, List<int> b) {
    return const ListEquality<int>().equals(a, b);
  }

  /// Computes the set of task IDs whose workforce vector is compatible with [source].
  Set<String> _computeCompatibleIds(
    TaskModel source,
    List<TaskModel> allTasks,
    double hMax,
    double overtimeLimit,
  ) {
    final sourceVector = source.calculateRequiredWorkforceVector(
      hMax: hMax,
      overtimeLimit: overtimeLimit,
    );
    return allTasks
        .where((taskItem) {
          if (taskItem.id == source.id) return false;
          final taskVector = taskItem.calculateRequiredWorkforceVector(
            hMax: hMax,
            overtimeLimit: overtimeLimit,
          );
          return _areVectorsCompatible(taskVector, sourceVector);
        })
        .map((taskItem) => taskItem.id)
        .toSet();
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

  /// Clears swap mode (and optionally also the cell selection).
  void _cancelSwapMode() {
    final solver = context.read<SolverState>();
    if (solver.swapSource != null) {
      solver.setSwapSource(null);
      AppLogger.trace('GANTT', '[SWAP_MODE] Cancelled by user');
    }
  }

  /// Gestisce il click in modalità swap (condiviso tra TableView legacy e Canvas).
  ///
  /// Restituisce `true` se la modalità swap era attiva e il click è stato gestito
  /// (eseguendo lo swap o annullando la modalità), `false` altrimenti.
  bool _handleSwapClick(GanttCellLayout? cell, {bool isCanvas = false}) {
    final solver = context.read<SolverState>();
    final currentSwapSource = solver.swapSource;
    if (currentSwapSource == null) {
      return false;
    }

    final bool isTaskCell =
        cell != null && cell.type == GanttCellType.task && cell.taskId != null;

    final targetTask = isTaskCell
        ? context.read<DataState>().tasks.firstWhereOrNull(
            (taskModel) => taskModel.id == cell.taskId,
          )
        : null;

    final String action;
    final config = context.read<AppConfigState>();

    if (targetTask != null) {
      if (targetTask.id == currentSwapSource.id) {
        action = 'cancel_same';
      } else {
        final sourceVec = currentSwapSource.calculateRequiredWorkforceVector(
          hMax: config.hMax,
          overtimeLimit: config.overtimeLimit,
        );
        final targetVec = targetTask.calculateRequiredWorkforceVector(
          hMax: config.hMax,
          overtimeLimit: config.overtimeLimit,
        );
        final bool isTargetCompatible = _areVectorsCompatible(
          sourceVec,
          targetVec,
        );
        action = isTargetCompatible ? 'execute' : 'cancel_incompatible';
      }
    } else {
      action = 'cancel_empty';
    }

    if (isCanvas) {
      assert(() {
        debugPrint(
          '[GANTT_CANVAS_SWAP] source=${currentSwapSource.id} target=${targetTask?.id} action=$action',
        );
        return true;
      }());
    }

    if (action == 'execute') {
      final swapped = solver.executeSwap(
        targetTask!,
        config,
        context.read<DataState>(),
      );
      if (swapped) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            updateGanttView();
          }
        });
        AppLogger.info(
          'GANTT',
          '[SWAP_DONE] source=${currentSwapSource.id} target=${targetTask.id}',
        );
        AppNotification.showSuccess(
          context,
          'Date scambiate: ${currentSwapSource.id.formattedTaskId} ↔ ${targetTask.id.formattedTaskId}',
          duration: const Duration(seconds: 3),
        );
      }
    } else {
      _cancelSwapMode();
    }

    return true;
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

    // 1. Intercetta Swap Mode prima della normale selezione
    if (_handleSwapClick(cell, isCanvas: true)) {
      return;
    }

    final bool isTaskCell =
        cell != null && cell.type == GanttCellType.task && cell.taskId != null;

    assert(() {
      debugPrint(
        '[GANTT_CANVAS_HIT] day=$dayIndex slot=$slotIndex alt=$isAltPressed task=${isTaskCell ? cell.taskId : null}',
      );
      return true;
    }());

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
    if (dayIndex < 0 || dayIndex >= _currentLayout.days.length) return;
    final dayLayout = _currentLayout.days[dayIndex];
    final cell = _getCellAt(dayLayout, slotIndex);

    final bool isTaskCell =
        cell != null && cell.type == GanttCellType.task && cell.taskId != null;

    assert(() {
      debugPrint(
        '[GANTT_CANVAS_DOUBLE_TAP] day=$dayIndex slot=$slotIndex task=${isTaskCell ? cell.taskId : null} drawer=$isTaskCell',
      );
      return true;
    }());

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
      assert(() {
        debugPrint('[GANTT_CANVAS_DATE_DBLCLICK] invalid_day=$dayIndex');
        return true;
      }());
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

    assert(() {
      debugPrint(
        '[GANTT_CANVAS_DATE_DBLCLICK] day=$dayIndex date=$formattedDate opened=true',
      );
      return true;
    }());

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

    assert(() {
      debugPrint(
        '[GANTT_CANVAS_SECONDARY_TAP] day=$dayIndex slot=$slotIndex task=${isTaskCell ? cell.taskId : null} action=$action',
      );
      return true;
    }());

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
        assert(() {
          debugPrint(
            '[GANTT_CANVAS_HOVER] day=null slot=null kind=empty tooltip=false',
          );
          return true;
        }());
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
      assert(() {
        debugPrint(
          '[GANTT_CANVAS_HOVER] day=$dayIndex slot=$slotIndex kind=empty tooltip=false',
        );
        return true;
      }());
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

    assert(() {
      debugPrint(
        '[GANTT_CANVAS_HOVER] day=$dayIndex slot=$slotIndex kind=$kind tooltip=${tooltipText != null}',
      );
      return true;
    }());

    if (tooltipText != null) {
      _showCanvasTooltip(tooltipText, globalPosition);
    }
  }

  void _handleCanvasDateHover(int? dayIndex, Offset globalPosition) {
    if (dayIndex == null) {
      if (_currentCanvasHoverDateIndex != null) {
        _currentCanvasHoverDateIndex = null;
        _removeCanvasTooltip();
        assert(() {
          debugPrint('[GANTT_CANVAS_DATE_HOVER] day=null tooltip=false');
          return true;
        }());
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
      assert(() {
        debugPrint('[GANTT_CANVAS_DATE_HOVER] day=$dayIndex tooltip=false');
        return true;
      }());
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

    assert(() {
      debugPrint(
        '[GANTT_CANVAS_DATE_HOVER] day=$dayIndex tooltip=${tooltipText != null}',
      );
      return true;
    }());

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

  void _notifyReadOnlyConsultative() {
    AppNotification.showInfo(
      context,
      "Schedulazione in sola lettura consultiva (calcolata da OR-Tools). Modifica vincoli e date nel pannello laterale ed avvia un nuovo calcolo.",
      duration: const Duration(seconds: 3),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_useCanvasGantt) {
      _removeCanvasTooltip();
      _currentCanvasHoverCell = null;
    }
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
          if (_useCanvasGantt) {
            _canvasFocusTarget = GanttCanvasFocusTarget(
              dayIndex: targetDayIndex,
              slotIndex: targetSlotIndex,
            );
            assert(() {
              debugPrint(
                '[GANTT_CANVAS_FOCUS] task=$selectedTaskId day=$targetDayIndex slot=$targetSlotIndex applied=true',
              );
              return true;
            }());
          } else {
            _canvasFocusTarget = null;
            assert(() {
              debugPrint(
                '[GANTT_CANVAS_FOCUS] task=$selectedTaskId day=$targetDayIndex slot=$targetSlotIndex applied=false',
              );
              return true;
            }());
          }
        } else {
          _canvasFocusTarget = null;
          assert(() {
            debugPrint(
              '[GANTT_CANVAS_FOCUS] task=$selectedTaskId unmapped=true',
            );
            return true;
          }());
        }
      } else {
        _canvasFocusTarget = null;
      }
    }
    final swapSource = context.select<SolverState, TaskModel?>(
      (solverState) => solverState.swapSource,
    );
    final modifiers = context
        .select<DataState, Map<DateTime, DayCapacityModifiers>>(
          (dataState) => dataState.modifiers,
        );
    final allTasks = context.select<DataState, List<TaskModel>>(
      (dataState) => dataState.tasks,
    );
    final config = context.watch<AppConfigState>();
    final calendarViewMode = context.select<LayoutState, GanttCalendarViewMode>(
      (layoutState) => layoutState.calendarViewMode,
    );
    final schedule = context.select<SolverState, List<ScheduleEntry>?>(
      (solverState) => solverState.schedule,
    );
    final swapCompatibleIds = swapSource != null
        ? _computeCompatibleIds(
            swapSource,
            allTasks,
            config.hMax,
            config.overtimeLimit,
          )
        : null;
    final lockedTaskIds = allTasks
        .where((t) => t.isFixed || t.preemptionLock)
        .map((t) => t.id)
        .toSet();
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
        const headerHeight = 40.0;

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
            _buildCalendarDayPresentation(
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
          final modeStr = switch (calendarViewMode) {
            GanttCalendarViewMode.none => 'normal',
            GanttCalendarViewMode.saturation => 'saturation',
            GanttCalendarViewMode.vans => 'vans',
          };
          final coloredCount = dateRows.where((r) {
            if (calendarViewMode == GanttCalendarViewMode.none) return false;
            final bg = r.heatmapBackgroundColor;
            if (bg == null) return false;
            return bg != const Color(0xFFEEEEEE) &&
                bg != const Color(0xFFF8F8F8) &&
                bg != Colors.white;
          }).length;
          final labelsCount = dateRows
              .where(
                (r) =>
                    r.secondaryLabel != null && r.secondaryLabel!.contains('('),
              )
              .length;
          debugPrint(
            '[GANTT_CANVAS_HEATMAP] mode=$modeStr days=${dateRows.length} colored=$coloredCount labels=$labelsCount',
          );
          return true;
        }());

        _canvasDateRows = dateRows;

        assert(() {
          final mode = _useCanvasGantt ? 'canvas' : 'legacy';
          const bool tasksLayer = true;
          const bool chrome = true;
          debugPrint(
            '[GANTT_RENDERER] mode=$mode days=${_currentLayout.days.length} slots=${_currentLayout.totalCols} colWidth=$colWidth nonWorkingDays=${nonWorkingDays.length} dateRows=${dateRows.length} tasksLayer=$tasksLayer chrome=$chrome selectedCells=${_selectedCells.length} lockedTasks=${lockedTaskIds.length}',
          );
          return true;
        }());

        final double totalHeight = _currentLayout.days.length * rowHeight;
        final double totalWidth = _currentLayout.totalCols * colWidth;

        final paintChild = !_useCanvasGantt
            ? GestureDetector(
                onPanStart: (_) => _notifyReadOnlyConsultative(),
                child: RepaintBoundary(
                  key: ValueKey(_currentLayout),
                  child: CustomPaint(
                    size: Size(totalWidth, totalHeight),
                    painter: GanttTasksPainter(
                      layout: _currentLayout,
                      colWidth: colWidth,
                      rowHeight: rowHeight,
                      selectedTaskId: selectedTaskId,
                      selectedCells: _selectedCells,
                      colorScheme: Theme.of(context).colorScheme,
                      swapSourceTaskId: swapSource?.id,
                      swapCompatibleIds: swapCompatibleIds,
                      lockedTaskIds: lockedTaskIds,
                    ),
                  ),
                ),
              )
            : null;

        final unplannedTasks = _getUnplannedTasks(context);
        final hasUnplanned = unplannedTasks.isNotEmpty;

        return Focus(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              final currentSwapSource = context.read<SolverState>().swapSource;
              if (currentSwapSource != null) {
                assert(() {
                  debugPrint(
                    '[GANTT_CANVAS_ESCAPE] swap_cancelled=true source=${currentSwapSource.id}',
                  );
                  return true;
                }());
                _cancelSwapMode();
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: GestureDetector(
            // Tap fuori: annulla swap mode se attiva
            onTap: () {
              if (context.read<SolverState>().swapSource != null) {
                _cancelSwapMode();
              }
            },
            child: Column(
              children: [
                Expanded(
                  child: Stack(
                    alignment: Alignment.topLeft,
                    children: [
                      if (_useCanvasGantt)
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
                            swapSourceTaskId: swapSource?.id,
                            swapCompatibleIds: swapCompatibleIds,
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
                        )
                      else ...[
                        Scrollbar(
                          controller: _verticalController,
                          thumbVisibility: true,
                          trackVisibility: true,
                          interactive: true,
                          child: TableView.builder(
                            verticalDetails: ScrollableDetails.vertical(
                              controller: _verticalController,
                            ),
                            horizontalDetails: ScrollableDetails.horizontal(
                              controller: _horizontalController,
                            ),
                            columnCount: _currentLayout.totalCols + 1,
                            rowCount: _currentLayout.days.length + 1,
                            pinnedColumnCount: 1,
                            pinnedRowCount: 1,
                            columnBuilder: (index) {
                              if (index == 0) {
                                return const TableSpan(
                                  extent: FixedTableSpanExtent(dateColWidth),
                                  foregroundDecoration: TableSpanDecoration(
                                    border: TableSpanBorder(
                                      trailing: BorderSide(
                                        color: Colors.black12,
                                      ),
                                    ),
                                  ),
                                );
                              }

                              return TableSpan(
                                extent: FixedTableSpanExtent(colWidth),
                                foregroundDecoration: const TableSpanDecoration(
                                  border: TableSpanBorder(
                                    trailing: BorderSide(color: Colors.black12),
                                  ),
                                ),
                              );
                            },
                            rowBuilder: (index) {
                              if (index == 0) {
                                return const TableSpan(
                                  extent: FixedTableSpanExtent(headerHeight),
                                  foregroundDecoration: TableSpanDecoration(
                                    border: TableSpanBorder(
                                      trailing: BorderSide(
                                        color: Colors.black12,
                                      ),
                                    ),
                                  ),
                                );
                              }
                              final date = _currentLayout.days[index - 1].date;
                              BorderSide trailingBorder = const BorderSide(
                                color: Colors.black12,
                              );
                              if (index < _currentLayout.days.length) {
                                final nextDate =
                                    _currentLayout.days[index].date;
                                if (nextDate.month != date.month) {
                                  trailingBorder = const BorderSide(
                                    color: Colors.black,
                                    width: 2.5,
                                  );
                                }
                              }

                              return TableSpan(
                                extent: const FixedTableSpanExtent(rowHeight),
                                foregroundDecoration: TableSpanDecoration(
                                  border: TableSpanBorder(
                                    trailing: trailingBorder,
                                  ),
                                ),
                              );
                            },
                            cellBuilder: (context, vicinity) {
                              if (vicinity.row == 0 && vicinity.column == 0) {
                                return TableViewCell(
                                  child: _buildHeaderCell("", isHeader: true),
                                );
                              }

                              if (vicinity.row == 0) {
                                return TableViewCell(
                                  child: _buildHeaderCell(
                                    "Tek. ${vicinity.column}",
                                    isHeader: true,
                                    colIndex: vicinity.column,
                                  ),
                                );
                              }

                              final dayLayout =
                                  _currentLayout.days[vicinity.row - 1];
                              if (vicinity.column == 0) {
                                return TableViewCell(
                                  child: _buildDateCell(
                                    dayLayout.date,
                                    vicinity.row,
                                    modifiers,
                                  ),
                                );
                              }

                              final cell = _getCellAt(
                                dayLayout,
                                vicinity.column - 1,
                              );
                              Widget? cellWidget;

                              if (cell != null &&
                                  cell.colIndex == vicinity.column - 1) {
                                switch (cell.type) {
                                  case GanttCellType.task:
                                    cellWidget = _buildEmptyCell(
                                      vicinity.row,
                                      cell.colIndex,
                                      dayLayout.date,
                                    );
                                    break;
                                  case GanttCellType.nullSlot:
                                    cellWidget = _buildEmptyCell(
                                      vicinity.row,
                                      cell.colIndex,
                                      dayLayout.date,
                                    );
                                    break;
                                  case GanttCellType.error:
                                    cellWidget = _buildErrorCell(cell);
                                    break;
                                  default:
                                    cellWidget = _buildSpecialCell(
                                      cell,
                                      colWidth,
                                      vicinity.row,
                                    );
                                    break;
                                }
                              }

                              return TableViewCell(
                                child: cellWidget ?? const SizedBox.expand(),
                              );
                            },
                          ),
                        ),

                        // Overlay CustomPaint per il rendering dei blocchi task in "Tetris-Style"
                        Positioned(
                          left: dateColWidth,
                          top: headerHeight,
                          right: 16.0,
                          bottom: 0,
                          child: ClipRect(
                            child: AnimatedBuilder(
                              animation: Listenable.merge([
                                _verticalController,
                                _horizontalController,
                              ]),
                              child: paintChild,
                              builder: (context, child) {
                                final double xOffset =
                                    _horizontalController.hasClients
                                    ? _horizontalController.offset
                                    : 0.0;
                                final double yOffset =
                                    _verticalController.hasClients
                                    ? _verticalController.offset
                                    : 0.0;
                                final double totalHeight =
                                    _currentLayout.days.length * rowHeight;
                                final double totalWidth =
                                    _currentLayout.totalCols * colWidth;

                                return Listener(
                                  behavior: HitTestBehavior.opaque,
                                  onPointerSignal: (pointerSignal) {
                                    if (pointerSignal is PointerScrollEvent) {
                                      if (pointerSignal.scrollDelta.dx != 0) {
                                        final newOffset =
                                            _horizontalController.offset +
                                            pointerSignal.scrollDelta.dx;
                                        _horizontalController.jumpTo(
                                          newOffset.clamp(
                                            0.0,
                                            _horizontalController
                                                .position
                                                .maxScrollExtent,
                                          ),
                                        );
                                      } else {
                                        final newOffset =
                                            _verticalController.offset +
                                            pointerSignal.scrollDelta.dy;
                                        _verticalController.jumpTo(
                                          newOffset.clamp(
                                            0.0,
                                            _verticalController
                                                .position
                                                .maxScrollExtent,
                                          ),
                                        );
                                      }
                                    }
                                  },
                                  onPointerDown: (event) {
                                    final double absoluteY =
                                        event.localPosition.dy + yOffset;
                                    final double absoluteX =
                                        event.localPosition.dx + xOffset;
                                    final int row = (absoluteY ~/ rowHeight)
                                        .clamp(
                                          0,
                                          _currentLayout.days.length - 1,
                                        );
                                    final int col = (absoluteX ~/ colWidth)
                                        .clamp(0, _currentLayout.totalCols - 1);
                                    final dayLayout = _currentLayout.days[row];
                                    final cell = _getCellAt(dayLayout, col);

                                    final bool isPrimaryClick =
                                        event.buttons == kPrimaryButton;
                                    final bool isSecondaryClick =
                                        event.buttons == kSecondaryButton;
                                    final bool isTaskCell =
                                        cell != null &&
                                        cell.type == GanttCellType.task &&
                                        cell.taskId != null;

                                    // --- SWAP MODE: intercetta click sinistro prima della selezione normale ---
                                    if (isPrimaryClick) {
                                      if (_handleSwapClick(cell)) {
                                        return;
                                      }
                                    }

                                    if (isPrimaryClick) {
                                      if (isTaskCell) {
                                        // Manual double click tracking
                                        final now = DateTime.now();
                                        final bool isDoubleClick =
                                            _lastTapTime != null &&
                                            now.difference(_lastTapTime!) <
                                                const Duration(
                                                  milliseconds: 300,
                                                ) &&
                                            _lastTapRow == row &&
                                            _lastTapCol == col;

                                        if (isDoubleClick) {
                                          // Double click action
                                          context
                                              .read<SolverState>()
                                              .setSelectedTask(cell.taskId!);
                                          _selectBlockDay(
                                            cell.taskId!,
                                            dayLayout.date,
                                          );
                                          scaffoldKey.currentState
                                              ?.openEndDrawer();

                                          // Reset tap memory
                                          _lastTapTime = null;
                                          _lastTapRow = null;
                                          _lastTapCol = null;
                                          return;
                                        }

                                        _lastTapTime = now;
                                        _lastTapRow = row;
                                        _lastTapCol = col;

                                        // Single click action
                                        final isAltPressed =
                                            HardwareKeyboard
                                                .instance
                                                .logicalKeysPressed
                                                .contains(
                                                  LogicalKeyboardKey.altLeft,
                                                ) ||
                                            HardwareKeyboard
                                                .instance
                                                .logicalKeysPressed
                                                .contains(
                                                  LogicalKeyboardKey.altRight,
                                                );
                                        context
                                            .read<SolverState>()
                                            .setSelectedTask(cell.taskId!);
                                        if (isAltPressed) {
                                          _selectBlockCross(row + 1, col);
                                        } else {
                                          _selectCell(
                                            cell.taskId!,
                                            dayLayout.date,
                                            col,
                                          );
                                        }
                                      } else {
                                        _clearSelection();
                                      }
                                    } else if (isSecondaryClick) {
                                      // Right-click action (Secondary tap)
                                      if (isTaskCell) {
                                        _showTaskContextMenu(
                                          context,
                                          event.position,
                                          cell.taskId!,
                                          dayLayout.date,
                                        );
                                      }
                                    }
                                  },
                                  child: Transform.translate(
                                    offset: Offset(-xOffset, -yOffset),
                                    child: OverflowBox(
                                      minWidth: 0.0,
                                      maxWidth: double.infinity,
                                      minHeight: 0.0,
                                      maxHeight: double.infinity,
                                      alignment: Alignment.topLeft,
                                      child: SizedBox(
                                        width: totalWidth,
                                        height: totalHeight,
                                        child: child,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],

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
                if (hasUnplanned) _buildWipPanel(context, unplannedTasks),
              ],
            ),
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

  Widget _buildErrorCell(GanttCellLayout cell) {
    return Tooltip(
      message: "Errore Dati: ${cell.errorMsg ?? 'Inconsistenza rilevata'}",
      child: Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.red[50],
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: Colors.red[300]!),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: CustomPaint(
            painter: DiagonalStripesPainter(
              color: Colors.red[300]!.withValues(alpha: 0.3),
            ),
            child: Center(
              child: Icon(
                Icons.warning_amber_rounded,
                color: Colors.red[700],
                size: 16,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCell(String text, {bool isHeader = false, int? colIndex}) {
    return Container(
      alignment: Alignment.center,
      color: Colors.grey[100],
      child: colIndex != null && isHeader
          ? Text(
              'Tek. $colIndex',
              style: TextStyle(
                color: Colors.grey[600],
                fontSize: 12,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.5,
              ),
            )
          : Text(
              text,
              style: TextStyle(
                fontWeight: isHeader ? FontWeight.bold : FontWeight.normal,
                fontSize: 12,
                color: Colors.grey[700],
              ),
            ),
    );
  }

  static double _getPersonnelCapacity(
    DateTime targetDate,
    Map<DateTime, DayCapacityModifiers> modifiers,
    AppConfigState config,
  ) {
    final normalized = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final mod = modifiers[normalized];
    if (mod?.straordinario != null) {
      return mod!.straordinario!.numTecnici.toDouble();
    }
    if (targetDate.weekday == DateTime.sunday) return 0.0;
    if (mod != null && mod.chiusuraAziendale) return 0.0;
    if (targetDate.weekday == DateTime.saturday) return 0.0;

    final int effectiveNMax =
        (config.nMax - (mod?.tecnicoIndisponibile ?? 0) - (mod?.demo ?? 0))
            .clamp(0, config.nMax);
    return effectiveNMax.toDouble();
  }

  static double _getScheduledPersonnel(
    DateTime targetDate,
    List<ScheduleEntry>? schedule,
  ) {
    if (schedule == null) return 0.0;
    final normalized = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    return schedule
        .where(
          (e) => DateTime(e.date.year, e.date.month, e.date.day) == normalized,
        )
        .length
        .toDouble();
  }

  static double _getScheduledVans(
    DateTime targetDate,
    List<ScheduleEntry>? schedule,
  ) {
    if (schedule == null) return 0.0;
    final normalized = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final dayEntries = schedule
        .where(
          (e) => DateTime(e.date.year, e.date.month, e.date.day) == normalized,
        )
        .toList();

    final Map<String, int> techsPerTask = {};
    for (final entry in dayEntries) {
      if (entry.taskId.isEmpty || entry.taskId == '__idle__') continue;
      techsPerTask[entry.taskId] = (techsPerTask[entry.taskId] ?? 0) + 1;
    }

    int totalVans = 0;
    techsPerTask.forEach((taskId, techsCount) {
      totalVans += (techsCount + 2) ~/ 3;
    });

    return totalVans.toDouble();
  }

  static double _getVansCapacity(
    DateTime targetDate,
    Map<DateTime, DayCapacityModifiers> modifiers,
    AppConfigState config,
  ) {
    final normalized = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final mod = modifiers[normalized];
    final demoCount = mod?.demo ?? 0;
    final meccanicoCount = mod?.meccanico ?? 0;
    return (config.vansCount - demoCount - meccanicoCount)
        .clamp(0, config.vansCount)
        .toDouble();
  }

  static GanttCanvasDateRow _buildCalendarDayPresentation({
    required DateTime date,
    required int rowIndex,
    required bool isWeekend,
    required bool isCompanyClosure,
    required Map<DateTime, DayCapacityModifiers> modifiers,
    required AppConfigState config,
    required List<ScheduleEntry>? schedule,
    required GanttCalendarViewMode viewMode,
    required ColorScheme colorScheme,
  }) {
    const dayNames = ["LUN", "MAR", "MER", "GIO", "VEN", "SAB", "DOM"];
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final mod = modifiers[normalizedDate];
    final hasOvertime = mod?.straordinario != null;
    final isClosed = isCompanyClosure || (mod?.chiusuraAziendale ?? false);

    Color textColor = Colors.grey[700]!;
    Color bgColor = rowIndex.isEven ? const Color(0xFFF8F8F8) : Colors.white;

    double sat = 0.0;
    String labelSuffix = "";
    if (viewMode == GanttCalendarViewMode.saturation) {
      final double cap = _getPersonnelCapacity(date, modifiers, config);
      final double scheduled = _getScheduledPersonnel(date, schedule);
      sat = cap > 0.0 ? (scheduled / cap).clamp(0.0, 1.0) : 0.0;
      labelSuffix = " (${scheduled.toInt()}/${cap.toInt()})";
    } else if (viewMode == GanttCalendarViewMode.vans) {
      final double cap = _getVansCapacity(date, modifiers, config);
      final double scheduled = _getScheduledVans(date, schedule);
      sat = cap > 0.0 ? (scheduled / cap).clamp(0.0, 1.0) : 0.0;
      labelSuffix = " (${scheduled.toInt()}/${cap.toInt()})";
    }

    if (viewMode != GanttCalendarViewMode.none && sat > 0.0) {
      final targetColor = viewMode == GanttCalendarViewMode.saturation
          ? colorScheme.secondary
          : colorScheme.tertiary;
      final double satExponential = sat * sat;
      final double targetAlpha = (satExponential * 0.8).clamp(0.05, 0.8);
      bgColor = Color.lerp(bgColor, targetColor, targetAlpha)!;
    } else if ((isWeekend || isClosed) && !hasOvertime) {
      textColor = Colors.grey[400]!;
      bgColor = const Color(0xFFEEEEEE);
    }

    final String dayName = dayNames[date.weekday - 1];
    final String secondaryLabel = viewMode != GanttCalendarViewMode.none
        ? "$dayName$labelSuffix"
        : dayName;

    final Color secondaryTextColor =
        viewMode != GanttCalendarViewMode.none && sat > 0.0
        ? colorScheme.primary
        : textColor.withValues(alpha: 0.7);

    final String? overtimeBadgeText = hasOvertime
        ? "${mod!.straordinario!.numTecnici}t${mod.straordinario!.mezzaGiornata ? '½' : ''}"
        : null;

    final String tooltipText = hasOvertime
        ? "Straordinario Attivo"
        : (viewMode != GanttCalendarViewMode.none
              ? "Saturazione: ${(sat * 100).toStringAsFixed(0)}%$labelSuffix"
              : "Doppio click per gestire");

    return GanttCanvasDateRow(
      date: date,
      isWeekend: isWeekend,
      isCompanyClosure: isClosed,
      heatmapBackgroundColor: bgColor,
      heatmapForegroundColor: textColor,
      secondaryTextColor: secondaryTextColor,
      secondaryLabel: secondaryLabel,
      overtimeBadgeText: overtimeBadgeText,
      tooltipText: tooltipText,
    );
  }

  Widget _buildDateCell(
    DateTime date,
    int rowIndex,
    Map<DateTime, DayCapacityModifiers> modifiers,
  ) {
    return GanttDateHeader(
      date: date,
      rowIndex: rowIndex,
      modifiers: modifiers,
      isHovered: false,
      onAction: () => _showUnavailabilityDialog(date),
    );
  }

  Widget _buildEmptyCell(int rowIndex, int colIndex, DateTime date) {
    final isWeekend = date.weekday >= 6;
    final data = context.read<DataState>();
    final mod = data.modifiers[DateTime(date.year, date.month, date.day)];
    final hasOvertime = mod?.straordinario != null;
    final isClosed = mod?.chiusuraAziendale ?? false;

    final ganttColors = Theme.of(context).extension<GanttThemeColors>()!;
    final bool isRestrictedDay = isWeekend || isClosed;
    final int numWorkingTechs = hasOvertime
        ? mod!.straordinario!.numTecnici
        : 0;
    final bool isNonWorkingCell =
        isRestrictedDay && (!hasOvertime || colIndex >= numWorkingTechs);

    final Color bgColor = isNonWorkingCell
        ? ganttColors.weekendBg
        : (rowIndex.isEven
              ? ganttColors.alternateRowEven
              : ganttColors.alternateRowOdd);

    // Nessuna gesture drag-drop: la gestione è interamente basata su tap/interazioni statiche
    return GestureDetector(
      onSecondaryTapDown: (details) => _showUnavailabilityDialog(date),
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          border: Border.all(color: Colors.black.withValues(alpha: 0.02)),
        ),
      ),
    );
  }

  Widget _buildSpecialCell(
    GanttCellLayout layout,
    double colWidth,
    int rowIndex,
  ) {
    final date = _currentLayout.days[rowIndex - 1].date;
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
        isRestrictedDay && (!hasOvertime || layout.colIndex >= numWorkingTechs);

    if (isCellExcluded) {
      return _buildEmptyCell(rowIndex, layout.colIndex, date);
    }

    return GanttSpecialCell(
      layout: layout,
      isAlternate: rowIndex.isEven,
      isHovered: false,
    );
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
        const PopupMenuDivider(),
        PopupMenuItem(
          onTap: () {
            // Attiva swap mode: questo task diventa la source
            context.read<SolverState>().setSwapSource(task);
            _focusNode.requestFocus();
          },
          child: const LabelIcon(
            Icons.swap_horiz_rounded,
            "Scambia date con...",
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

  Widget _buildWipPanel(BuildContext context, List<TaskModel> unplannedTasks) {
    final colorScheme = Theme.of(context).colorScheme;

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
                          ), // Spazio per la scrollbar al fondo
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
            child: GestureDetector(
              onSecondaryTapDown: (details) {
                _showWipContextMenu(context, details.globalPosition);
              },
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
      ),
    );
  }

  bool _areVectorsCompatible(List<int> a, List<int> b) {
    return const ListEquality<int>().equals(a, b);
  }

  void _showWipContextMenu(BuildContext context, Offset position) {
    final solver = context.read<SolverState>();
    final config = context.read<AppConfigState>();
    final task = widget.task;
    final swapSource = solver.swapSource;
    final bool isSwapActive = swapSource != null;

    bool isCompatible = false;
    if (isSwapActive) {
      final sourceVector = swapSource.calculateRequiredWorkforceVector(
        hMax: config.hMax,
        overtimeLimit: config.overtimeLimit,
      );
      final targetVector = task.calculateRequiredWorkforceVector(
        hMax: config.hMax,
        overtimeLimit: config.overtimeLimit,
      );
      isCompatible =
          _areVectorsCompatible(sourceVector, targetVector) &&
          swapSource.id != task.id;
    }

    showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: <PopupMenuEntry<dynamic>>[
        if (isSwapActive) ...[
          PopupMenuItem(
            enabled: isCompatible,
            onTap: () {
              if (isCompatible) {
                final swapped = solver.executeSwap(
                  task,
                  config,
                  context.read<DataState>(),
                );
                if (swapped) {
                  AppLogger.info(
                    'GANTT',
                    '[SWAP_DONE_WIP] source=${swapSource.id} target=${task.id}',
                  );
                  AppNotification.showSuccess(
                    context,
                    'Date scambiate: ${swapSource.id.formattedTaskId} ↔ ${task.id.formattedTaskId}',
                    duration: const Duration(seconds: 3),
                  );
                }
              }
            },
            child: LabelIcon(
              Icons.swap_horiz_rounded,
              isCompatible
                  ? "Completa scambio con ${swapSource.id.formattedTaskId}"
                  : "Non compatibile con ${swapSource.id.formattedTaskId}",
            ),
          ),
          PopupMenuItem(
            onTap: () {
              solver.setSwapSource(null);
            },
            child: const LabelIcon(
              Icons.close_rounded,
              "Annulla modalità scambio",
            ),
          ),
          const PopupMenuDivider(),
        ],
        PopupMenuItem(
          onTap: () {
            solver.setSwapSource(task);
          },
          child: const LabelIcon(
            Icons.swap_horiz_rounded,
            "Scambia date con...",
          ),
        ),
      ],
    );
  }
}
