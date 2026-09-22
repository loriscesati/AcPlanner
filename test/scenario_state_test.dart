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

import 'package:ac_planner/core/failure.dart';
import 'package:ac_planner/services/api_service.dart';

import 'solver_state_test.mocks.dart'; // Riusiamo MockSettingsService se necessario

class FakeApiService extends Fake implements ApiService {
  @override
  Future<Result<Map<String, dynamic>>> getSolverSettingsRegistry() async => Result.success({});
  @override
  Future<Result<List<Map<String, dynamic>>>> getSolverSettingsMetadata() async => Result.success([]);
  @override
  Future<Result<Map<String, dynamic>>> recomputePlanning({
    required List<Map<String, dynamic>>? tasks,
    required Map<String, dynamic>? globalSettings,
    required List<Map<String, dynamic>>? capacityModifiers,
    required String? startDate,
    required List<Map<String, dynamic>>? schedule,
  }) async => Result.success({});
}

class FailingSaveScenarioService extends ScenarioService {
  FailingSaveScenarioService({super.testDirectory});

  @override
  Future<bool> saveScenario(ScenarioModel scenario) async {
    return false;
  }
}

void main() {
  late Directory tempDir;
  late ScenarioService scenarioService;
  late ScenarioState scenarioState;
  
  late DataState dataState;
  late SolverState solverState;
  late AppConfigState appConfigState;
  late MockSettingsService mockSettingsService;
  late FakeApiService fakeApiService;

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

    fakeApiService = FakeApiService();

    appConfigState = AppConfigState(
      settingsService: mockSettingsService,
      apiService: fakeApiService,
    );
    dataState = DataState();
    solverState = SolverState(
      apiService: fakeApiService,
    );
    solverState.forceRecalculate(appConfigState, dataState);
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

    test('Salvataggio write-temp-then-rename gestisce risalvataggio e file .tmp residui', () async {
      final scenario = ScenarioModel(
        id: 'scen-atomic',
        name: 'Atomic Scenario',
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

      // 1. Primo salvataggio
      expect(await scenarioService.saveScenario(scenario), true);

      // 2. Simula crash creando file .tmp manuali
      final orphanTmp = File('${tempDir.path}/scen-atomic.json.tmp');
      await orphanTmp.writeAsString('corrupted tmp content');
      final randomTmp = File('${tempDir.path}/random.tmp');
      await randomTmp.writeAsString('random tmp');

      // 3. listScenarios ignora tutti i file .tmp
      final listAfterCrash = await scenarioService.listScenarios();
      expect(listAfterCrash.length, 1);
      expect(listAfterCrash.first.id, 'scen-atomic');

      // 4. Ri-salvataggio sovrascrive atomicamente ripulendo/aggiornando lo scenario
      final updatedScenario = ScenarioModel(
        id: 'scen-atomic',
        name: 'Atomic Scenario Updated',
        createdAt: scenario.createdAt,
        referenceMonth: scenario.referenceMonth,
        settings: {},
        tasks: [],
        modifiers: {},
        saturationIndex: 0.5,
        completionRate: 0.5,
        completedTasks: 1,
        totalProjects: 1,
        vansAvailable: 4.0,
        vansTotal: 4,
        vansUtilization: 1.0,
        warningMezzi: false,
        totalNeededDays: 1,
        totalPlannedDays: 1,
      );
      expect(await scenarioService.saveScenario(updatedScenario), true);

      // 5. Verifica che il file salvato contenga il nuovo nome e sia integro
      final loaded = await scenarioService.loadScenarioDetails('scen-atomic');
      expect(loaded?.name, 'Atomic Scenario Updated');
      expect(loaded?.saturationIndex, 0.5);

      // 6. Il file .tmp temporaneo è stato rinominato/sostituito con successo
      expect(orphanTmp.existsSync(), false);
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

    test('resetWorkspace su scenario dirty salva prima di azzerare la RAM', () async {
      // 1. Prepara scenario iniziale
      appConfigState.setNMax(6);
      dataState.loadTasks([], [TaskModel(id: 'task-clean', wJ: 16.0)]);
      await scenarioState.saveCurrentStateAsScenario(
        name: 'Dirty Reset Test',
        data: dataState,
        solver: solverState,
        config: appConfigState,
      );
      final activeId = scenarioState.activeScenario!.id;

      // 2. Modifica dati (rende lo scenario dirty)
      dataState.loadTasks([], [
        TaskModel(id: 'task-clean', wJ: 16.0),
        TaskModel(id: 'task-dirty-addition', wJ: 8.0),
      ]);
      expect(scenarioState.isScenarioDirty(data: dataState, solver: solverState, config: appConfigState), true);

      // 3. Esegui resetWorkspace: deve salvare le modifiche prima di azzerare
      final resetSuccess = await scenarioState.resetWorkspace(
        data: dataState,
        solver: solverState,
        config: appConfigState,
      );
      expect(resetSuccess, true);

      // 4. Verifica che la RAM sia azzerata
      expect(dataState.tasks.isEmpty, true);
      expect(scenarioState.activeScenario, isNull);

      // 5. Verifica che su disco il file dello scenario contenga i dati modificati salvati prima del reset
      final reloaded = await scenarioService.loadScenarioDetails(activeId);
      expect(reloaded, isNotNull);
      expect(reloaded!.tasks.length, 2);
      expect(reloaded.tasks.any((t) => t.id == 'task-dirty-addition'), true);
    });

    test('resetWorkspace con salvataggio fallito abortisce e preserva la RAM', () async {
      // Usiamo un fake service con saveScenario fallimentare
      final failingService = FailingSaveScenarioService(testDirectory: tempDir);
      final stateWithFailure = ScenarioState(service: failingService);

      appConfigState.setNMax(5);
      dataState.loadTasks([], [TaskModel(id: 'task-preserved', wJ: 20.0)]);

      // Creiamo scenario attivo iniziale usando scenarioService normale
      await scenarioService.saveScenario(ScenarioModel(
        id: 'scen-fail-test',
        name: 'Fail Scenario',
        createdAt: DateTime.now(),
        referenceMonth: DateTime(2026, 6, 1),
        settings: {'n_max': 5, 'h_max': 6.0},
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
      ));

      await stateWithFailure.loadScenario(
        scenarioId: 'scen-fail-test',
        data: dataState,
        solver: solverState,
        config: appConfigState,
      );

      // Modifica per renderlo dirty
      dataState.loadTasks([], [TaskModel(id: 'task-preserved', wJ: 24.0)]);
      expect(stateWithFailure.isScenarioDirty(data: dataState, solver: solverState, config: appConfigState), true);

      // Tentativo di reset: il salvataggio fallirà
      final resetSuccess = await stateWithFailure.resetWorkspace(
        data: dataState,
        solver: solverState,
        config: appConfigState,
      );

      // Reset deve essere abortito
      expect(resetSuccess, false);
      expect(stateWithFailure.lastScenarioError, isNotNull);

      // RAM deve essere PRESERVATA
      expect(dataState.tasks.isNotEmpty, true);
      expect(dataState.tasks.first.id, 'task-preserved');
      expect(dataState.tasks.first.wJ, 24.0);
      expect(stateWithFailure.activeScenario?.id, 'scen-fail-test');
    });
  });
}
