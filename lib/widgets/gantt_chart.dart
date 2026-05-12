import 'package:flutter/material.dart';
import '../core/app_logger.dart';
import 'package:provider/provider.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';
import 'dart:math' as math;
import 'dnd_confirm_dialog.dart';
import '../state/solver_state.dart';
import '../state/data_state.dart';
import '../services/gantt_layout_engine.dart';
import 'resource_management_dialog.dart';
import 'gantt_tooltip.dart';
import 'gantt/gantt_zoom_controls.dart';
import 'gantt/gantt_special_cell.dart';
import 'gantt/gantt_date_header.dart';
import 'task_cell_content.dart';
import 'gantt_cell_painters.dart';

part 'gantt_cell_builders.dart';

/// Represents a selected cell in the Gantt chart.
class GanttCellSelected {
  final String taskId;
  final DateTime date;
  final int colIndex;

  const GanttCellSelected({
    required this.taskId,
    required this.date,
    required this.colIndex,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GanttCellSelected &&
          taskId == other.taskId &&
          date == other.date &&
          colIndex == other.colIndex;

  @override
  int get hashCode => Object.hash(taskId, date, colIndex);
}

enum SelectionScope { single, day, cross }

class GanttChart extends StatefulWidget {
  final GanttLayoutResult layout;

  const GanttChart({super.key, required this.layout});

  @override
  State<GanttChart> createState() => _GanttChartState();
}

class _GanttChartState extends State<GanttChart> {
  late final ScrollController _verticalController = ScrollController();
  late final ScrollController _horizontalController = ScrollController();

  late int _visibleColumns;
  static const double rowHeight = 48.0;

  final _layoutEngine = GanttLayoutEngine();

  /// Currently selected cells (supports single-cell and block selection).
  Set<GanttCellSelected> _selectedCells = {};
  SelectionScope _selectionScope = SelectionScope.single;

  /// The date currently being hovered during a drag operation.
  DateTime? _hoveredDate;

  /// Whether a drag operation is currently active.
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    _visibleColumns = math.min(widget.layout.totalCols, 6); // Default zoom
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
    if (_selectedCells.length == 1 && _selectedCells.first == newSelection)
      return;
    setState(() {
      _selectedCells = {
        GanttCellSelected(taskId: taskId, date: date, colIndex: colIndex),
      };
      _selectionScope = SelectionScope.single;
    });
    AppLogger.trace(
      'GANTT',
      '[CELL_SELECT] taskId=$taskId date=${date.toIso8601String().split('T')[0]} colIndex=$colIndex action=selected',
    );
  }

  /// Selects all slots of the same taskId on the same day (block selection).
  /// [colIndex] is the anchor column, [spanCols] is the merged span width.
  void _selectBlockDay(
    String taskId,
    DateTime date,
    int colIndex,
    int spanCols,
  ) {
    final Set<GanttCellSelected> block = {};
    for (int i = 0; i < spanCols; i++) {
      final idx = colIndex + i;
      assert(
        idx >= 0 && idx < widget.layout.totalCols,
        'slot index ($idx) must be in [0, ${widget.layout.totalCols - 1}]',
      );
      block.add(GanttCellSelected(taskId: taskId, date: date, colIndex: idx));
    }
    // Assert: all belong to same taskId and date
    assert(
      block.every((c) => c.taskId == taskId && c.date == date),
      'All block-selected cells must share the same taskId and date',
    );
    setState(() {
      _selectedCells = block;
      _selectionScope = SelectionScope.day;
    });
    final slots = block.map((c) => c.colIndex).toList()..sort();
    AppLogger.trace(
      'GANTT',
      '[BLOCK_SELECT_DAY] taskId=$taskId date=${date.toIso8601String().split('T')[0]} selectedSlots=$slots',
    );
  }

  /// Selects all cells of [taskId] across days (cross-day block).
  /// For No-Gap tasks (PreemptionLock or Wj >= 48h): selects contiguous component containing [clickedDate].
  /// For flexible tasks: selects all occurrences in the month.
  void _selectBlockCross(int row, int col) {
    final selection = _layoutEngine.computeBlockCrossSelection(
      layoutResult: widget.layout,
      tapRow: row,
      tapCol: col,
      tasks: context.read<DataState>().tasks,
    );

    if (selection.isEmpty) return;

    // Recuperiamo il taskId dal primo elemento per creare gli oggetti GanttCellSelected
    final first = selection.first;
    final day = widget.layout.days[first.$1];
    final cell = day.cells.firstWhere(
      (c) => c.colIndex <= first.$2 && c.colIndex + c.spanCols > first.$2,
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
      _selectionScope = SelectionScope.cross;
    });
  }

  /// Clears the current cell selection and logs the action.
  void _clearSelection() {
    if (_selectedCells.isEmpty) return; // Nothing to clear
    setState(() => _selectedCells = {});
    AppLogger.trace(
      'GANTT',
      '[CELL_SELECT] taskId=null date=null colIndex=null action=cleared',
    );
  }

  void _handleZoomIn() {
    if (_visibleColumns > 2) {
      setState(() => _visibleColumns--);
    }
  }

  void _handleZoomOut() {
    if (_visibleColumns < widget.layout.totalCols) {
      setState(() => _visibleColumns++);
    }
  }

  /// Checks if a specific cell is currently selected.
  /// Matches by (taskId, date) since merged cells render as a single widget.
  bool _isCellSelected(String? taskId, DateTime date, int colIndex) {
    if (_selectedCells.isEmpty || taskId == null) return false;
    return _selectedCells.any((s) => s.taskId == taskId && s.date == date);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final colWidth = (constraints.maxWidth - 100) / _visibleColumns;
        const headerHeight = 40.0;
        const dateColWidth = 100.0;

        return Stack(
          children: [
            TableView.builder(
              verticalDetails: ScrollableDetails.vertical(
                controller: _verticalController,
              ),
              horizontalDetails: ScrollableDetails.horizontal(
                controller: _horizontalController,
              ),
              columnCount: widget.layout.totalCols + 1,
              rowCount: widget.layout.days.length + 1,
              pinnedColumnCount: 1,
              pinnedRowCount: 1,
              columnBuilder: (index) {
                if (index == 0) {
                  return const TableSpan(
                    extent: FixedTableSpanExtent(dateColWidth),
                    foregroundDecoration: TableSpanDecoration(
                      border: TableSpanBorder(
                        trailing: BorderSide(color: Colors.black12),
                      ),
                    ),
                  );
                }

                // In realtà TableSpan è per l'intera colonna.
                // Ma i giorni cambiano per riga, non per colonna!
                // Ah, aspetta. Il Gantt di AcPlanner ha le DATE sulle RIGHE (vicinity.row) e i TECNICI sulle COLONNE (vicinity.column).
                // Quindi la larghezza weekend deve essere applicata alle RIGHE? No, la larghezza è della colonna (tecnico).
                // Aspetta, se le date sono sulle RIGHE, allora la LARGHEZZA del weekend non ha senso, semmai l'ALTEZZA?
                // Controlliamo il cellBuilder:
                // vicinity.row == 0 -> Header Tecnici
                // vicinity.column == 0 -> Header Date
                // Quindi le DATE sono le RIGHE.
                // Allora l'utente ha chiesto "larghezza_weekend = larghezza_giorno_lavorativo * 0.7"
                // ma probabilmente intendeva l'ALTEZZA della riga se le date sono righe.
                // O forse ha confuso riga/colonna.
                // Vediamo: "Le colonne dei weekend possono essere leggermente più strette".
                // Se le date fossero colonne, allora ok. Ma qui le date sono righe.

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
                        trailing: BorderSide(color: Colors.black12),
                      ),
                    ),
                  );
                }
                final date = widget.layout.days[index - 1].date;
                final isWeekend = date.weekday >= 6;
                final data = context.read<DataState>();
                final mod =
                    data.modifiers[DateTime(date.year, date.month, date.day)];
                final hasOvertime = mod?.straordinario != null;

                double height = rowHeight;
                if (isWeekend && !hasOvertime) {
                  height =
                      rowHeight * 0.8; // Leggermente più bassa se weekend vuoto
                }

                return TableSpan(
                  extent: FixedTableSpanExtent(height),
                  foregroundDecoration: const TableSpanDecoration(
                    border: TableSpanBorder(
                      trailing: BorderSide(color: Colors.black12),
                    ),
                  ),
                );
              },
              cellBuilder: (context, vicinity) {
                // Header Angolo
                if (vicinity.row == 0 && vicinity.column == 0) {
                  return TableViewCell(
                    child: _buildHeaderCell("", isHeader: true),
                  );
                }

                // Header Tecnici (Riga 0)
                if (vicinity.row == 0) {
                  return TableViewCell(
                    child: _buildHeaderCell(
                      "Tek. ${vicinity.column}",
                      isHeader: true,
                      colIndex: vicinity.column,
                    ),
                  );
                }

                final dayLayout = widget.layout.days[vicinity.row - 1];
                if (vicinity.column == 0) {
                  return TableViewCell(
                    child: DragTarget<Map<String, dynamic>>(
                      onWillAcceptWithDetails: (details) {
                        final data = details.data;
                        final taskId = data['taskId'] as String;
                        final fromDate = data['fromDate'] as DateTime;
                        final solver = context.read<SolverState>();
                        final error = solver.validateAndProcessDrop(
                          taskId: taskId,
                          fromDate: fromDate,
                          targetDate: dayLayout.date,
                        );
                        final isValid = error == null || error == "IGNORE";

                        if (_hoveredDate != dayLayout.date) {
                          setState(() => _hoveredDate = dayLayout.date);
                          AppLogger.trace(
                            'GANTT',
                            '[DND_DRAG_OVER] targetDate=${dayLayout.date.toIso8601String().split('T')[0]} isValidTarget=$isValid reason=${error ?? "ok"}',
                          );
                        }
                        return isValid;
                      },
                      onLeave: (_) => setState(() => _hoveredDate = null),
                      onAcceptWithDetails: (details) {
                        setState(() => _hoveredDate = null);
                        final data = details.data;
                        final taskId = data['taskId'] as String;
                        final fromDate = data['fromDate'] as DateTime;

                        final solver = context.read<SolverState>();
                        final error = solver.validateAndProcessDrop(
                          taskId: taskId,
                          fromDate: fromDate,
                          targetDate: dayLayout.date,
                        );

                        if (error == null) {
                          final dataState = context.read<DataState>();

                          // Assert: dialog non compare mai se isSolverLocked == false
                          assert(
                            solver.isSolverLocked,
                            "Solver must be locked before opening DND dialog",
                          );

                          showDialog<DndConfirmResult>(
                            context: context,
                            barrierDismissible: false,
                            builder: (context) => DndConfirmDialog(
                              taskId: taskId,
                              targetDate: dayLayout.date,
                            ),
                          ).then((result) {
                            if (!mounted) return;
                            if (result == null) {
                              solver.unlockSolver("cancelled");
                              return;
                            }

                            // Procedi all'aggiornamento (Step 3B)
                            // Per ora logghiamo solo l'intento come richiesto
                            AppLogger.trace(
                              'GANTT',
                              '[DND_EDIT_PREVIEW] taskId=$taskId targetDate=${result.targetDate} mode=${result.mode}',
                            );

                            solver.unlockSolver("confirmed");
                            dataState.applyDropAction(
                              taskId: taskId,
                              targetDate: dayLayout.date,
                              isHardConstraint:
                                  result.mode == DndConfirmMode.hard,
                            );

                            // Garantiamo che lo state sia propagato prima del build del payload
                            Future.microtask(() {
                              if (mounted) {
                                solver.optimize(repairAfterDrop: true);
                              }
                            });
                          });
                        } else if (error != "IGNORE") {
                          solver.unlockSolver("cancelled");
                          final messenger = ScaffoldMessenger.of(context);
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(error),
                              backgroundColor: Colors.redAccent,
                              duration: const Duration(seconds: 3),
                            ),
                          );
                        }
                      },
                      builder: (context, candidateData, rejectedData) =>
                          _buildDateCell(dayLayout.date, vicinity.row),
                    ),
                  );
                }

                final cell = _getCellAt(dayLayout, vicinity.column - 1);

                Widget? cellWidget;

                if (cell != null && cell.colIndex == vicinity.column - 1) {
                  switch (cell.type) {
                    case GanttCellType.task:
                      final isSelected = _isCellSelected(
                        cell.taskId,
                        dayLayout.date,
                        cell.colIndex,
                      );
                      Widget task = buildTaskCell(
                        cell,
                        colWidth,
                        rowHeight,
                        onCellSelected: () => _selectCell(
                          cell.taskId!,
                          dayLayout.date,
                          cell.colIndex,
                        ),
                        onBlockSelected: () => _selectBlockDay(
                          cell.taskId!,
                          dayLayout.date,
                          cell.colIndex,
                          cell.spanCols,
                        ),
                        onBlockCrossSelected: () => _selectBlockCross(
                          vicinity.row,
                          vicinity.column - 1,
                        ),
                      );

                      task = _wrapWithSelection(
                        child: task,
                        isSelected: isSelected,
                      );

                      if (isSelected) {
                        task = _wrapWithDraggable(
                          task,
                          cell,
                          dayLayout.date,
                          colWidth,
                        );
                        if (_isDragging) {
                          task = Opacity(opacity: 0.4, child: task);
                        }
                      }
                      cellWidget = task;
                      break;
                    case GanttCellType.nullSlot:
                      cellWidget = GestureDetector(
                        onTap: _clearSelection,
                        child: _buildEmptyCell(vicinity.row, dayLayout.date),
                      );
                      break;
                    case GanttCellType.error:
                      cellWidget = GestureDetector(
                        onTap: _clearSelection,
                        child: _buildErrorCell(cell),
                      );
                      break;
                    default:
                      cellWidget = GestureDetector(
                        onTap: _clearSelection,
                        child: _buildSpecialCell(cell, colWidth, vicinity.row),
                      );
                      break;
                  }
                }

                return TableViewCell(
                  columnMergeStart:
                      cell != null && cell.colIndex == vicinity.column - 1
                      ? cell.colIndex + 1
                      : null,
                  columnMergeSpan:
                      cell != null && cell.colIndex == vicinity.column - 1
                      ? cell.spanCols
                      : null,
                  child: DragTarget<Map<String, dynamic>>(
                    onWillAcceptWithDetails: (details) {
                      final data = details.data;
                      final taskId = data['taskId'] as String;
                      final fromDate = data['fromDate'] as DateTime;

                      final solver = context.read<SolverState>();
                      final error = solver.validateAndProcessDrop(
                        taskId: taskId,
                        fromDate: fromDate,
                        targetDate: dayLayout.date,
                      );
                      final isValid = error == null || error == "IGNORE";

                      if (_hoveredDate != dayLayout.date) {
                        setState(() => _hoveredDate = dayLayout.date);
                        AppLogger.trace(
                          'GANTT',
                          '[DND_DRAG_OVER] targetDate=${dayLayout.date.toIso8601String().split('T')[0]} isValidTarget=$isValid reason=${error ?? "ok"}',
                        );
                      }
                      return isValid;
                    },
                    onLeave: (_) => setState(() => _hoveredDate = null),
                    onAcceptWithDetails: (details) {
                      setState(() => _hoveredDate = null);
                      final data = details.data;
                      final taskId = data['taskId'] as String;
                      final fromDate = data['fromDate'] as DateTime;

                      final solver = context.read<SolverState>();
                      final error = solver.validateAndProcessDrop(
                        taskId: taskId,
                        fromDate: fromDate,
                        targetDate: dayLayout.date,
                      );

                      if (error == null) {
                        final dataState = context.read<DataState>();

                        // Assert: dialog non compare mai se isSolverLocked == false
                        assert(
                          solver.isSolverLocked,
                          "Solver must be locked before opening DND dialog",
                        );

                        showDialog<DndConfirmResult>(
                          context: context,
                          barrierDismissible: false,
                          builder: (context) => DndConfirmDialog(
                            taskId: taskId,
                            targetDate: dayLayout.date,
                          ),
                        ).then((result) {
                          if (!mounted) return;
                          if (result == null) {
                            solver.unlockSolver("cancelled");
                            return;
                          }

                          solver.unlockSolver("confirmed");
                          dataState.applyDropAction(
                            taskId: taskId,
                            targetDate: dayLayout.date,
                            isHardConstraint:
                                result.mode == DndConfirmMode.hard,
                          );

                          // Garantiamo che lo state sia propagato prima del build del payload
                          Future.microtask(() {
                            if (mounted) {
                              solver.optimize(repairAfterDrop: true);
                            }
                          });
                        });
                      } else if (error != "IGNORE") {
                        solver.unlockSolver("cancelled");
                        final messenger = ScaffoldMessenger.of(context);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(error),
                            backgroundColor: Colors.redAccent,
                            duration: const Duration(seconds: 3),
                          ),
                        );
                      }
                    },
                    builder: (context, candidateData, rejectedData) =>
                        cellWidget ?? const SizedBox.expand(),
                  ),
                );
              },
            ),
            // Zoom Controller
            Positioned(
              bottom: 20,
              right: 20,
              child: GanttZoomControls(
                visibleColumns: _visibleColumns,
                totalCols: widget.layout.totalCols,
                onZoomIn: _handleZoomIn,
                onZoomOut: _handleZoomOut,
              ),
            ),
          ],
        );
      },
    );
  }

  GanttCellLayout? _getCellAt(GanttDayLayout day, int colIndex) {
    for (final cell in day.cells) {
      if (cell.colIndex == colIndex) return cell;
      // Se la colonna è coperta da uno span, ritorna la cella anchor
      if (cell.colIndex < colIndex &&
          cell.colIndex + cell.spanCols > colIndex) {
        return cell;
      }
    }
    return null;
  }

  void callSetState(VoidCallback fn) => setState(fn);
}

