// ignore_for_file: avoid_print

import 'dart:async';
import 'event_bus.dart';
import 'app_logger.dart';
import '../state/app_config_state.dart';
import '../state/data_state.dart';
import '../state/solver_state.dart';
import '../state/layout_state.dart';
import '../state/scenario_state.dart';

class AppEventManager {
  final AppConfigState config;
  final DataState data;
  final SolverState solver;
  final LayoutState layout;
  final ScenarioState scenario;

  StreamSubscription? _configSub;
  StreamSubscription? _dataSub;
  StreamSubscription? _solverSub;
  StreamSubscription? _optStartSub;
  StreamSubscription? _scenarioSub;

  AppEventManager({
    required this.config,
    required this.data,
    required this.solver,
    required this.layout,
    required this.scenario,
  });

  void initialize() {
    // Inietta i riferimenti iniziali
    solver.setDependencies(config, data);
    layout.setDependencies(solver, data, config);

    // Esegui il ricalcolo e l'allineamento iniziale all'avvio
    solver.forceRecalculate();
    layout.handleSolverUpdated(solver);

    // Ascolta gli eventi di sistema per gestire le reazioni esplicite con tracciamento completo
    _configSub = AppEventBus().on<AppConfigUpdatedEvent>().listen((event) {
      AppLogger.trace(
        'EVENT',
        'AppConfigUpdatedEvent ricevuto. Propago a SolverState (ricalcolo KPI) e LayoutState (ricalcolo layout)...',
      );
      solver.handleConfigUpdated(event.config);
      layout.handleConfigUpdated(event.config);
    });

    _dataSub = AppEventBus().on<DataStateUpdatedEvent>().listen((event) {
      AppLogger.trace(
        'EVENT',
        'DataStateUpdatedEvent ricevuto. Propago a SolverState (ricalcolo KPI) e LayoutState (ricalcolo layout)...',
      );
      solver.handleDataUpdated(event.data);
      layout.handleDataUpdated(event.data);
    });

    _solverSub = AppEventBus().on<SolverResultsUpdatedEvent>().listen((event) {
      AppLogger.trace(
        'EVENT',
        'SolverResultsUpdatedEvent ricevuto. Propago a LayoutState (aggiornamento grafico del Gantt)...',
      );
      layout.handleSolverUpdated(event.solver);
    });

    _optStartSub = AppEventBus().on<OptimizationStartedEvent>().listen((event) {
      AppLogger.trace(
        'EVENT',
        'OptimizationStartedEvent intercettato - Solver in esecuzione. Disabilitazione temporanea input...',
      );
    });

    _scenarioSub = AppEventBus().on<ScenarioUpdatedEvent>().listen((event) {
      AppLogger.trace(
        'EVENT',
        'ScenarioUpdatedEvent intercettato - Scenario caricato o resettato.',
      );
    });
  }

  void dispose() {
    _configSub?.cancel();
    _dataSub?.cancel();
    _solverSub?.cancel();
    _optStartSub?.cancel();
    _scenarioSub?.cancel();
  }
}
