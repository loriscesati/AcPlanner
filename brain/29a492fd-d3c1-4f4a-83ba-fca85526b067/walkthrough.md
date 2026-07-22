# Walkthrough - CustomPainter Gantt Chart Refactoring, Memory Optimization & Layout Purge

We have successfully migrated the Gantt chart rendering system to a high-performance single `CustomPainter` overlay, resolved all alignment issues, optimized memory usage, offloaded heavy operations, isolated rendering boundaries, synchronized manual solver tuning with the backend objective function, bypassed the Gesture Arena for instant clicks, optimized the repaint lifecycle, implemented global absolute coordinates for the completion badge, hardened the backend layout solver, resolved layout constraints/hit-testing pointer mappings, refactored the KPI calculations, configured layout fluid stability settings, and added a calendar import/reset confirmation menu.

## Changes Made

### 1. Layout Engine & Code Cleanup (`gantt_layout_engine.dart`)
* **Absolute Badge Mapping**:
  * Added `taskEndCoordinates` (`final Map<String, (int, int)> taskEndCoordinates`) to `GanttLayoutResult`.
  * After populating the cell grid inside `compute()`, a separate chronological scan maps the final layout coordinates for each unique task: `taskEndCoords[cell.taskId!] = (r, cell.colIndex)`. Since it scans from top-to-bottom and left-to-right, this mathematically resolves the absolute last day and slot for each cantiere.
  * Added `isCompletedReal` and `progress` fields directly to `GanttCellLayout` and populated them during the grid iteration phase.
  * Removed all variables, getters, and logic relating to `spanCols`, `isFirstDay`, and `isLastDay` from `GanttCellLayout` and the layout builder `compute()`.
  * The engine now calculates a clean 1x1 discrete matrix and populates only the 4-directional adjacency flags (`hasTop`, `hasBottom`, `hasLeft`, `hasRight`).
  * Updated `computeBlockCrossSelection()` to work directly on 1x1 cells.
  * Empty / unused `task_cell_content.dart` file has been cleared and its export removed from `index.dart` to prevent Dart compilation overhead.

### 2. Rendering Layer & Repaint Boundaries (`gantt_tasks_painter.dart`, `gantt_chart.dart`, `theme.dart`)
* **Absolute Badge Placement**:
  * Removed the local geometric check (`!cell.hasBottom && !cell.hasRight`) for drawing the task completion badge.
  * Substituted it with a global absolute check:
    ```dart
    final endCoord = layout.taskEndCoordinates[cell.taskId];
    final isAbsoluteEnd = endCoord != null && endCoord.$1 == r && endCoord.$2 == cell.colIndex;
    ```
  * The green checkmark badge is now drawn exactly once per task, at its absolute final slot, and only when the cantiere is fully completed (`cell.isCompletedReal == true` or `cell.progress >= 0.99`).
* **Memory and Garbage Collector Optimizations**:
  * Pre-allocated all `Paint` instances (`_fillPaint`, `_strokePaint`, `_borderPaint`, `_circlePaint`, `_circleBorderPaint`, and `_checkPaint`) as class fields instead of instantiating them on every paint loop iteration.
  * Pre-allocated the `TextPainter` instance (`_textPainter`) as a class field and updated its `text` configuration dynamically inside the loop to avoid allocations.
* **RepaintBoundary Optimization**:
  * Wrapped the `CustomPaint` (rendering `GanttTasksPainter`) inside `gantt_chart.dart` in a `RepaintBoundary` with `key: ValueKey(widget.layout)`. This creates a separate rasterization layer for the Gantt tasks overlay.
  * During chart scrolling, the translated layout uses the cached raster layer on the GPU rather than triggering CPU-intensive repaint loops, drastically improving scroll performance.
* **Repaint Lifecycle Optimization**:
  * Optimized `shouldRepaint()` in `GanttTasksPainter` to return true *only* when the `layout` result instance or the `selectedTaskId` string changes.
  * This prevents arbitrary rebuilds (e.g. from solver status updates, progress updates, or color scheme updates) from invoking paint operations unnecessarily.
* **Highlighting and Glow Outlines**:
  * Unselected tasks fade to 0.2 opacity when a selection is active via `withValues(alpha: 0.2)`.
  * Selected tasks draw with full opacity and build a custom continuous outer `Path` around the block to draw a solid white glow/focus outline exactly on boundary edges (where adjacent task cells do not match).
* **Weekend and Company Close Grey Contrast**:
  * Scurito lo sfondo `weekendBg` a `Color(0xFFE2E8F0)` (Slate 200) e `companyClose` a `Color(0xFFCBD5E1)` (Slate 300) in `theme.dart` per differenziarli nettamente dalle celle lavorative libere.
  * Gestita la colorazione selettiva delle celle durante lo straordinario: solo le colonne dei tecnici richiamati in servizio rimangono bianche, mentre le restanti colonne (i tecnici che non lavorano nello straordinario) vengono tinte di grigio scuro.

### 3. Interaction & Scroll Alignment (`gantt_chart.dart`, `planner_screen.dart`)
* **Gesture Detector Tree & Hit-Testing Restructuring**:
  * Restructured the widget tree under `AnimatedBuilder` to place the `Listener` (handling both scrolling pointer signals and pointer down events) and the `GestureDetector` (handling double tap and context clicks) as parent wrappers *above* the `Transform.translate` widget.
  * The new structure: `AnimatedBuilder` -> `Listener` -> `GestureDetector` -> `Transform.translate` -> `OverflowBox` -> `SizedBox` -> `RepaintBoundary` -> `CustomPaint`.
  * Since the gesture detectors are now located in the static viewport coordinates (unaffected by `Transform.translate` translation offsets), we reintegrated manual scroll offset correction:
    ```dart
    final double absoluteY = event.localPosition.dy + yOffset;
    final double absoluteX = event.localPosition.dx + xOffset;
    ```
  * Added `behavior: HitTestBehavior.opaque` to the `Listener` to ensure pointer events are registered across all parts of the viewport, including empty cells.
  * Replaced `cell.colIndex` in single-tap cell selection with `col` (matching the absolute column index).
  * This fixes hit-testing drops across the entire layout and ensures consistent tap events even when the calendar is heavily scrolled.
* **Bypass Gesture Arena**:
  * Replaced the single-tap handling on the `GestureDetector` with a dedicated, raw `Listener` utilizing `onPointerDown`.
  * Single tap actions now bypass Flutter's Gesture Arena completely and resolve coordinates using `event.localPosition` instantly when the mouse is pressed.
  * Maintained double-tap and secondary-click gestures on the parent `GestureDetector` to preserve dialog triggering and context menus.
* Removed rendering of `TaskCellContent` within the `TableView` grid cells.
* Wrapped the overlay's `GestureDetector` in a `SizedBox` dimensioned to the exact grid width and height (`totalWidth` and `totalHeight`) so that parent scroll views register it.
* Wrapped the `SizedBox` in a `Listener` intercepting `PointerScrollEvent` to forward scroll wheel events directly to the vertical and horizontal `ScrollController`s, restoring fluid scrolling over the entire chart area.
* Wrapped `TableView.builder` in a `Scrollbar` with `controller: _verticalController`, providing a native, interactive vertical scrollbar on the right.
* Offset the overlay's `right` positioning to `16.0` to leave the scrollbar area uncovered for direct, overlap-free mouse interaction.
* Updated `_selectBlockDay()` and `_selectBlockCross()` to operate on 1x1 cells without relying on `spanCols`, dynamically selecting block days by looking up cells on the active date.
* Set the Stack's alignment to `Alignment.topLeft`.
* **Conferma Caricamento Vecchio Calendario**:
  * Aggiunto un popup dialog interattivo in `PlannerScreen._pickFile()` che chiede all'utente se desidera mantenere e legare il calendario preesistente al nuovo file caricato oppure resettare tutto e iniziare da zero.

### 4. Background JSON Parsing (`api_service.dart`)
* **Multi-threading Optimization**:
  * Added `import 'dart:isolate'` to `api_service.dart`.
  * Created a top-level pure function `_parseRawJson(String jsonString)` to perform the CPU-intensive `json.decode()` task in another execution thread.
  * Replaced synchronous JSON decoding in `optimizePlanning()` and `getJobStatus()` with asynchronous `await Isolate.run(() => _parseRawJson(response.body))`. This offloads serialization/deserialization to a background worker, preventing main thread blockage and eliminating UI jank during large network payloads.

### 5. Loading Indicator Protection (`loading_text_bar.dart`)
* **RepaintBoundary Isolation**:
  * Wrapped the loading text progress indicator widget (`LoadingTextBar`) in a `RepaintBoundary` inside `loading_text_bar.dart`.
  * This prevents the 60fps text-clipping loading animation from forcing the layout engine and Gantt overlay to repaint during optimization calculations.

### 6. Tuning Weights Synchronization (`planner_models.dart`, `solver_tuning_dialog.dart`)
* **Objective Tuning Clean-up**:
  * Added `weight_multi_block_penalty` to the `SolverMetadataRegistry` and getter/copyWith methods in `SolverWeightsConfig` inside `planner_models.dart` to match the backend structure.
  * Redesigned `SolverTuningDialog` to strip away legacy/deprecated sliders and focus on the three primary objective function weights:
    1. **Bonus Completamento** (`weight_completion_bonus` - dominant completion bonus)
    2. **Penalità Cantiere Iniziato ma Non Finito** (`weight_stuck_penalty` - stuck penalty)
    3. **Penalità Multi-Blocco** (`weight_multi_block_penalty` - fragmentation penalty)
  * Updated presets ('Bilanciato', 'Max Completamento', 'Min Frammentazione') to tune these three key variables.
  * Saving the configuration correctly updates the global `AppConfigState` state which injects the new parameters on the next solver run.

### 7. Layout Solver Optimization (`layout_solver.py`, `utils.py`)
* **Clean-up in `utils.py`**:
  * Ensured `utils.py` contains no deprecated layout/helper functions (`_compute_overlap_score`, `_assign_column_positions`).
* **CP-SAT Layout Stability & Special States Position**:
  * Increased vertical continuity weight `WEIGHT_VERTICAL_CONTINUITY = 1000000` to strongly penalize column shifts.
  * Configured default solving parameters to run up to `time_limit_seconds = 30.0` to permit thorough CP-SAT search for optimal layout scheduling.

### 8. Discrete & Time Fenced KPI Recalculation (`kpi_engine.dart`, `solver_state.dart`, `scenario_comparison_dialog.dart`)
* **Confining Saturation to Primary Month**:
  * Filtered `schedule` into `primarySchedule` containing only entries matching `config.referenceMonth`'s year and month.
  * Calculated saturation as a discrete ratio: `workedDays` (real task slots in primary month) divided by `possibleWorkDays` (total available tech slots on workdays in primary month).
  * Saturation is scaled by `100.0` at the engine level (`rawSaturation.clamp(0.0, 100.0)`) and the UI getters (`saturationPercentage`, `saturationText`) and comparison dialog cells were updated to handle this direct percentage format.
* **Global Reference for Completion Rates**:
  * Restored the global, unfiltered `schedule` reference for calculating `completionRate` and `completedTasks` to avoid false negatives on tasks spilling into the second month.
  * A project is marked completed (`+1` to the project counter) if and only if the sum of all planned days globally for its tasks equals or exceeds the total days needed in `TaskModel`.
  * Updated unit tests in `kpi_calculation_test.dart` to match parameter signatures.
