part of 'gantt_chart.dart';

extension _GanttCellBuilders on _GanttChartState {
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
        callSetState(() => _isDragging = true);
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
        callSetState(() {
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
      height: _GanttChartState.rowHeight,
      child: _wrapWithSelection(
        child: buildTaskCell(cell, colWidth, _GanttChartState.rowHeight),
        isSelected: true,
      ),
    );
  }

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
      child: TaskCellContent(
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
