import 'package:flutter/material.dart';
import '../models/scenario_model.dart';
import '../models/planner_models.dart';
import '../services/scenario_service.dart';
import '../services/kpi_engine.dart';
import '../core/app_logger.dart';
import '../core/failure.dart';
import '../services/excel_parser_service.dart';
import 'data_state.dart';
import 'solver_state.dart';
import 'app_config_state.dart';
import 'layout_state.dart' show ProjectDetail;
import '../core/event_bus.dart';


class ScenarioState extends ChangeNotifier {
  final ScenarioService _service;
  
  List<ScenarioModel> _scenarios = [];
  ScenarioModel? _activeScenario;
  final Set<String> _selectedScenarioIdsForComparison = {};
  bool _isLoading = false;
  Failure? _lastScenarioError;

  ScenarioState({required ScenarioService service}) : _service = service {
    init();
    // StartDateUserj/IsFixed/MaxDeviationj sono persistiti tramite ScenarioModel
    AppLogger.info('SCENARIO_STATE', 'SCENARIOSTATE_REVIEW_MARKERS_READY');
  }

  // Getters
  List<ScenarioModel> get scenarios => _scenarios;
  ScenarioModel? get activeScenario => _activeScenario;
  Set<String> get selectedScenarioIdsForComparison => _selectedScenarioIdsForComparison;
  bool get isLoading => _isLoading;
  Failure? get lastScenarioError => _lastScenarioError;

  // OWNER_CANDIDATE: ScenarioState
  // SIDE_EFFECTS: none (log only)
  // POSSIBLE_DUPLICATE_WITH: none
  void traceFlowInvocation(String flow) {
    AppLogger.info('SCENARIO_STATE', '[FLOW_TRACE] flow=$flow activeScenario=${_activeScenario?.id} scenariosCount=${_scenarios.length}');
  }

  // Centratura dei flussi asincroni per ridurre boilerplate e try/catch ripetitivi.
  Future<T> _runAsyncOperation<T>({
    required Future<T> Function() action,
    required String errorMessage,
    required T fallbackValue,
    bool resetActiveScenario = false,
    bool rethrowError = false,
  }) async {
    _isLoading = true;
    _lastScenarioError = null;
    if (resetActiveScenario) {
      _activeScenario = null;
    }
    notifyListeners();
    try {
      return await action();
    } catch (e) {
      AppLogger.error('SCENARIO_STATE', "$errorMessage: $e");
      _lastScenarioError = Failure(e is ExportException ? e.message : "$errorMessage: $e");
      if (rethrowError) {
        rethrow;
      }
      return fallbackValue;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Helper locale riusabile per la costruzione del ScenarioModel a partire dallo stato corrente.
  ScenarioModel _buildScenarioFromState({
    required String id,
    required String name,
    required DataState data,
    required SolverState solver,
    required AppConfigState config,
  }) {
    final kpi = KpiEngine.calculate(
      tasks: data.tasks,
      schedule: solver.schedule,
      config: config,
      modifiers: data.modifiers,
    );

    final settings = {
      'h_max': config.hMax,
      'n_max': config.nMax,
      'vans_count': config.vansCount,
      'time_fence': config.timeFence?.toIso8601String().split('T')[0],
      'relative_gap_limit': config.relativeGapLimit,
      'max_time_in_seconds': config.maxTimeInSeconds,
      'weights': config.weightsConfig.toJson(),
    };

    return ScenarioModel(
      id: id,
      name: name,
      createdAt: DateTime.now(),
      referenceMonth: config.referenceMonth,
      settings: settings,
      tasks: List.from(data.tasks),
      modifiers: Map.from(data.modifiers),
      schedule: solver.schedule != null ? List.from(solver.schedule!) : null,
      formattedResults: solver.formattedResults != null ? List.from(solver.formattedResults!) : null,
      backendKpis: solver.backendKpis,
      backendGanttGrid: solver.backendGanttGrid,
      saturationIndex: kpi.saturationIndex,
      completionRate: kpi.completionRate,
      completedTasks: kpi.completedTasks,
      totalProjects: kpi.totalProjects,
      vansAvailable: kpi.vansAvailable,
      vansTotal: kpi.vansTotal,
      vansUtilization: kpi.vansUtilization,
      warningMezzi: kpi.warningMezzi,
      totalNeededDays: kpi.totalNeededDays,
      totalPlannedDays: kpi.totalPlannedDays,
      tasksWithMultiBlock: kpi.tasksWithMultiBlock,
      avgBlocksPerStartedTask: kpi.avgBlocksPerStartedTask,
      targetAlignmentRate: kpi.alignmentToTargetTeamNonTerminal,
      solverDiagnostics: solver.solverDiagnostics,
    );
  }

  // OWNER_CANDIDATE: ScenarioState
  // SIDE_EFFECTS: sets _isLoading, mutates _scenarios list, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: none
  Future<void> init() async {
    await _runAsyncOperation<void>(
      action: () async {
        final allScenarios = await _service.listScenarios();
        _scenarios = allScenarios.where((s) => s.id != 'autosave_draft').toList();
        AppLogger.info('SCENARIO_STATE', "Caricati ${_scenarios.length} scenari locali.");
        AppLogger.info('SCENARIO_STATE', 'SCENARIOSTATE_SLIM_DONE removedHelpers="1 duplicated scenario builder helper, unified async try-catch decorator"');
      },
      errorMessage: "Errore durante l'inizializzazione degli scenari",
      fallbackValue: null,
    );
  }

  // OWNER_CANDIDATE: ScenarioState (orchestration), ScenarioModel (serialization)
  // SIDE_EFFECTS: calculates current KPIs via KpiEngine, builds settings map, creates new ScenarioModel, calls ScenarioService.saveScenario, sets activeScenario, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: autoSave() (identical settings map and ScenarioModel construction)
  Future<bool> saveCurrentStateAsScenario({
    required String name,
    required DataState data,
    required SolverState solver,
    required AppConfigState config,
  }) async {
    traceFlowInvocation('save');
    return await _runAsyncOperation<bool>(
      action: () async {
        final id = 'scenario_${DateTime.now().millisecondsSinceEpoch}';
        final newScenario = _buildScenarioFromState(
          id: id,
          name: name,
          data: data,
          solver: solver,
          config: config,
        );

        final success = await _service.saveScenario(newScenario);
        if (success) {
          _activeScenario = newScenario;
          final allScenarios = await _service.listScenarios();
          _scenarios = allScenarios.where((s) => s.id != 'autosave_draft').toList();
        }
        return success;
      },
      errorMessage: "Impossibile salvare lo scenario corrente",
      fallbackValue: false,
    );
  }

  // OWNER_CANDIDATE: ScenarioState (orchestration)
  // SIDE_EFFECTS: loads scenario via ScenarioService, mutates AppConfigState, mutates DataState, mutates SolverState, sets activeScenario, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: none (orchestrates state loading)
  Future<bool> loadScenario({
    required String scenarioId,
    required DataState data,
    required SolverState solver,
    required AppConfigState config,
  }) async {
    if (scenarioId == 'autosave_draft') {
      traceFlowInvocation('restore');
    } else {
      traceFlowInvocation('load');
    }
    return await _runAsyncOperation<bool>(
      action: () async {
        final scenario = await _service.loadScenarioDetails(scenarioId);
        if (scenario == null) {
          _lastScenarioError = Failure("Impossibile caricare lo scenario: record non trovato.");
          return false;
        }

        // 1. Ripristina parametri di configurazione
        config.setReferenceMonth(scenario.referenceMonth);
        config.setHMax(scenario.settings['h_max'] as double? ?? 6.0);
        config.setNMax(scenario.settings['n_max'] as int? ?? 4);
        config.setVansCount(scenario.settings['vans_count'] as int? ?? 4);
        final fenceStr = scenario.settings['time_fence'] as String?;
        config.setTimeFence(fenceStr != null ? DateTime.tryParse(fenceStr) : null);
        if (scenario.settings['weights'] != null) {
          config.updateWeights(SolverWeightsConfig.fromJson(Map<String, dynamic>.from(scenario.settings['weights'])));
        }

        // 2. Ripristina i cantieri e le assenze/straordinari
        data.loadTasks(data.headers.isNotEmpty ? data.headers : ['ID_Task', 'W_j', 'Priorita'], scenario.tasks);
        data.loadModifiers(scenario.modifiers);

        // 3. Ripristina i risultati del solver
        solver.loadResults(
          schedule: scenario.schedule,
          formattedResults: scenario.formattedResults,
          solverDiagnostics: scenario.solverDiagnostics,
          backendKpis: scenario.backendKpis,
          backendGanttGrid: scenario.backendGanttGrid,
        );

        // Forza il ricalcolo dei KPI e della griglia Gantt sul backend basandosi sul piano caricato
        await solver.recomputeKPIsFromServer();

        _activeScenario = scenario;
        AppLogger.info('SCENARIO_STATE', "Scenario $scenarioId caricato con successo nel workspace e KPI ricalcolati dal backend.");
        return true;
      },
      errorMessage: "Errore durante il caricamento dello scenario $scenarioId",
      fallbackValue: false,
    );
  }

  // OWNER_CANDIDATE: ScenarioState / ScenarioService
  // SIDE_EFFECTS: loads source scenario, generates new ID and ScenarioModel, calls ScenarioService.saveScenario, refreshes scenario list, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: ScenarioService (could support deep copying natively)
  Future<bool> duplicateScenario({
    required String sourceScenarioId,
    required String newName,
  }) async {
    traceFlowInvocation('duplicate');
    return await _runAsyncOperation<bool>(
      action: () async {
        final sourceScenario = await _service.loadScenarioDetails(sourceScenarioId);
        if (sourceScenario == null) {
          _lastScenarioError = Failure("Scenario sorgente non trovato.");
          return false;
        }

        final newId = 'scenario_${DateTime.now().millisecondsSinceEpoch}';

        // Sanity checks: id diverso, nome diverso
        assert(newId != sourceScenarioId, "Sanity check: target ID must be different from source ID");
        assert(newName != sourceScenario.name, "Sanity check: target name must be different from source name");

        final newSettings = Map<String, dynamic>.from(sourceScenario.settings);
        newSettings['derivedFromScenarioId'] = sourceScenarioId;
        newSettings['isTuningVariant'] = true;

        final duplicatedScenario = ScenarioModel(
          id: newId,
          name: newName,
          createdAt: DateTime.now(),
          referenceMonth: sourceScenario.referenceMonth,
          settings: newSettings,
          tasks: List.from(sourceScenario.tasks),
          modifiers: Map.from(sourceScenario.modifiers),
          schedule: sourceScenario.schedule != null ? List.from(sourceScenario.schedule!) : null,
          formattedResults: sourceScenario.formattedResults != null ? List.from(sourceScenario.formattedResults!) : null,
          backendKpis: sourceScenario.backendKpis,
          backendGanttGrid: sourceScenario.backendGanttGrid,
          saturationIndex: sourceScenario.saturationIndex,
          completionRate: sourceScenario.completionRate,
          completedTasks: sourceScenario.completedTasks,
          totalProjects: sourceScenario.totalProjects,
          vansAvailable: sourceScenario.vansAvailable,
          vansTotal: sourceScenario.vansTotal,
          vansUtilization: sourceScenario.vansUtilization,
          warningMezzi: sourceScenario.warningMezzi,
          totalNeededDays: sourceScenario.totalNeededDays,
          totalPlannedDays: sourceScenario.totalPlannedDays,
          tasksWithMultiBlock: sourceScenario.tasksWithMultiBlock,
          avgBlocksPerStartedTask: sourceScenario.avgBlocksPerStartedTask,
          targetAlignmentRate: sourceScenario.targetAlignmentRate,
          solverDiagnostics: sourceScenario.solverDiagnostics,
        );

        // Sanity check planner/config identici all'origine subito dopo la duplicazione
        assert(duplicatedScenario.referenceMonth == sourceScenario.referenceMonth);
        assert(duplicatedScenario.saturationIndex == sourceScenario.saturationIndex);
        assert(duplicatedScenario.completionRate == sourceScenario.completionRate);
        assert(duplicatedScenario.completedTasks == sourceScenario.completedTasks);
        assert(duplicatedScenario.totalProjects == sourceScenario.totalProjects);
        assert(duplicatedScenario.vansAvailable == sourceScenario.vansAvailable);
        assert(duplicatedScenario.vansTotal == sourceScenario.vansTotal);
        assert(duplicatedScenario.vansUtilization == sourceScenario.vansUtilization);
        assert(duplicatedScenario.warningMezzi == sourceScenario.warningMezzi);
        assert(duplicatedScenario.totalNeededDays == sourceScenario.totalNeededDays);
        assert(duplicatedScenario.totalPlannedDays == sourceScenario.totalPlannedDays);
        assert(duplicatedScenario.tasks.length == sourceScenario.tasks.length);
        assert(duplicatedScenario.modifiers.length == sourceScenario.modifiers.length);
        assert(duplicatedScenario.settings['h_max'] == sourceScenario.settings['h_max']);
        assert(duplicatedScenario.settings['n_max'] == sourceScenario.settings['n_max']);
        assert(duplicatedScenario.settings['vans_count'] == sourceScenario.settings['vans_count']);

        final success = await _service.saveScenario(duplicatedScenario);
        if (success) {
          final allScenarios = await _service.listScenarios();
          _scenarios = allScenarios.where((s) => s.id != 'autosave_draft').toList();
          AppLogger.info('SCENARIO_STATE', 'SCENARIO_DUPLICATED source=$sourceScenarioId target=$newId');
        }
        return success;
      },
      errorMessage: "Errore durante la duplicazione dello scenario",
      fallbackValue: false,
    );
  }

  // OWNER_CANDIDATE: ScenarioState
  // SIDE_EFFECTS: deletes scenario via ScenarioService, clears activeScenario, updates comparison selection, refreshes scenario list, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: none
  Future<bool> deleteScenario(String scenarioId) async {
    return await _runAsyncOperation<bool>(
      action: () async {
        final success = await _service.deleteScenario(scenarioId);
        if (success) {
          if (_activeScenario?.id == scenarioId) {
            _activeScenario = null;
          }
          _selectedScenarioIdsForComparison.remove(scenarioId);
          final allScenarios = await _service.listScenarios();
          _scenarios = allScenarios.where((s) => s.id != 'autosave_draft').toList();
        }
        return success;
      },
      errorMessage: "Errore durante l'eliminazione dello scenario $scenarioId",
      fallbackValue: false,
    );
  }

  // OWNER_CANDIDATE: ScenarioState
  // SIDE_EFFECTS: mutates _selectedScenarioIdsForComparison set, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: none
  void toggleComparisonSelected(String scenarioId) {
    if (_selectedScenarioIdsForComparison.contains(scenarioId)) {
      _selectedScenarioIdsForComparison.remove(scenarioId);
    } else {
      if (_selectedScenarioIdsForComparison.length < 3) {
        _selectedScenarioIdsForComparison.add(scenarioId);
      }
    }
    notifyListeners();
  }

  // OWNER_CANDIDATE: ScenarioState
  // SIDE_EFFECTS: clears _selectedScenarioIdsForComparison set, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: none
  void clearComparisonSelection() {
    _selectedScenarioIdsForComparison.clear();
    notifyListeners();
  }

  // OWNER_CANDIDATE: ScenarioState
  // SIDE_EFFECTS: sets _activeScenario = null, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: none
  void clearActiveScenario() {
    _activeScenario = null;
    notifyListeners();
  }

  // OWNER_CANDIDATE: ScenarioState (orchestration)
  // SIDE_EFFECTS: deletes 'autosave_draft' via ScenarioService, resets AppConfigState/DataState/SolverState, clears activeScenario, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: individual state resets
  Future<void> resetWorkspace({
    required DataState data,
    required SolverState solver,
    required AppConfigState config,
  }) async {
    await _runAsyncOperation<void>(
      resetActiveScenario: true,
      action: () async {
        await _service.deleteScenario('autosave_draft');
        config.setHMax(6.0);
        config.setNMax(4);
        config.setVansCount(4);
        config.setTimeFence(null);
        config.updateWeights(SolverWeightsConfig.defaultConfig());
        
        data.clearAll();
        solver.clearAll();
        AppLogger.info('SCENARIO_STATE', "Workspace resettato e autosave eliminata con successo.");
      },
      errorMessage: "Errore durante il reset del workspace",
      fallbackValue: null,
    );
  }

  // OWNER_CANDIDATE: ScenarioState
  // SIDE_EFFECTS: calls ScenarioService.scenarioExists
  // POSSIBLE_DUPLICATE_WITH: none
  Future<bool> hasAutoSaveDraft() async {
    return await _service.scenarioExists('autosave_draft');
  }

  // OWNER_CANDIDATE: ExcelParserService
  // SIDE_EFFECTS: builds exportable payload via ExcelParserService, triggers export methods, mutates lastScenarioError, triggers notifyListeners()
  // POSSIBLE_DUPLICATE_WITH: ExcelParserService or dedicated export class
  Future<List<String>> exportData({
    required String format,
    required String targetPath,
    required List<TaskModel> tasks,
    required List<ScheduleEntry>? schedule,
    required Map<DateTime, DayCapacityModifiers> modifiers,
    required double saturationPercentage,
    required double completionPercentage,
    required int completedProjectsCount,
    required int totalProjectsCount,
    required int totalNeededDays,
    required int totalPlannedDays,
    required List<ProjectDetail> projects,
    required int nMax,
  }) async {
    return await _runAsyncOperation<List<String>>(
      action: () async {
        final payload = ExcelParserService.buildExportablePayload(
          tasks: tasks,
          schedule: schedule,
          saturationPercentage: saturationPercentage,
          completionPercentage: completionPercentage,
          completedProjectsCount: completedProjectsCount,
          totalProjectsCount: totalProjectsCount,
          totalNeededDays: totalNeededDays,
          totalPlannedDays: totalPlannedDays,
          projects: projects,
          modifiers: modifiers,
          nMax: nMax,
        );

        if (format == 'xlsx') {
          final resultPath = ExcelParserService.exportToXLSX(payload, targetPath);
          return [resultPath];
        } else {
          final resultPaths = ExcelParserService.exportToCSV(payload, targetPath);
          return resultPaths;
        }
      },
      errorMessage: "Errore durante l'esportazione",
      fallbackValue: [],
      rethrowError: true,
    );
  }

  // OWNER_CANDIDATE: ScenarioState (orchestration)
  // SIDE_EFFECTS: calculates current KPIs via KpiEngine, builds settings map, creates auto-save ScenarioModel, calls ScenarioService.saveScenario
  // POSSIBLE_DUPLICATE_WITH: saveCurrentStateAsScenario() (almost identical settings serialization and ScenarioModel mapping)
  Future<void> autoSave({
    required DataState data,
    required SolverState solver,
    required AppConfigState config,
  }) async {
    try {
      if (!data.isDataLoaded) return;
      traceFlowInvocation('autosave');
      
      final autoSaveScenario = _buildScenarioFromState(
        id: 'autosave_draft',
        name: 'Autosave Draft',
        data: data,
        solver: solver,
        config: config,
      );

      await _service.saveScenario(autoSaveScenario);
      AppLogger.info('SCENARIO_STATE', "Autosave salvato con successo.");
    } catch (e) {
      AppLogger.error('SCENARIO_STATE', "Errore durante l'autosave: $e");
    }
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    AppEventBus().fire(ScenarioUpdatedEvent(this));
  }
}

