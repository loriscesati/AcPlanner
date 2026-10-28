import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/planner_models.dart';
import '../../state/drafting_state.dart';
import 'gantt_canvas_constants.dart';
import 'gantt_canvas_date_sidebar.dart';
import 'gantt_canvas_geometry.dart';
import 'gantt_canvas_grid_painter.dart';
import 'gantt_canvas_tech_header.dart';
import 'gantt_canvas_viewport.dart';
import 'gantt_layout_engine.dart';
import 'gantt_tasks_painter.dart';

export 'gantt_canvas_date_sidebar.dart' show GanttCanvasDateRow;
export 'gantt_canvas_grid_painter.dart' show GanttCanvasDayType;
export 'gantt_canvas_viewport.dart' show GanttCanvasFocusTarget;

/// Widget host per il rendering Canvas del Gantt.
///
/// Monta la griglia di base con viewport e culling coerenti,
/// nonché il layer visivo dei task in una singola passata Canvas,
/// con chrome pinnato (sidebar date a sinistra, header tecnici in alto,
/// e angolo statico top-left) coordinato con il pan/scroll della camera.
class GanttCanvasChart extends StatefulWidget {
  final int dayCount;
  final int slotCount;
  final double technicianColumnWidth;
  final Set<int> monthSeparatorRows;
  final ColorScheme colorScheme;

  /// Snapshot immutabile per-day delle zone non lavorative (weekend e chiusure aziendali).
  final Map<int, GanttCanvasDayType> nonWorkingDays;

  /// Snapshot immutabile delle righe data per la sidebar fissa a sinistra.
  final List<GanttCanvasDateRow>? dateRows;

  /// Snapshot immutabile del layout Gantt per il rendering dei blocchi task.
  final GanttLayoutResult? layout;

  /// ID del task attualmente selezionato (se presente).
  final String? selectedTaskId;

  /// Set delle celle attualmente selezionate (singole o a blocco).
  final Set<GanttCellSelected> selectedCells;

  /// Set degli ID di task con data fissa o preemption lock.
  final Set<String> lockedTaskIds;

  /// Callback opzionale invocata quando l'utente effettua un tap sinistro su una cella valida dell'area body.
  final void Function(int dayIndex, int slotIndex, bool isAltPressed)?
  onCanvasCellTap;

  /// Callback opzionale invocata quando l'utente effettua un doppio click su una cella valida dell'area body.
  final void Function(int dayIndex, int slotIndex)? onCanvasCellDoubleTap;

  /// Callback opzionale invocata quando l'utente effettua un click destro su una cella valida dell'area body.
  final void Function(int dayIndex, int slotIndex, Offset globalPosition)?
  onCanvasCellSecondaryTap;

  /// Callback opzionale invocata quando il cursore del mouse si sposta su una cella del body o ne esce.
  final void Function(int? dayIndex, int? slotIndex, Offset globalPosition)?
  onCanvasHover;

  /// Target opzionale per posizionare la camera su una cella specifica.
  final GanttCanvasFocusTarget? focusTarget;

  /// Callback opzionale invocata quando l'utente effettua un doppio click su una riga data della sidebar.
  final void Function(int dayIndex)? onDateDoubleTap;

  /// Callback opzionale invocata quando il cursore entra o esce da una riga data della sidebar.
  final void Function(int? dayIndex, Offset globalPosition)? onDateHover;

  /// Override esplicito opzionale per la modalità draft (se null, viene letto da [DraftingState]).
  final bool? isDraftMode;

  /// Istanza opzionale di [DraftingState] (se null, viene cercata nel BuildContext).
  final DraftingState? draftingState;

  const GanttCanvasChart({
    super.key,
    required this.dayCount,
    required this.slotCount,
    required this.technicianColumnWidth,
    required this.monthSeparatorRows,
    required this.colorScheme,
    this.nonWorkingDays = const {},
    this.dateRows,
    this.layout,
    this.selectedTaskId,
    this.selectedCells = const {},
    this.lockedTaskIds = const {},
    this.focusTarget,
    this.onCanvasCellTap,
    this.onCanvasCellDoubleTap,
    this.onCanvasCellSecondaryTap,
    this.onCanvasHover,
    this.onDateDoubleTap,
    this.onDateHover,
    this.isDraftMode,
    this.draftingState,
  });

  @override
  State<GanttCanvasChart> createState() => GanttCanvasChartState();
}

class GanttCanvasChartState extends State<GanttCanvasChart> {
  double _worldOffsetX = 0.0;
  double _worldOffsetY = 0.0;

  Size _viewportSize = Size.zero;
  bool _isDragging = false;

  GanttCanvasFocusTarget? _lastAppliedFocusTarget;
  GanttCanvasFocusTarget? _highlightTarget;
  Timer? _highlightTimer;
  final FocusNode _focusNode = FocusNode();

  @override
  void didUpdateWidget(GanttCanvasChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusTarget != oldWidget.focusTarget) {
      if (widget.focusTarget == null) {
        _lastAppliedFocusTarget = null;
        _highlightTimer?.cancel();
        _highlightTimer = null;
        _highlightTarget = null;
      }
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _highlightTimer?.cancel();
    _highlightTimer = null;
    super.dispose();
  }

  /// Restituisce l'offset world X corrente.
  double get worldOffsetX => _worldOffsetX;

  /// Restituisce l'offset world Y corrente.
  double get worldOffsetY => _worldOffsetY;


  /// Restituisce la matrice di trasformazione camera world -> screen corrente.
  Matrix4 get camera =>
      Matrix4.translationValues(-_worldOffsetX, -_worldOffsetY, 0.0);

  /// Restituisce un riepilogo diagnostico dello stato corrente del widget.
  String debugSummary() {
    return '[GANTT_CANVAS_CHART] days=${widget.dayCount} slots=${widget.slotCount} colWidth=${widget.technicianColumnWidth} viewport=$_viewportSize offsetX=$_worldOffsetX offsetY=$_worldOffsetY';
  }

  void _handlePanStart(DragStartDetails details) {
    _isDragging = true;
    _handleExit();
  }

  void _handlePanUpdate(
    DragUpdateDetails details,
    GanttCanvasGeometry geometry,
    Size viewportSize,
  ) {
    _updateWorldOffset(
      deltaX: -details.delta.dx,
      deltaY: -details.delta.dy,
      geometry: geometry,
      viewportSize: viewportSize,
      source: 'drag',
    );
  }

  void _handlePanEnd(DragEndDetails details) {
    _isDragging = false;
  }

  void _handlePanCancel() {
    _isDragging = false;
  }



  int? _hoveredDayIndex;
  int? _hoveredSlotIndex;
  int? _hoveredDateIndex;
  MouseCursor _currentCursor = SystemMouseCursors.basic;

  MouseCursor _computeCursor(int? dayIndex, int? slotIndex) {
    if (dayIndex == null || slotIndex == null || widget.layout == null) {
      return SystemMouseCursors.basic;
    }
    if (dayIndex < 0 || dayIndex >= widget.layout!.days.length) {
      return SystemMouseCursors.basic;
    }
    final day = widget.layout!.days[dayIndex];
    GanttCellLayout? cell;
    for (final c in day.cells) {
      if (c.colIndex == slotIndex) {
        cell = c;
        break;
      }
    }
    if (cell == null) {
      return SystemMouseCursors.basic;
    }

    if (cell.type == GanttCellType.error ||
        (cell.errorMsg != null && cell.errorMsg!.isNotEmpty)) {
      return SystemMouseCursors.help;
    }
    if (cell.type == GanttCellType.holiday ||
        cell.type == GanttCellType.absence ||
        cell.type == GanttCellType.demo ||
        cell.type == GanttCellType.companyClose) {
      return SystemMouseCursors.help;
    }
    if (cell.type == GanttCellType.task && cell.taskId != null) {
      return SystemMouseCursors.click;
    }

    return SystemMouseCursors.basic;
  }

  void _handleHover(PointerHoverEvent event, double bodyLeft, double bodyTop) {
    if (_isDragging) return;

    final Offset localPos = event.localPosition;

    // Caso 1: Cursore nella sidebar date (x >= 0 && x < bodyLeft && y >= bodyTop)
    if (localPos.dx >= 0 && localPos.dx < bodyLeft && localPos.dy >= bodyTop) {
      if (_hoveredDayIndex != null || _hoveredSlotIndex != null) {
        _hoveredDayIndex = null;
        _hoveredSlotIndex = null;
        widget.onCanvasHover?.call(null, null, Offset.zero);
      }

      final geometry = GanttCanvasGeometry(
        dayCount: widget.dayCount,
        slotCount: widget.slotCount,
        technicianColumnWidth: widget.technicianColumnWidth,
      );

      final double worldY = (localPos.dy - bodyTop) + _worldOffsetY;
      final int dayIndex = geometry.dayIndexAtWorldY(worldY);

      if (dayIndex >= 0 && dayIndex < widget.dayCount) {
        if (_currentCursor != SystemMouseCursors.click) {
          setState(() {
            _currentCursor = SystemMouseCursors.click;
          });
        }
        if (dayIndex != _hoveredDateIndex) {
          _hoveredDateIndex = dayIndex;
          widget.onDateHover?.call(dayIndex, event.position);
        }
      } else {
        if (_currentCursor != SystemMouseCursors.basic) {
          setState(() {
            _currentCursor = SystemMouseCursors.basic;
          });
        }
        if (_hoveredDateIndex != null) {
          _hoveredDateIndex = null;
          widget.onDateHover?.call(null, event.position);
        }
      }
      return;
    }

    // Caso 2: Cursore su corner top-left o header tecnici (y < bodyTop || x < 0)
    if (localPos.dy < bodyTop || localPos.dx < 0) {
      if (_hoveredDateIndex != null) {
        _hoveredDateIndex = null;
        widget.onDateHover?.call(null, event.position);
      }
      if (_hoveredDayIndex != null || _hoveredSlotIndex != null) {
        _hoveredDayIndex = null;
        _hoveredSlotIndex = null;
        widget.onCanvasHover?.call(null, null, Offset.zero);
      }
      if (_currentCursor != SystemMouseCursors.basic) {
        setState(() {
          _currentCursor = SystemMouseCursors.basic;
        });
      }
      return;
    }

    // Caso 3: Cursore nel body (x >= bodyLeft && y >= bodyTop)
    if (_hoveredDateIndex != null) {
      _hoveredDateIndex = null;
      widget.onDateHover?.call(null, event.position);
    }

    final hit = _hitTestCell(localPos, bodyLeft, bodyTop);
    final int? newDay = hit?.dayIndex;
    final int? newSlot = hit?.slotIndex;

    if (newDay == _hoveredDayIndex && newSlot == _hoveredSlotIndex) {
      return;
    }

    _hoveredDayIndex = newDay;
    _hoveredSlotIndex = newSlot;

    final MouseCursor newCursor = _computeCursor(newDay, newSlot);
    if (newCursor != _currentCursor) {
      setState(() {
        _currentCursor = newCursor;
      });
    }

    widget.onCanvasHover?.call(newDay, newSlot, event.position);
  }

  void _handleExit() {
    if (_hoveredDateIndex == null &&
        _hoveredDayIndex == null &&
        _hoveredSlotIndex == null &&
        _currentCursor == SystemMouseCursors.basic) {
      return;
    }

    if (_hoveredDateIndex != null) {
      _hoveredDateIndex = null;
      widget.onDateHover?.call(null, Offset.zero);
    }

    if (_hoveredDayIndex != null || _hoveredSlotIndex != null) {
      _hoveredDayIndex = null;
      _hoveredSlotIndex = null;
      widget.onCanvasHover?.call(null, null, Offset.zero);
    }

    if (_currentCursor != SystemMouseCursors.basic) {
      setState(() {
        _currentCursor = SystemMouseCursors.basic;
      });
    }
  }

  ({int dayIndex, int slotIndex})? _hitTestCell(
    Offset localPosition,
    double bodyLeft,
    double bodyTop,
  ) {
    // 1. Accetta solo click nell'area body (ignora sidebar, header e corner)
    if (localPosition.dx < bodyLeft || localPosition.dy < bodyTop) {
      return null;
    }

    // 2. Converti le coordinate screen del body in coordinate world
    final double bodyScreenX = localPosition.dx - bodyLeft;
    final double bodyScreenY = localPosition.dy - bodyTop;

    final double worldX = bodyScreenX + _worldOffsetX;
    final double worldY = bodyScreenY + _worldOffsetY;

    // 3. Ricava indici riga/giorno e colonna/tecnico
    final int dayIndex = (worldY / GanttCanvasConstants.dayRowHeight).floor();
    final int slotIndex = (worldX / widget.technicianColumnWidth).floor();

    // 4. Valida i limiti del canvas
    if (dayIndex < 0 ||
        dayIndex >= widget.dayCount ||
        slotIndex < 0 ||
        slotIndex >= widget.slotCount) {
      return null;
    }

    return (dayIndex: dayIndex, slotIndex: slotIndex);
  }

  void _handleTapUp(Offset localPosition, double bodyLeft, double bodyTop) {
    _focusNode.requestFocus();
    if (_isDragging) return;
    final hit = _hitTestCell(localPosition, bodyLeft, bodyTop);
    if (hit == null) return;

    final draftingState =
        widget.draftingState ?? context.read<DraftingState?>();
    final bool isDraftMode =
        widget.isDraftMode ?? draftingState?.isDraftMode ?? false;

    if (isDraftMode && draftingState != null) {
      if (widget.layout != null &&
          hit.dayIndex >= 0 &&
          hit.dayIndex < widget.layout!.days.length) {
        final dayLayout = widget.layout!.days[hit.dayIndex];
        GanttCellLayout? clickedCell;
        for (final c in dayLayout.cells) {
          if (c.colIndex == hit.slotIndex) {
            clickedCell = c;
            break;
          }
        }

        if (clickedCell != null &&
            clickedCell.type == GanttCellType.task &&
            clickedCell.taskId != null) {
          final taskId = clickedCell.taskId!;
          final keysPressed = HardwareKeyboard.instance.logicalKeysPressed;
          final bool isShiftPressed =
              keysPressed.contains(LogicalKeyboardKey.shiftLeft) ||
              keysPressed.contains(LogicalKeyboardKey.shiftRight);
          final bool isMultiSelect =
              keysPressed.contains(LogicalKeyboardKey.controlLeft) ||
              keysPressed.contains(LogicalKeyboardKey.controlRight) ||
              keysPressed.contains(LogicalKeyboardKey.metaLeft) ||
              keysPressed.contains(LogicalKeyboardKey.metaRight);

          if (isShiftPressed &&
              draftingState.sourceSelection != null &&
              draftingState.sourceSelection!.taskId == taskId) {
            final existingDates = draftingState.sourceSelection!.selectedDays;
            final minExisting = existingDates.reduce(
              (a, b) => a.isBefore(b) ? a : b,
            );
            final maxExisting = existingDates.reduce(
              (a, b) => a.isAfter(b) ? a : b,
            );
            final fromDate = minExisting.isBefore(dayLayout.date)
                ? minExisting
                : dayLayout.date;
            final toDate = maxExisting.isAfter(dayLayout.date)
                ? maxExisting
                : dayLayout.date;
            draftingState.addSourceDaysRange(taskId, fromDate, toDate);
          } else if (isMultiSelect) {
            if (draftingState.sourceSelection == null ||
                taskId == draftingState.sourceSelection!.taskId) {
              draftingState.toggleSourceDay(taskId, dayLayout.date);
            } else {
              draftingState.toggleTargetDay(
                taskId,
                dayLayout.date,
                draftingState.sourceSelection!.selectedDays.length,
              );
            }
          } else {
            // Click semplice: costruisci newSelection con TUTTE le date del task cliccato
            final Set<DateTime> allDays = <DateTime>{};
            for (final d in widget.layout!.days) {
              for (final c in d.cells) {
                if (c.type == GanttCellType.task && c.taskId == taskId) {
                  allDays.add(d.date);
                  break;
                }
              }
            }
            if (allDays.isEmpty) {
              allDays.add(dayLayout.date);
            }

            final newSelection = DraftSelection(
              taskId: taskId,
              selectedDays: allDays,
            );

            if (draftingState.sourceSelection == null ||
                taskId == draftingState.sourceSelection!.taskId) {
              draftingState.selectSource(newSelection);
            } else {
              final int allowedDays =
                  draftingState.sourceSelection!.selectedDays.length;
              final int existingDaysForTask = draftingState.targetSelections
                  .where((s) => s.taskId == taskId)
                  .fold(0, (sum, s) => sum + s.selectedDays.length);
              final int newTotal =
                  (draftingState.targetDaysCount - existingDaysForTask) +
                  newSelection.selectedDays.length;

              if (newTotal <= allowedDays) {
                draftingState.setTarget(newSelection);
              } else {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  const SnackBar(
                    content: Text('Troppi giorni selezionati'),
                    duration: Duration(seconds: 2),
                  ),
                );
              }
            }
          }
        } else {
          draftingState.cancelSelection();
        }
      } else {
        draftingState.cancelSelection();
      }
    }

    // Rileva stato tasto Alt (sinistro o destro)
    final bool isAltPressed =
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.altLeft,
        ) ||
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.altRight,
        );

    widget.onCanvasCellTap?.call(hit.dayIndex, hit.slotIndex, isAltPressed);
  }

  void _handleDoubleTapDown(
    Offset localPosition,
    double bodyLeft,
    double bodyTop,
  ) {
    if (_isDragging) return;

    final draftingState =
        widget.draftingState ?? context.read<DraftingState?>();
    final bool isDraftMode =
        widget.isDraftMode ?? draftingState?.isDraftMode ?? false;

    final geometry = GanttCanvasGeometry(
      dayCount: widget.dayCount,
      slotCount: widget.slotCount,
      technicianColumnWidth: widget.technicianColumnWidth,
    );

    // 1. Sidebar date: doppio click per aprire gestione indisponibilità
    if (localPosition.dx >= 0 &&
        localPosition.dx < bodyLeft &&
        localPosition.dy >= bodyTop) {
      final double worldY = (localPosition.dy - bodyTop) + _worldOffsetY;
      final int dayIndex = geometry.dayIndexAtWorldY(worldY);
      if (dayIndex >= 0 && dayIndex < widget.dayCount) {
        widget.onDateDoubleTap?.call(dayIndex);
      }
      return;
    }

    // 2. Corner top-left o header tecnici: ignora
    if (localPosition.dx < bodyLeft || localPosition.dy < bodyTop) {
      return;
    }

    // 3. Body: in draft mode sopprimi l'apertura del popup dettagli cantiere
    if (isDraftMode) return;

    final hit = _hitTestCell(localPosition, bodyLeft, bodyTop);
    if (hit == null) return;

    widget.onCanvasCellDoubleTap?.call(hit.dayIndex, hit.slotIndex);
  }

  void _handleSecondaryTapUp(
    Offset localPosition,
    Offset globalPosition,
    double bodyLeft,
    double bodyTop,
  ) {
    if (_isDragging) return;
    final hit = _hitTestCell(localPosition, bodyLeft, bodyTop);
    if (hit == null) return;

    widget.onCanvasCellSecondaryTap?.call(
      hit.dayIndex,
      hit.slotIndex,
      globalPosition,
    );
  }

  void _handlePointerScroll(
    PointerScrollEvent event,
    GanttCanvasGeometry geometry,
    Size viewportSize,
  ) {
    final isShiftPressed =
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.shiftLeft,
        ) ||
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.shiftRight,
        );

    final double deltaX = isShiftPressed
        ? event.scrollDelta.dx + event.scrollDelta.dy
        : event.scrollDelta.dx;
    final double deltaY = isShiftPressed ? 0.0 : event.scrollDelta.dy;

    _updateWorldOffset(
      deltaX: deltaX,
      deltaY: deltaY,
      geometry: geometry,
      viewportSize: viewportSize,
      source: 'wheel',
    );
  }

  void _updateWorldOffset({
    required double deltaX,
    required double deltaY,
    required GanttCanvasGeometry geometry,
    required Size viewportSize,
    required String source,
  }) {
    final double maxOffsetX = math.max(
      0.0,
      geometry.worldSize.width - viewportSize.width,
    );
    final double maxOffsetY = math.max(
      0.0,
      geometry.worldSize.height - viewportSize.height,
    );

    final double nextX = (_worldOffsetX + deltaX).clamp(0.0, maxOffsetX);
    final double nextY = (_worldOffsetY + deltaY).clamp(0.0, maxOffsetY);

    if (nextX != _worldOffsetX || nextY != _worldOffsetY) {
      assert(() {
        debugPrint(
          '[GANTT_CANVAS_PAN] source=$source offsetX=$nextX offsetY=$nextY',
        );
        return true;
      }());
      setState(() {
        _worldOffsetX = nextX;
        _worldOffsetY = nextY;
      });
    }
  }

  static double _clampOffsetX(
    double offset,
    double worldWidth,
    double viewportWidth,
  ) {
    final double maxOffset = math.max(0.0, worldWidth - viewportWidth);
    return offset.clamp(0.0, maxOffset);
  }

  static double _clampOffsetY(
    double offset,
    double worldHeight,
    double viewportHeight,
  ) {
    final double maxOffset = math.max(0.0, worldHeight - viewportHeight);
    return offset.clamp(0.0, maxOffset);
  }

  @override
  Widget build(BuildContext context) {
    final draftingState =
        widget.draftingState ?? context.watch<DraftingState?>();

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            if (draftingState != null) {
              draftingState.cancelSelection();
              return KeyEventResult.handled;
            }
          } else if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter) {
            if (draftingState != null && draftingState.isSwapReady) {
              draftingState.confirmSwap(context);
              return KeyEventResult.handled;
            }
          }
        }
        return KeyEventResult.ignored;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final Size totalSize = constraints.biggest;

        final geometry = GanttCanvasGeometry(
          dayCount: widget.dayCount,
          slotCount: widget.slotCount,
          technicianColumnWidth: widget.technicianColumnWidth,
        );

        final Size worldSize = geometry.worldSize;
        assert(
          worldSize.width >= 0 && worldSize.height >= 0,
          'worldSize non valida',
        );

        final bool hasChrome = widget.dateRows != null;
        final double bodyLeft = hasChrome
            ? GanttCanvasConstants.dateSidebarWidth
            : 0.0;
        final double bodyTop = hasChrome
            ? GanttCanvasConstants.headerHeight
            : 0.0;

        final Size bodyViewportSize = Size(
          math.max(0.0, totalSize.width - bodyLeft),
          math.max(0.0, totalSize.height - bodyTop),
        );
        _viewportSize = hasChrome ? bodyViewportSize : totalSize;

        // Applicazione del focus target se presente e nuovo
        if (widget.focusTarget != null &&
            widget.focusTarget != _lastAppliedFocusTarget) {
          final target = widget.focusTarget!;
          _lastAppliedFocusTarget = target;
          if (geometry.containsCell(
            dayIndex: target.dayIndex,
            slotIndex: target.slotIndex,
          )) {
            final cellRect = geometry.cellRect(
              dayIndex: target.dayIndex,
              slotIndex: target.slotIndex,
            );

            final currentVisibleLeft = _clampOffsetX(
              _worldOffsetX,
              worldSize.width,
              bodyViewportSize.width,
            );
            final currentVisibleTop = _clampOffsetY(
              _worldOffsetY,
              worldSize.height,
              bodyViewportSize.height,
            );
            final currentVisibleRight =
                currentVisibleLeft + bodyViewportSize.width;
            final currentVisibleBottom =
                currentVisibleTop + bodyViewportSize.height;

            final bool isFullyVisible =
                bodyViewportSize.width >= cellRect.width &&
                bodyViewportSize.height >= cellRect.height &&
                cellRect.left >= currentVisibleLeft &&
                cellRect.right <= currentVisibleRight &&
                cellRect.top >= currentVisibleTop &&
                cellRect.bottom <= currentVisibleBottom;

            if (!isFullyVisible) {
              final double targetCenterX = cellRect.left + cellRect.width / 2.0;
              final double targetCenterY = cellRect.top + cellRect.height / 2.0;
              final double targetOffsetX =
                  targetCenterX - bodyViewportSize.width / 2.0;
              final double targetOffsetY =
                  targetCenterY - bodyViewportSize.height / 2.0;

              _worldOffsetX = _clampOffsetX(
                targetOffsetX,
                worldSize.width,
                bodyViewportSize.width,
              );
              _worldOffsetY = _clampOffsetY(
                targetOffsetY,
                worldSize.height,
                bodyViewportSize.height,
              );
            }

            _highlightTarget = target;
            _highlightTimer?.cancel();
            _highlightTimer = Timer(const Duration(milliseconds: 1200), () {
              if (mounted) {
                setState(() {
                  _highlightTarget = null;
                });
              }
            });
          }
        }

        // Calcola gli offset clampati per la viewport effettiva del corpo
        final double clampedOffsetX = _clampOffsetX(
          _worldOffsetX,
          worldSize.width,
          bodyViewportSize.width,
        );
        final double clampedOffsetY = _clampOffsetY(
          _worldOffsetY,
          worldSize.height,
          bodyViewportSize.height,
        );

        // Se lo stato memorizzato eccede i limiti, pianifica sincronizzazione post-frame senza setState durante build
        if (clampedOffsetX != _worldOffsetX ||
            clampedOffsetY != _worldOffsetY) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_worldOffsetX != clampedOffsetX ||
                _worldOffsetY != clampedOffsetY) {
              setState(() {
                _worldOffsetX = clampedOffsetX;
                _worldOffsetY = clampedOffsetY;
              });
            }
          });
        }

        final Matrix4 camera = Matrix4.translationValues(
          -clampedOffsetX,
          -clampedOffsetY,
          0.0,
        );

        final visibleRange = GanttCanvasViewportCalculator.calculate(
          transform: camera,
          viewportSize: bodyViewportSize,
          geometry: geometry,
        );

        final gridPainter = GanttCanvasGridPainter(
          geometry: geometry,
          visibleRange: visibleRange,
          colorScheme: widget.colorScheme,
          monthSeparatorRows: widget.monthSeparatorRows,
          nonWorkingDays: widget.nonWorkingDays,
        );

        final draftingState =
            widget.draftingState ?? context.watch<DraftingState?>();
        final sourceSelection = draftingState?.sourceSelection;
        final targetSelections = draftingState?.targetSelections ?? const [];
        final pendingOverrides = draftingState?.pendingOverrides ?? const [];

        final tasksPainter = widget.layout != null
            ? GanttTasksPainter(
                layout: widget.layout!,
                colWidth: widget.technicianColumnWidth,
                rowHeight: GanttCanvasConstants.dayRowHeight,
                selectedTaskId: widget.selectedTaskId,
                selectedCells: widget.selectedCells,
                colorScheme: widget.colorScheme,
                lockedTaskIds: widget.lockedTaskIds,
                sourceSelection: sourceSelection,
                targetSelections: targetSelections,
                pendingOverrides: pendingOverrides,
              )
            : null;

        final specialCellsPainter = widget.layout != null
            ? _GanttCanvasSpecialCellsPainter(
                layout: widget.layout!,
                geometry: geometry,
                visibleRange: visibleRange,
                colorScheme: widget.colorScheme,
              )
            : null;

        final errorCellsPainter = widget.layout != null
            ? _GanttCanvasErrorCellsPainter(
                layout: widget.layout!,
                geometry: geometry,
                visibleRange: visibleRange,
                colorScheme: widget.colorScheme,
              )
            : null;

        final backgroundPainter = _GanttCanvasCameraPainter(
          gridPainter: gridPainter,
          specialCellsPainter: specialCellsPainter,
          errorCellsPainter: errorCellsPainter,
          highlightTarget: _highlightTarget,
          geometry: geometry,
          colorScheme: widget.colorScheme,
          clipRect: visibleRange.worldRect,
          camera: camera,
        );

        final tasksCameraPainter = _GanttCanvasTasksCameraPainter(
          tasksPainter: tasksPainter,
          clipRect: visibleRange.worldRect,
          camera: camera,
        );


        if (!hasChrome) {
          return Listener(
            onPointerSignal: (pointerSignal) {
              if (pointerSignal is PointerScrollEvent) {
                _handlePointerScroll(pointerSignal, geometry, bodyViewportSize);
              }
            },
            child: MouseRegion(
              cursor: _currentCursor,
              onHover: (event) => _handleHover(event, bodyLeft, bodyTop),
              onExit: (_) => _handleExit(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: _handlePanStart,
                onPanUpdate: (details) =>
                    _handlePanUpdate(details, geometry, bodyViewportSize),
                onPanEnd: _handlePanEnd,
                onPanCancel: _handlePanCancel,
                onTapUp: (details) =>
                    _handleTapUp(details.localPosition, bodyLeft, bodyTop),
                onDoubleTapDown: (details) => _handleDoubleTapDown(
                  details.localPosition,
                  bodyLeft,
                  bodyTop,
                ),
                onSecondaryTapUp: (details) => _handleSecondaryTapUp(
                  details.localPosition,
                  details.globalPosition,
                  bodyLeft,
                  bodyTop,
                ),
                child: SizedBox(
                  width: totalSize.width,
                  height: totalSize.height,
                  child: Stack(
                    children: [
                      // Layer 1 (Bottom): Background statico
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: totalSize,
                            painter: backgroundPainter,
                          ),
                        ),
                      ),
                      // Layer 2 (Middle): Task dinamici
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: totalSize,
                            painter: tasksCameraPainter,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final sidebarPainter = GanttCanvasDateSidebarPainter(
          dateRows: widget.dateRows!,
          verticalWorldOffset: clampedOffsetY,
          colorScheme: widget.colorScheme,
        );

        final headerPainter = GanttCanvasTechHeaderPainter(
          slotCount: widget.slotCount,
          technicianColumnWidth: widget.technicianColumnWidth,
          colorScheme: widget.colorScheme,
          horizontalWorldOffset: clampedOffsetX,
        );

        return Listener(
          onPointerSignal: (pointerSignal) {
            if (pointerSignal is PointerScrollEvent) {
              _handlePointerScroll(pointerSignal, geometry, bodyViewportSize);
            }
          },
          child: MouseRegion(
            cursor: _currentCursor,
            onHover: (event) => _handleHover(event, bodyLeft, bodyTop),
            onExit: (_) => _handleExit(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: _handlePanStart,
              onPanUpdate: (details) =>
                  _handlePanUpdate(details, geometry, bodyViewportSize),
              onPanEnd: _handlePanEnd,
              onPanCancel: _handlePanCancel,
              onTapUp: (details) =>
                  _handleTapUp(details.localPosition, bodyLeft, bodyTop),
              onDoubleTapDown: (details) => _handleDoubleTapDown(
                details.localPosition,
                bodyLeft,
                bodyTop,
              ),
              onSecondaryTapUp: (details) => _handleSecondaryTapUp(
                details.localPosition,
                details.globalPosition,
                bodyLeft,
                bodyTop,
              ),
              child: Stack(
                children: [
                  // a) body grid + task, traslato da camera X/Y (separato in layer distinti)
                  Positioned(
                    left: bodyLeft,
                    top: bodyTop,
                    right: 0,
                    bottom: 0,
                    child: Stack(
                      children: [
                        // Layer 1 (Bottom): Background statico
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: bodyViewportSize,
                              painter: backgroundPainter,
                            ),
                          ),
                        ),
                        // Layer 2 (Middle): Task dinamici
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: bodyViewportSize,
                              painter: tasksCameraPainter,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // b) sidebar date, applica solo verticalWorldOffset
                  Positioned(
                    left: 0,
                    top: bodyTop,
                    bottom: 0,
                    width: bodyLeft,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size(bodyLeft, bodyViewportSize.height),
                        painter: sidebarPainter,
                      ),
                    ),
                  ),
                  // c) header tecnici, applica solo horizontalWorldOffset
                  Positioned(
                    left: bodyLeft,
                    top: 0,
                    right: 0,
                    height: bodyTop,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size(bodyViewportSize.width, bodyTop),
                        painter: headerPainter,
                      ),
                    ),
                  ),
                  // d) corner statico top-left
                  Positioned(
                    left: 0,
                    top: 0,
                    width: bodyLeft,
                    height: bodyTop,
                    child: Container(
                      decoration: BoxDecoration(
                        color: widget.colorScheme.surfaceContainer,
                        border: Border(
                          right: BorderSide(
                            color: widget.colorScheme.onSurface.withValues(
                              alpha: 0.08,
                            ),
                            width: GanttCanvasConstants.gridLineWidth,
                          ),
                          bottom: BorderSide(
                            color: widget.colorScheme.onSurface.withValues(
                              alpha: 0.08,
                            ),
                            width: GanttCanvasConstants.gridLineWidth,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
}

/// Painter privato per il rendering Canvas delle celle speciali (ferie, assenze, demo, chiusura aziendale).
class _GanttCanvasSpecialCellsPainter extends CustomPainter {
  final GanttLayoutResult layout;
  final GanttCanvasGeometry geometry;
  final GanttCanvasVisibleRange visibleRange;
  final ColorScheme colorScheme;

  const _GanttCanvasSpecialCellsPainter({
    required this.layout,
    required this.geometry,
    required this.visibleRange,
    required this.colorScheme,
  });

  static bool _isSpecialCell(GanttCellType type) {
    return type == GanttCellType.holiday ||
        type == GanttCellType.absence ||
        type == GanttCellType.demo ||
        type == GanttCellType.companyClose;
  }

  static Color _getCellColor(GanttCellType type) {
    switch (type) {
      case GanttCellType.holiday:
        return Colors.green[100]!;
      case GanttCellType.absence:
        return Colors.orange[100]!;
      case GanttCellType.demo:
        return Colors.blue[100]!;
      case GanttCellType.companyClose:
        return Colors.red[100]!;
      default:
        return Colors.grey[100]!;
    }
  }

  static String _getCellLabel(GanttCellLayout cell) {
    if (cell.absenceLabel != null && cell.absenceLabel!.isNotEmpty) {
      return cell.absenceLabel!;
    }
    return cell.type.name.toUpperCase();
  }

  String debugSummary() {
    int count = 0;
    if (visibleRange.isEmpty || layout.days.isEmpty) {
      return '[GANTT_SPECIAL_CELLS] visibleDays=0 specials=0';
    }
    final int startDay = math.max(0, visibleRange.firstDay);
    final int endDay = math.min(
      layout.days.length - 1,
      visibleRange.lastDayInclusive,
    );
    if (startDay <= endDay) {
      for (int dayIndex = startDay; dayIndex <= endDay; dayIndex++) {
        final dayLayout = layout.days[dayIndex];
        for (final cell in dayLayout.cells) {
          if (cell.colIndex >= visibleRange.firstSlot &&
              cell.colIndex <= visibleRange.lastSlotInclusive &&
              _isSpecialCell(cell.type)) {
            count++;
          }
        }
      }
    }
    final int visibleDays = startDay <= endDay ? (endDay - startDay + 1) : 0;
    return '[GANTT_SPECIAL_CELLS] visibleDays=$visibleDays specials=$count';
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (visibleRange.isEmpty || layout.days.isEmpty) return;

    final int startDay = math.max(0, visibleRange.firstDay);
    final int endDay = math.min(
      layout.days.length - 1,
      visibleRange.lastDayInclusive,
    );
    if (startDay > endDay) return;

    final paint = Paint()..style = PaintingStyle.fill;

    for (int dayIndex = startDay; dayIndex <= endDay; dayIndex++) {
      final dayLayout = layout.days[dayIndex];
      for (final cell in dayLayout.cells) {
        if (!_isSpecialCell(cell.type)) continue;
        if (cell.colIndex < visibleRange.firstSlot ||
            cell.colIndex > visibleRange.lastSlotInclusive) {
          continue;
        }

        final double left = cell.colIndex * geometry.technicianColumnWidth;
        final double top = dayIndex * geometry.dayRowHeight;
        final double width = geometry.technicianColumnWidth;
        final double height = geometry.dayRowHeight;
        final Rect cellRect = Rect.fromLTWH(left, top, width, height);

        final Rect badgeRect = cellRect.deflate(4.0);
        if (badgeRect.width <= 0.0 || badgeRect.height <= 0.0) continue;

        final RRect rrect = RRect.fromRectAndRadius(
          badgeRect,
          const Radius.circular(4.0),
        );
        paint.color = _getCellColor(cell.type).withValues(alpha: 0.6);
        canvas.drawRRect(rrect, paint);

        final label = _getCellLabel(cell);
        final textSpan = TextSpan(
          text: label,
          style: const TextStyle(
            fontSize: 10,
            color: Colors.black54,
            fontWeight: FontWeight.bold,
          ),
        );
        final textPainter = TextPainter(
          text: textSpan,
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '...',
        );
        textPainter.layout(maxWidth: math.max(0.0, badgeRect.width - 4.0));

        final textX =
            badgeRect.left + (badgeRect.width - textPainter.width) / 2.0;
        final textY =
            badgeRect.top + (badgeRect.height - textPainter.height) / 2.0;
        textPainter.paint(canvas, Offset(textX, textY));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GanttCanvasSpecialCellsPainter oldDelegate) {
    return oldDelegate.layout != layout ||
        oldDelegate.geometry != geometry ||
        oldDelegate.visibleRange != visibleRange ||
        oldDelegate.colorScheme != colorScheme;
  }
}

/// Painter privato per il rendering Canvas delle celle errore (inconsistenze, task id mancanti, errorMsg).
class _GanttCanvasErrorCellsPainter extends CustomPainter {
  final GanttLayoutResult layout;
  final GanttCanvasGeometry geometry;
  final GanttCanvasVisibleRange visibleRange;
  final ColorScheme colorScheme;

  const _GanttCanvasErrorCellsPainter({
    required this.layout,
    required this.geometry,
    required this.visibleRange,
    required this.colorScheme,
  });

  static bool _isErrorCell(GanttCellLayout cell) {
    return cell.type == GanttCellType.error ||
        (cell.errorMsg != null && cell.errorMsg!.isNotEmpty);
  }

  String debugSummary() {
    int count = 0;
    if (visibleRange.isEmpty || layout.days.isEmpty) {
      return '[GANTT_ERROR_CELLS] visibleDays=0 errors=0';
    }
    final int startDay = math.max(0, visibleRange.firstDay);
    final int endDay = math.min(
      layout.days.length - 1,
      visibleRange.lastDayInclusive,
    );
    if (startDay <= endDay) {
      for (int dayIndex = startDay; dayIndex <= endDay; dayIndex++) {
        final dayLayout = layout.days[dayIndex];
        for (final cell in dayLayout.cells) {
          if (cell.colIndex >= visibleRange.firstSlot &&
              cell.colIndex <= visibleRange.lastSlotInclusive &&
              _isErrorCell(cell)) {
            count++;
          }
        }
      }
    }
    final int visibleDays = startDay <= endDay ? (endDay - startDay + 1) : 0;
    return '[GANTT_ERROR_CELLS] visibleDays=$visibleDays errors=$count';
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (visibleRange.isEmpty || layout.days.isEmpty) return;

    final int startDay = math.max(0, visibleRange.firstDay);
    final int endDay = math.min(
      layout.days.length - 1,
      visibleRange.lastDayInclusive,
    );
    if (startDay > endDay) return;

    final bgPaint = Paint()..style = PaintingStyle.fill;
    final stripePaint = Paint()
      ..color = Colors.red[300]!.withValues(alpha: 0.3)
      ..strokeWidth = 2.0;
    final borderPaint = Paint()
      ..color = Colors.red[300]!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    final warningStrokePaint = Paint()
      ..color = Colors.red[700]!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final warningDotPaint = Paint()
      ..color = Colors.red[700]!
      ..style = PaintingStyle.fill;

    for (int dayIndex = startDay; dayIndex <= endDay; dayIndex++) {
      final dayLayout = layout.days[dayIndex];
      for (final cell in dayLayout.cells) {
        if (!_isErrorCell(cell)) continue;
        if (cell.colIndex < visibleRange.firstSlot ||
            cell.colIndex > visibleRange.lastSlotInclusive) {
          continue;
        }

        final double left = cell.colIndex * geometry.technicianColumnWidth;
        final double top = dayIndex * geometry.dayRowHeight;
        final double width = geometry.technicianColumnWidth;
        final double height = geometry.dayRowHeight;
        final Rect cellRect = Rect.fromLTWH(left, top, width, height);

        final Rect outerRect = cellRect.deflate(2.0);
        if (outerRect.width <= 0.0 || outerRect.height <= 0.0) continue;

        final RRect rrect = RRect.fromRectAndRadius(
          outerRect,
          const Radius.circular(4.0),
        );

        // 1. Sfondo (opaco se la cella è puramente di errore, o trasparente se si sovrappone a un task)
        bgPaint.color = cell.type == GanttCellType.error
            ? Colors.red[50]!
            : Colors.red[50]!.withValues(alpha: 0.6);
        canvas.drawRRect(rrect, bgPaint);

        // 2. Overlay a strisce diagonali
        canvas.save();
        canvas.clipRRect(rrect);
        const double gap = 8.0;
        for (
          double x = outerRect.left - outerRect.height;
          x < outerRect.right;
          x += gap
        ) {
          canvas.drawLine(
            Offset(x, outerRect.top),
            Offset(x + outerRect.height, outerRect.bottom),
            stripePaint,
          );
        }
        canvas.restore();

        // 3. Bordo rosso
        canvas.drawRRect(rrect, borderPaint);

        // 4. Icona warning
        final double cx = outerRect.center.dx;
        final double cy = outerRect.center.dy;

        final Path triangle = Path()
          ..moveTo(cx, cy - 6.5)
          ..lineTo(cx + 7.0, cy + 5.5)
          ..lineTo(cx - 7.0, cy + 5.5)
          ..close();

        canvas.drawPath(triangle, warningStrokePaint);
        canvas.drawLine(
          Offset(cx, cy - 3.0),
          Offset(cx, cy + 1.5),
          warningStrokePaint,
        );
        canvas.drawCircle(Offset(cx, cy + 3.8), 0.9, warningDotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GanttCanvasErrorCellsPainter oldDelegate) {
    return oldDelegate.layout != layout ||
        oldDelegate.geometry != geometry ||
        oldDelegate.visibleRange != visibleRange ||
        oldDelegate.colorScheme != colorScheme;
  }
}

/// Painter adapter per il Layer 1 (Bottom: Background statico):
/// applica la trasformazione della camera e il clipping di viewport prima di delegare
/// il disegno a [GanttCanvasGridPainter], [_GanttCanvasSpecialCellsPainter],
/// [_GanttCanvasErrorCellsPainter] ed eventuale highlightTarget.
class _GanttCanvasCameraPainter extends CustomPainter {
  final GanttCanvasGridPainter gridPainter;
  final _GanttCanvasSpecialCellsPainter? specialCellsPainter;
  final _GanttCanvasErrorCellsPainter? errorCellsPainter;
  final GanttCanvasFocusTarget? highlightTarget;
  final GanttCanvasGeometry geometry;
  final ColorScheme colorScheme;
  final Rect clipRect;
  final Matrix4 camera;

  const _GanttCanvasCameraPainter({
    required this.gridPainter,
    this.specialCellsPainter,
    this.errorCellsPainter,
    this.highlightTarget,
    required this.geometry,
    required this.colorScheme,
    required this.clipRect,
    required this.camera,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.transform(camera.storage);
    canvas.clipRect(clipRect);
    gridPainter.paint(canvas, size);
    specialCellsPainter?.paint(canvas, size);
    errorCellsPainter?.paint(canvas, size);

    if (highlightTarget != null &&
        geometry.containsCell(
          dayIndex: highlightTarget!.dayIndex,
          slotIndex: highlightTarget!.slotIndex,
        )) {
      final cellRect = geometry.cellRect(
        dayIndex: highlightTarget!.dayIndex,
        slotIndex: highlightTarget!.slotIndex,
      );
      final highlightPaint = Paint()
        ..color = colorScheme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      final rrect = RRect.fromRectAndRadius(
        cellRect.deflate(1.25),
        const Radius.circular(4.0),
      );
      canvas.drawRRect(rrect, highlightPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GanttCanvasCameraPainter oldDelegate) {
    if (oldDelegate.camera != camera ||
        oldDelegate.clipRect != clipRect ||
        oldDelegate.highlightTarget != highlightTarget ||
        oldDelegate.colorScheme != colorScheme ||
        oldDelegate.geometry != geometry) {
      return true;
    }
    if (gridPainter.shouldRepaint(oldDelegate.gridPainter)) {
      return true;
    }
    if (specialCellsPainter == null &&
        oldDelegate.specialCellsPainter == null) {
      // no change
    } else if (specialCellsPainter == null ||
        oldDelegate.specialCellsPainter == null) {
      return true;
    } else if (specialCellsPainter!.shouldRepaint(
      oldDelegate.specialCellsPainter!,
    )) {
      return true;
    }
    if (errorCellsPainter == null && oldDelegate.errorCellsPainter == null) {
      return false;
    }
    if (errorCellsPainter == null || oldDelegate.errorCellsPainter == null) {
      return true;
    }
    return errorCellsPainter!.shouldRepaint(oldDelegate.errorCellsPainter!);
  }
}

/// Painter adapter per il Layer 2 (Middle: Task dinamici):
/// applica la trasformazione della camera e il clipping di viewport prima di delegare
/// il disegno ESCLUSIVAMENTE a [GanttTasksPainter].
class _GanttCanvasTasksCameraPainter extends CustomPainter {
  final GanttTasksPainter? tasksPainter;
  final Rect clipRect;
  final Matrix4 camera;

  const _GanttCanvasTasksCameraPainter({
    this.tasksPainter,
    required this.clipRect,
    required this.camera,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (tasksPainter == null) return;
    canvas.save();
    canvas.transform(camera.storage);
    canvas.clipRect(clipRect);
    tasksPainter!.paint(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GanttCanvasTasksCameraPainter oldDelegate) {
    if (oldDelegate.camera != camera || oldDelegate.clipRect != clipRect) {
      return true;
    }
    if (tasksPainter == null && oldDelegate.tasksPainter == null) {
      return false;
    }
    if (tasksPainter == null || oldDelegate.tasksPainter == null) {
      return true;
    }
    return tasksPainter!.shouldRepaint(oldDelegate.tasksPainter!);
  }
}

