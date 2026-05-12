import 'package:flutter/material.dart';
import '../core/app_logger.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';
import 'dart:math' as math;
import 'dnd_confirm_dialog.dart';
import '../state/solver_state.dart';
import '../state/data_state.dart';
import '../state/layout_state.dart';
import '../services/gantt_layout_engine.dart';
import 'resource_management_dialog.dart';
import 'gantt_tooltip.dart';
import 'gantt/gantt_zoom_controls.dart';
import 'gantt/gantt_special_cell.dart';
import 'gantt/gantt_date_header.dart';
import '../core/date_utils.dart';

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
            painter: _DiagonalStripesPainter(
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

  Widget _buildDateCell(DateTime date, int rowIndex) {
    final data = context.watch<DataState>();
    final isHovered =
        _hoveredDate != null && DateUtils.isSameDay(_hoveredDate!, date);

    return GanttDateHeader(
      date: date,
      rowIndex: rowIndex,
      modifiers: data.modifiers,
      isHovered: isHovered,
      onAction: () => _showUnavailabilityDialog(date),
    );
  }

  Widget _buildEmptyCell(int rowIndex, DateTime date) {
    final isWeekend = date.weekday >= 6;
    final data = context.read<DataState>();
    final mod = data.modifiers[DateTime(date.year, date.month, date.day)];
    final hasOvertime = mod?.straordinario != null;
    final isClosed = mod?.chiusuraAziendale ?? false;

    Color bgColor;
    if (_hoveredDate != null && DateUtils.isSameDay(_hoveredDate!, date)) {
      bgColor = Theme.of(
        context,
      ).colorScheme.primaryContainer.withValues(alpha: 0.2);
    } else if ((isWeekend || isClosed) && !hasOvertime) {
      bgColor = const Color(0xFFF5F5F5); // Grigio weekend "spento"
    } else {
      bgColor = rowIndex.isEven
          ? const Color(0xFFF8F8F8)
          : const Color(0xFFF2F2F2);
    }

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
    final date = widget.layout.days[rowIndex - 1].date;
    final isWeekend = date.weekday >= 6;
    final data = context.read<DataState>();
    final mod = data.modifiers[DateTime(date.year, date.month, date.day)];
    final hasOvertime = mod?.straordinario != null;
    final isClosed = mod?.chiusuraAziendale ?? false;

    if ((isWeekend || isClosed) && !hasOvertime) {
      return _buildEmptyCell(rowIndex, date);
    }

    final isHoveredRow =
        _hoveredDate != null && DateUtils.isSameDay(_hoveredDate!, date);

    return GanttSpecialCell(
      layout: layout,
      isAlternate: rowIndex.isEven,
      isHovered: isHoveredRow,
    );
  }

  void _showUnavailabilityDialog(DateTime date) {
    showDialog(
      context: context,
      builder: (context) => const ResourceManagementDialog(),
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

  /// Wraps a widget with Draggable functionality for task cells.
  Widget _wrapWithDraggable(
    Widget child,
    GanttCellLayout cell,
    DateTime date,
    double colWidth,
  ) {
    if (_selectedCells.isEmpty) return child;

    // Check if THIS cell is part of the current selection
    final isPart = _selectedCells.any(
      (s) => s.taskId == cell.taskId && s.date == date,
    );
    if (!isPart) return child;

    return Draggable<Map<String, dynamic>>(
      data: {
        'taskId': cell.taskId,
        'fromDate': date,
        'scope': _selectionScope.name,
        'cellCount': _selectedCells.length,
      },
      onDragStarted: () {
        setState(() => _isDragging = true);
        context.read<SolverState>().lockSolver(cell.taskId!);
        final dates =
            _selectedCells
                .map((s) => s.date.toIso8601String().split('T')[0])
                .toSet()
                .toList()
              ..sort();
        AppLogger.trace(
          'GANTT',
          '[DND_DRAG_START] taskId=${cell.taskId} selectionScope=${_selectionScope.name} fromDate=${date.toIso8601String().split('T')[0]} selectedDays=$dates cellCount=${_selectedCells.length}',
        );
      },
      onDragEnd: (details) {
        final solver = context.read<SolverState>();
        setState(() {
          _isDragging = false;
          _hoveredDate = null;
        });
        if (!details.wasAccepted) {
          solver.unlockSolver("cancelled");
        }
        AppLogger.trace(
          'GANTT',
          '[DND_DRAG_END] taskId=${cell.taskId} fromDate=${date.toIso8601String().split('T')[0]} targetDate=${_hoveredDate?.toIso8601String().split('T')[0]} dropped=${details.wasAccepted}',
        );
      },
      feedback: Opacity(
        opacity: 0.6,
        child: Material(
          type: MaterialType.transparency,
          child: _buildDragGhost(cell, colWidth),
        ),
      ),
      child: child,
    );
  }

  /// Builds a visual ghost for the drag operation.
  Widget _buildDragGhost(GanttCellLayout cell, double colWidth) {
    // For single or day selection, show the horizontal block
    // For cross-day, show a stack or a summary chip
    if (_selectionScope == SelectionScope.cross) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 10)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.layers_outlined, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Text(
              "${cell.taskId} (${_selectedCells.length} blocchi)",
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }

    // Day or Single: show the task content itself
    return SizedBox(
      width: cell.spanCols * colWidth,
      height: rowHeight,
      child: _wrapWithSelection(
        child: buildTaskCell(cell, colWidth, rowHeight),
        isSelected: true,
      ),
    );
  }

  /// Wraps a task cell widget with a selection highlight border.
  /// Uses the app's existing [ColorScheme.secondary] for the highlight.
  Widget _wrapWithSelection({required Widget child, required bool isSelected}) {
    if (!isSelected) return child;
    final highlightColor = Theme.of(context).colorScheme.secondary;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: highlightColor, width: 2.5),
        borderRadius: BorderRadius.circular(6),
      ),
      child: child,
    );
  }

  Widget buildTaskCell(
    GanttCellLayout cell,
    double colWidth,
    double rowHeight, {
    VoidCallback? onCellSelected,
    VoidCallback? onBlockSelected,
    VoidCallback? onBlockCrossSelected,
  }) {
    final dayLayout = widget
        .layout
        .days[widget.layout.days.indexWhere((d) => d.cells.contains(cell))];
    return GanttTaskTooltip(
      taskId: cell.taskId!,
      date: dayLayout.date,
      dayHours: cell.hours ?? 0,
      dayTechs: cell.spanCols,
      child: _TaskCellContent(
        cell: cell,
        date: dayLayout.date,
        colWidth: colWidth,
        rowHeight: rowHeight,
        onCellSelected: onCellSelected,
        onBlockSelected: onBlockSelected,
        onBlockCrossSelected: onBlockCrossSelected,
      ),
    );
  }
}

class _TaskCellContent extends StatefulWidget {
  final GanttCellLayout cell;
  final DateTime date;
  final double colWidth;
  final double rowHeight;
  final VoidCallback? onCellSelected;
  final VoidCallback? onBlockSelected;
  final VoidCallback? onBlockCrossSelected;

  const _TaskCellContent({
    required this.cell,
    required this.date,
    required this.colWidth,
    required this.rowHeight,
    this.onCellSelected,
    this.onBlockSelected,
    this.onBlockCrossSelected,
  });

  @override
  State<_TaskCellContent> createState() => _TaskCellContentState();
}

class _TaskCellContentState extends State<_TaskCellContent> {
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
        Text(label, style: const TextStyle(fontSize: 13)),
      ],
    );
  }
}

class _DiagonalStripesPainter extends CustomPainter {
  final Color color;
  _DiagonalStripesPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;

    const double gap = 8.0;
    for (double i = -size.height; i < size.width; i += gap) {
      canvas.drawLine(
        Offset(i, 0),
        Offset(i + size.height, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
