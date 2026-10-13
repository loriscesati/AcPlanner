import 'package:flutter/material.dart';
import '../widgets/gantt/gantt_layout_engine.dart';
import 'solver_state.dart';
import 'data_state.dart';
import 'app_config_state.dart';

enum GanttCalendarViewMode {
  none,
  saturation,
  vans,
}

class LayoutState extends ChangeNotifier {
  GanttLayoutResult? _ganttLayoutResult;
  int _lastFingerprint = 0;
  bool _showKpis = true;
  GanttCalendarViewMode _calendarViewMode = GanttCalendarViewMode.none;

  GanttCalendarViewMode get calendarViewMode => _calendarViewMode;

  void setCalendarViewMode(GanttCalendarViewMode mode) {
    if (_calendarViewMode == mode) {
      _calendarViewMode = GanttCalendarViewMode.none;
    } else {
      _calendarViewMode = mode;
    }
    notifyListeners();
  }

  // Getters
  GanttLayoutResult? get ganttLayout => _ganttLayoutResult;
  bool get showKpis => _showKpis;

  void toggleKpis() {
    _showKpis = !_showKpis;
    notifyListeners();
  }

  /// Canonical layout refresh method
  void refreshLayout({
    required SolverState solver,
    required DataState data,
    required AppConfigState config,
  }) {
    _refreshLayout(solver, data, config);
  }

  // Deprecated handlers forwarding to canonical refreshLayout
  void handleConfigUpdated(AppConfigState config, SolverState solver, DataState data) =>
      refreshLayout(solver: solver, data: data, config: config);

  void handleDataUpdated(DataState data, SolverState solver, AppConfigState config) =>
      refreshLayout(solver: solver, data: data, config: config);

  void handleSolverUpdated(SolverState solver, DataState data, AppConfigState config) =>
      refreshLayout(solver: solver, data: data, config: config);

  void _refreshLayout(SolverState solver, DataState data, AppConfigState config) {
    final formattedResults = solver.formattedResults;
    if (formattedResults == null || formattedResults.isEmpty) {
      if (_ganttLayoutResult != null) {
        _ganttLayoutResult = null;
        _lastFingerprint = 0;
        notifyListeners();
      }
      return;
    }

    int scheduleHash = 0;
    if (solver.schedule != null) {
      for (var entry in solver.schedule!) {
        scheduleHash = Object.hash(scheduleHash, entry.date, entry.taskId, entry.hours);
      }
    }

    final fingerprint = Object.hash(
      formattedResults.length,
      scheduleHash,
      data.modifiers.length,
      config.nMax,
    );
                        
    if (fingerprint == _lastFingerprint && _ganttLayoutResult != null) return;
    _lastFingerprint = fingerprint;

    if (solver.backendGanttGrid != null) {
      _ganttLayoutResult = GanttLayoutEngine.parseGrid(solver.backendGanttGrid!);
    } else {
      final inputModel = _prepareInputModel(formattedResults, data, config.nMax);
      _ganttLayoutResult = GanttLayoutEngine().compute(inputModel);
    }
    notifyListeners();
  }

  GanttInputModel _prepareInputModel(List<Map<String, dynamic>> formattedResults, DataState data, int nMax) {
    final absencesByDay = GanttLayoutEngine.buildAbsencesMap(data.modifiers, nMax);
    return GanttInputModel(
      formattedResults: formattedResults,
      nMax: nMax,
      absencesByDay: absencesByDay,
    );
  }
}
