import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ac_planner/models/planner_models.dart';
import 'package:ac_planner/models/scenario_model.dart';
import 'package:ac_planner/services/scenario_service.dart';
import 'package:ac_planner/state/scenario_state.dart';
import 'package:ac_planner/state/data_state.dart';
import 'package:ac_planner/state/solver_state.dart';
import 'package:ac_planner/state/app_config_state.dart';
import 'package:mockito/mockito.dart';

import 'solver_state_test.mocks.dart'; // Riusiamo MockSettingsService e MockApiService/MockBackendManager se necessario

void main() {
  late Directory tempDir;
  late ScenarioService scenarioService;
  late ScenarioState scenarioState;
  
  late DataState dataState;
  late SolverState solverState;
  late AppConfigState appConfigState;
  late MockSettingsService mockSettingsService;

  setUp(() {
    // 1. Inizializza cartella temporanea reale per i file JSON degli scenari
    tempDir = Directory.systemTemp.createTempSync('acplanner_scenarios_test');
    scenarioService = ScenarioService(testDirectory: tempDir);
    scenarioState = ScenarioState(service: scenarioService);

    // 2. Setup degli stati del workspace
    mockSettingsService = MockSettingsService();
    when(mockSettingsService.getHMax()).thenReturn(6.0);
    when(mockSettingsService.getNMax()).thenReturn(4);
    when(mockSettingsService.getVansCount()).thenReturn(4);
    when(mockSettingsService.getWeightsConfig()).thenReturn(null);
    when(mockSettingsService.getOvertimeLimit()).thenReturn(null);

    appConfigState = AppConfigState(settingsService: mockSettingsService);
    dataState = DataState();
    solverState = SolverState(
      apiService: MockApiService(),
      backendManager: MockBackendManager(),
    );
    solverState.setDependencies(appConfigState, dataState);
    solverState.forceRecalculate();
  });

  tearDown(() {
    // Cancella la cartella temporanea per non lasciare rimasugli su disco
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('ScenarioModel Serialization', () {
    test('toMap ed fromMap producono modelli semanticamente identici', () {
      final task = TaskModel(id: 'task-1', wJ: 24.0, workingDaysNeeded: 4);
      final mod = DayCapacityModifiers(tecnicoIndisponibile: 1);
      final date = DateTime(2026, 6, 1);

      final scenario = ScenarioModel(
        id: 'scen-1',
        name: 'Scenario Test',
        createdAt: DateTime(2026, 6, 1, 12, 0),
        referenceMonth: DateTime(2026, 6, 1),
        settings: {'n_max': 4, 'h_max': 6.0},
        tasks: [task],
        modifiers: {date: mod},
        saturationIndex: 0.85,
        completionRate: 0.9,
        completedTasks: 1,
        totalProjects: 1,
        vansAvailable: 3.0,
        vansTotal: 4,
        vansUtilization: 0.75,
        warningMezzi: false,
        totalNeededDays: 4,
        totalPlannedDays: 3,
      );

      final map = scenario.toMap();
      final parsed = ScenarioModel.fromMap(map);

      expect(parsed.id, scenario.id);
      expect(parsed.name, scenario.name);
      expect(parsed.createdAt, scenario.createdAt);
      expect(parsed.settings['n_max'], 4);
      expect(parsed.tasks.first.id, 'task-1');
      expect(parsed.modifiers[date]?.tecnicoIndisponibile, 1);
      expect(parsed.saturationIndex, 0.85);
      expect(parsed.completionRate, 0.9);
    });
  });

  group('ScenarioService I/O reale su File', () {
    test('Salvataggio, elenco ed eliminazione funzionano correttamente', () async {
      final scenario = ScenarioModel(
        id: 'scen-uuid',
        name: 'Scenario I/O',
        createdAt: DateTime.now(),
        referenceMonth: DateTime(2026, 6, 1),
        settings: {},
        tasks: [],
        modifiers: {},
        saturationIndex: 0.0,
        completionRate: 0.0,
        completedTasks: 0,
        totalProjects: 0,
        vansAvailable: 4.0,
        vansTotal: 4,
        vansUtilization: 1.0,
        warningMezzi: false,
        totalNeededDays: 0,
        totalPlannedDays: 0,
      );

      // 1. Salva
      final saveResult = await scenarioService.saveScenario(scenario);
      expect(saveResult, true);

      // 2. Elenca
      final list = await scenarioService.listScenarios();
      expect(list.length, 1);
      expect(list.first.name, 'Scenario I/O');

      // 3. Leggi dettagli
      final details = await scenarioService.loadScenarioDetails('scen-uuid');
      expect(details, isNotNull);
      expect(details!.id, 'scen-uuid');

      // 4. Elimina
      final deleteResult = await scenarioService.deleteScenario('scen-uuid');
      expect(deleteResult, true);

      // 5. Verifica svuotato
      final emptyList = await scenarioService.listScenarios();
      expect(emptyList.isEmpty, true);
    });
  });

  group('ScenarioState Workflow E2E', () {
    test('saveCurrentState e loadScenario aggiornano correttamente tutti i provider', () async {
      // Configura stato iniziale del workspace
      appConfigState.setNMax(8);
      appConfigState.setHMax(8.0);
      dataState.loadTasks([], [TaskModel(id: 'task-state', wJ: 32.0)]);
      dataState.updateModifier(DateTime(2026, 6, 15), CalendarTag.tecnicoIndisponibile, true);

      // 1. Salva lo scenario corrente
      final saveResult = await scenarioState.saveCurrentStateAsScenario(
        name: 'Workspace Scenario',
        data: dataState,
        solver: solverState,
        config: appConfigState,
      );
      expect(saveResult, true);
      expect(scenarioState.scenarios.length, 1);
      expect(scenarioState.scenarios.first.name, 'Workspace Scenario');
      
      final savedId = scenarioState.scenarios.first.id;

      // 2. Modifica i dati nel workspace (simulando modifiche dell'utente)
      appConfigState.setNMax(3);
      dataState.clearModifiers();
      dataState.loadTasks([], [TaskModel(id: 'task-diverso', wJ: 8.0)]);
      
      expect(appConfigState.nMax, 3);
      expect(dataState.modifiers.isEmpty, true);

      // 3. Ricarica lo scenario salvato e verifica il ripristino E2E
      final loadResult = await scenarioState.loadScenario(
        scenarioId: savedId,
        data: dataState,
        solver: solverState,
        config: appConfigState,
      );

      expect(loadResult, true);
      // Verifica i parametri ripristinati
      expect(appConfigState.nMax, 8);
      expect(appConfigState.hMax, 8.0);
      // Verifica i cantieri e le assenze ripristinati
      expect(dataState.tasks.first.id, 'task-state');
      expect(dataState.modifiers.containsKey(DateTime(2026, 6, 15)), true);
    });
  });
}
