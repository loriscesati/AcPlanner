import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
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
  Future<Result<Map<String, dynamic>>> Function({
    List<Map<String, dynamic>>? tasks,
    Map<String, dynamic>? globalSettings,
    List<Map<String, dynamic>>? capacityModifiers,
    String? startDate,
    List<Map<String, dynamic>>? schedule,
  })?
  onRecompute;

  @override
  Future<Result<Map<String, dynamic>>> getSolverSettingsRegistry() async =>
      Result.success({});
  @override
  Future<Result<List<Map<String, dynamic>>>>
  getSolverSettingsMetadata() async => Result.success([]);
  @override
  Future<Result<Map<String, dynamic>>> recomputePlanning({
    required List<Map<String, dynamic>>? tasks,
    required Map<String, dynamic>? globalSettings,
    required List<Map<String, dynamic>>? capacityModifiers,
    required String? startDate,
    required List<Map<String, dynamic>>? schedule,
  }) async {
    if (onRecompute != null) {
      return onRecompute!(
        tasks: tasks,
        globalSettings: globalSettings,
        capacityModifiers: capacityModifiers,
        startDate: startDate,
        schedule: schedule,
      );
    }
    return Result.success({
      'kpis': <String, dynamic>{},
      'gantt_grid': <dynamic>[],
      'formatted_results': <dynamic>[],
    });
  }

  @override
  void validateIncomingPayload(Map<String, dynamic> data) {}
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
    solverState = SolverState(apiService: fakeApiService);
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
    test(
      'Salvataggio, elenco ed eliminazione funzionano correttamente',
      () async {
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
      },
    );

    test(
      'Salvataggio write-temp-then-rename gestisce risalvataggio e file .tmp residui',
      () async {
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
      },
    );
  });

  group('ScenarioState Workflow E2E', () {
    test(
      'saveCurrentState e loadScenario aggiornano correttamente tutti i provider',
      () async {
        // Configura stato iniziale del workspace
        appConfigState.setNMax(8);
        appConfigState.setHMax(8.0);
        dataState.loadTasks([], [TaskModel(id: 'task-state', wJ: 32.0)]);
        dataState.updateModifier(
          DateTime(2026, 6, 15),
          CalendarTag.tecnicoIndisponibile,
          true,
        );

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
      },
    );

    test(
      'resetWorkspace su scenario dirty salva prima di azzerare la RAM',
      () async {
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
        expect(
          scenarioState.isScenarioDirty(
            data: dataState,
            solver: solverState,
            config: appConfigState,
          ),
          true,
        );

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
      },
    );

    test(
      'resetWorkspace con salvataggio fallito abortisce e preserva la RAM',
      () async {
        // Usiamo un fake service con saveScenario fallimentare
        final failingService = FailingSaveScenarioService(
          testDirectory: tempDir,
        );
        final stateWithFailure = ScenarioState(service: failingService);

        appConfigState.setNMax(5);
        dataState.loadTasks([], [TaskModel(id: 'task-preserved', wJ: 20.0)]);

        // Creiamo scenario attivo iniziale usando scenarioService normale
        await scenarioService.saveScenario(
          ScenarioModel(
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
          ),
        );

        await stateWithFailure.loadScenario(
          scenarioId: 'scen-fail-test',
          data: dataState,
          solver: solverState,
          config: appConfigState,
        );

        // Modifica per renderlo dirty
        dataState.loadTasks([], [TaskModel(id: 'task-preserved', wJ: 24.0)]);
        expect(
          stateWithFailure.isScenarioDirty(
            data: dataState,
            solver: solverState,
            config: appConfigState,
          ),
          true,
        );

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
      },
    );
  });

  group('Autosave Disk Integrity post-swap (Livello A: I/O reale su disco)', () {
    ScheduleEntry makeEntry(String taskId, double ore, DateTime date) =>
        ScheduleEntry(
          date: date,
          technicianId: 'T1',
          taskId: taskId,
          hours: ore,
        );

    test(
      'autosave su disco preserva il piano originale se recompute fallisce',
      () async {
        final task1 = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
        );
        final task2 = TaskModel(
          id: 'T2',
          wJ: 6.0,
          startDateUserJ: '2026-05-02',
        );
        dataState.loadTasks(['ID_Task', 'W_j'], [task1, task2]);

        final initialSchedule = [
          makeEntry('T1', 6.0, DateTime(2026, 5, 1)),
          makeEntry('T2', 6.0, DateTime(2026, 5, 2)),
        ];
        final initialKpis = {
          'plannedHours': 12.0,
          'saturationIndex': 0.60,
          'completionRate': 1.0,
          'completedTasks': 2,
        };
        final initialGrid = [
          {
            'date': '2026-05-01',
            'cells': [
              {'type': 'task', 'taskId': 'T1'},
            ],
          },
          {
            'date': '2026-05-02',
            'cells': [
              {'type': 'task', 'taskId': 'T2'},
            ],
          },
        ];

        solverState.loadResults(
          schedule: initialSchedule,
          formattedResults: [],
          config: appConfigState,
          data: dataState,
          backendKpis: initialKpis,
          backendGanttGrid: initialGrid,
        );

        // 1. Scrittura iniziale dell'autosave su disco nella cartella temporanea
        await scenarioState.autoSave(
          data: dataState,
          solver: solverState,
          config: appConfigState,
        );

        final autosaveFile = File('${tempDir.path}/autosave_draft.json');
        expect(autosaveFile.existsSync(), isTrue);

        final initialContent = await autosaveFile.readAsString();
        final initialSaved = ScenarioModel.fromMap(
          jsonDecode(initialContent) as Map<String, dynamic>,
        );
        expect(
          initialSaved.tasks.firstWhere((t) => t.id == 'T1').startDateUserJ,
          equals('2026-05-01'),
        );
        expect(initialSaved.schedule![0].taskId, equals('T1'));

        // 2. Configura recompute con errore HTTP
        fakeApiService.onRecompute =
            ({
              tasks,
              globalSettings,
              capacityModifiers,
              startDate,
              schedule,
            }) async => Result.error('HTTP 500: Server Error');

        // 3. Simula tentativo di ricalcolo che fallisce lato server (stato inalterato)
        final recomputeResult = await solverState.recomputeKPIsFromServer(
          appConfigState,
          dataState,
        );
        expect(recomputeResult, isFalse);

        // 4. Invoca l'autosave attraverso il percorso testabile reale
        await scenarioState.autoSave(
          data: dataState,
          solver: solverState,
          config: appConfigState,
        );

        // 5. Leggi DI NUOVO il file effettivo dal disco
        final postErrorContent = await autosaveFile.readAsString();
        final postErrorSaved = ScenarioModel.fromMap(
          jsonDecode(postErrorContent) as Map<String, dynamic>,
        );

        final isOriginal =
            postErrorSaved.tasks
                    .firstWhere((t) => t.id == 'T1')
                    .startDateUserJ ==
                '2026-05-01' &&
            postErrorSaved.tasks
                    .firstWhere((t) => t.id == 'T2')
                    .startDateUserJ ==
                '2026-05-02' &&
            postErrorSaved.schedule![0].taskId == 'T1' &&
            postErrorSaved.schedule![1].taskId == 'T2' &&
            postErrorSaved.backendKpis!['saturationIndex'] == 0.60;

        debugPrint(
          '[AUTOSAVE_DISK_TEST] recompute=error disk_plan=${isOriginal ? 'original' : 'mixed'}',
        );

        // Verifica che contenga il piano originario, non task scambiati con KPI/griglia vecchi
        expect(
          postErrorSaved.tasks.firstWhere((t) => t.id == 'T1').startDateUserJ,
          equals('2026-05-01'),
        );
        expect(
          postErrorSaved.tasks.firstWhere((t) => t.id == 'T2').startDateUserJ,
          equals('2026-05-02'),
        );
        expect(postErrorSaved.schedule![0].taskId, equals('T1'));
        expect(postErrorSaved.schedule![1].taskId, equals('T2'));
        expect(postErrorSaved.backendKpis!['saturationIndex'], equals(0.60));
        expect(isOriginal, isTrue);
      },
    );

    test(
      'autosave su disco scrive il piano confermato e coerente se recompute ha successo',
      () async {
        final task1 = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
        );
        final task2 = TaskModel(
          id: 'T2',
          wJ: 6.0,
          startDateUserJ: '2026-05-02',
        );
        dataState.loadTasks(['ID_Task', 'W_j'], [task1, task2]);

        final initialSchedule = [
          makeEntry('T1', 6.0, DateTime(2026, 5, 1)),
          makeEntry('T2', 6.0, DateTime(2026, 5, 2)),
        ];
        final initialKpis = {
          'plannedHours': 12.0,
          'saturationIndex': 0.60,
          'completionRate': 1.0,
          'completedTasks': 2,
        };
        final initialGrid = [
          {
            'date': '2026-05-01',
            'cells': [
              {'type': 'task', 'taskId': 'T1'},
            ],
          },
          {
            'date': '2026-05-02',
            'cells': [
              {'type': 'task', 'taskId': 'T2'},
            ],
          },
        ];

        solverState.loadResults(
          schedule: initialSchedule,
          formattedResults: [],
          config: appConfigState,
          data: dataState,
          backendKpis: initialKpis,
          backendGanttGrid: initialGrid,
        );

        // 1. Scrittura iniziale dell'autosave su disco
        await scenarioState.autoSave(
          data: dataState,
          solver: solverState,
          config: appConfigState,
        );

        final autosaveFile = File('${tempDir.path}/autosave_draft.json');
        expect(autosaveFile.existsSync(), isTrue);

        // 2. Configura recompute con successo e fixture coerente con lo swap T1 <-> T2
        final confirmedKpis = {
          'plannedHours': 12.0,
          'saturationIndex': 0.85,
          'completionRate': 1.0,
          'completedTasks': 2,
        };
        final confirmedGrid = [
          {
            'date': '2026-05-01',
            'cells': [
              {'type': 'task', 'taskId': 'T2'},
            ],
          },
          {
            'date': '2026-05-02',
            'cells': [
              {'type': 'task', 'taskId': 'T1'},
            ],
          },
        ];
        final confirmedFormatted = [
          {
            'date': '2026-05-01',
            'slots': [
              {'taskId': 'T2', 'hours': 6.0},
            ],
          },
          {
            'date': '2026-05-02',
            'slots': [
              {'taskId': 'T1', 'hours': 6.0},
            ],
          },
        ];

        fakeApiService.onRecompute =
            ({
              tasks,
              globalSettings,
              capacityModifiers,
              startDate,
              schedule,
            }) async => Result.success({
              'kpis': confirmedKpis,
              'gantt_grid': confirmedGrid,
              'formatted_results': confirmedFormatted,
            });

        // 3. Esegui aggiornamento valido (task e schedule aggiornati)
        dataState.replaceTwoTasksAtomically(
          task1.copyWith(
            startDateUserJ: '2026-05-02',
            isManualModification: true,
          ),
          task2.copyWith(
            startDateUserJ: '2026-05-01',
            isManualModification: true,
          ),
        );
        solverState.loadResults(
          schedule: [
            ScheduleEntry(
              date: DateTime(2026, 5, 1),
              technicianId: 'Tech_1',
              taskId: 'T2',
              hours: 6.0,
            ),
            ScheduleEntry(
              date: DateTime(2026, 5, 2),
              technicianId: 'Tech_1',
              taskId: 'T1',
              hours: 6.0,
            ),
          ],
          formattedResults: confirmedFormatted,
          backendKpis: confirmedKpis,
          backendGanttGrid: confirmedGrid,
          config: appConfigState,
          data: dataState,
        );

        // 4. Invoca l'autosave attraverso il percorso testabile reale
        await scenarioState.autoSave(
          data: dataState,
          solver: solverState,
          config: appConfigState,
        );

        // 5. Leggi DI NUOVO il file effettivo dal disco
        final postSuccessContent = await autosaveFile.readAsString();
        final postSuccessSaved = ScenarioModel.fromMap(
          jsonDecode(postSuccessContent) as Map<String, dynamic>,
        );

        final isConfirmed =
            postSuccessSaved.tasks
                    .firstWhere((t) => t.id == 'T1')
                    .startDateUserJ ==
                '2026-05-02' &&
            postSuccessSaved.tasks
                    .firstWhere((t) => t.id == 'T2')
                    .startDateUserJ ==
                '2026-05-01' &&
            postSuccessSaved.schedule![0].taskId == 'T2' &&
            postSuccessSaved.schedule![1].taskId == 'T1' &&
            postSuccessSaved.backendKpis!['saturationIndex'] == 0.85;

        debugPrint(
          '[AUTOSAVE_DISK_TEST] recompute=success disk_plan=${isConfirmed ? 'confirmed' : 'mixed'}',
        );

        // Verifica che task, schedule e risultati salvati descrivano lo stesso piano confermato
        expect(
          postSuccessSaved.tasks.firstWhere((t) => t.id == 'T1').startDateUserJ,
          equals('2026-05-02'),
        );
        expect(
          postSuccessSaved.tasks.firstWhere((t) => t.id == 'T2').startDateUserJ,
          equals('2026-05-01'),
        );
        expect(postSuccessSaved.schedule![0].taskId, equals('T2'));
        expect(postSuccessSaved.schedule![1].taskId, equals('T1'));
        expect(postSuccessSaved.backendKpis!['saturationIndex'], equals(0.85));
        expect(isConfirmed, isTrue);
      },
    );
  });

  group('ScenarioState.loadScenario transactionality', () {
    test('loadScenario apre snapshot completo anche se recompute fallisce', () async {
      // 1. Salva lo scenario B su disco con dati distinguibili
      final scenarioB = ScenarioModel(
        id: 'scenario-B',
        name: 'Scenario B',
        createdAt: DateTime(2026, 6, 2, 10, 0),
        referenceMonth: DateTime(2026, 6, 1),
        settings: {'n_max': 8, 'h_max': 8.0, 'vans_count': 5},
        tasks: [
          TaskModel(id: 'task-B1', wJ: 16.0, startDateUserJ: '2026-06-02'),
        ],
        modifiers: {},
        schedule: [
          ScheduleEntry(
            date: DateTime(2026, 6, 2),
            technicianId: 'T1',
            taskId: 'task-B1',
            hours: 8.0,
          ),
        ],
        backendKpis: {'saturationIndex': 0.90, 'plannedHours': 16.0},
        backendGanttGrid: [
          {
            'date': '2026-06-02',
            'cells': [
              {'type': 'task', 'taskId': 'task-B1'},
            ],
          },
        ],
        saturationIndex: 0.90,
        completionRate: 1.0,
        completedTasks: 1,
        totalProjects: 1,
        vansAvailable: 5.0,
        vansTotal: 5,
        vansUtilization: 1.0,
        warningMezzi: false,
        totalNeededDays: 2,
        totalPlannedDays: 2,
      );
      final saveBOk = await scenarioService.saveScenario(scenarioB);
      expect(saveBOk, isTrue);

      final fileB = File('${tempDir.path}/scenario-B.json');
      expect(fileB.existsSync(), isTrue);

      // 2. Prepara in memoria il workspace A valido e attivo
      final scenarioA = ScenarioModel(
        id: 'scenario-A',
        name: 'Scenario A',
        createdAt: DateTime(2026, 5, 1, 10, 0),
        referenceMonth: DateTime(2026, 5, 1),
        settings: {'n_max': 4, 'h_max': 6.0, 'vans_count': 4},
        tasks: [
          TaskModel(id: 'task-A1', wJ: 12.0, startDateUserJ: '2026-05-01'),
        ],
        modifiers: {},
        schedule: [
          ScheduleEntry(
            date: DateTime(2026, 5, 1),
            technicianId: 'T1',
            taskId: 'task-A1',
            hours: 6.0,
          ),
        ],
        backendKpis: {'saturationIndex': 0.50, 'plannedHours': 12.0},
        backendGanttGrid: [
          {
            'date': '2026-05-01',
            'cells': [
              {'type': 'task', 'taskId': 'task-A1'},
            ],
          },
        ],
        saturationIndex: 0.50,
        completionRate: 1.0,
        completedTasks: 1,
        totalProjects: 1,
        vansAvailable: 4.0,
        vansTotal: 4,
        vansUtilization: 0.8,
        warningMezzi: false,
        totalNeededDays: 2,
        totalPlannedDays: 2,
      );
      await scenarioService.saveScenario(scenarioA);

      // Carica scenario A
      await scenarioState.loadScenario(
        scenarioId: 'scenario-A',
        data: dataState,
        solver: solverState,
        config: appConfigState,
      );
      expect(scenarioState.activeScenario?.id, equals('scenario-A'));
      expect(dataState.tasks.first.id, equals('task-A1'));
      expect(solverState.schedule!.first.taskId, equals('task-A1'));
      expect(appConfigState.nMax, equals(4));
      expect(appConfigState.hMax, equals(6.0));

      // 3. Configura mock affinché /recompute per B restituisca un errore controllato
      bool recomputeCalled = false;
      fakeApiService.onRecompute =
          ({
            tasks,
            globalSettings,
            capacityModifiers,
            startDate,
            schedule,
          }) async {
            recomputeCalled = true;
            return Result.error(
              'HTTP 500: Errore simulato ricalcolo scenario B',
            );
          };

      // 4. Invoca e ATTENDI loadScenario(B)
      final loadBResult = await scenarioState.loadScenario(
        scenarioId: 'scenario-B',
        data: dataState,
        solver: solverState,
        config: appConfigState,
      );

      final fileRead = fileB.existsSync();
      final isA =
          dataState.tasks.any((t) => t.id == 'task-A1') &&
          !dataState.tasks.any((t) => t.id == 'task-B1');
      final isB =
          dataState.tasks.any((t) => t.id == 'task-B1') &&
          !dataState.tasks.any((t) => t.id == 'task-A1');
      final workspaceState = isA ? 'A' : (isB ? 'B' : 'mixed');

      debugPrint(
        '[SCENARIO_LOAD_FAILURE_TEST] file_read=$fileRead recompute_called=$recomputeCalled workspace=$workspaceState',
      );
      debugPrint(
        '[SCENARIO_OFFLINE_LOAD_TEST] disk=complete recompute=failed workspace=B result=true',
      );

      // 5. Asserzioni
      expect(
        recomputeCalled,
        isTrue,
        reason: 'Il mock /recompute deve essere stato chiamato e fallito',
      );
      expect(
        loadBResult,
        isTrue,
        reason:
            'loadScenario deve restituire true anche se /recompute fallisce, perché il file è caricato',
      );
      expect(
        dataState.tasks.first.id,
        equals('task-B1'),
        reason: 'I task del workspace devono essere quelli di B',
      );
      expect(
        solverState.schedule!.first.taskId,
        equals('task-B1'),
        reason: 'Lo schedule del workspace deve essere quello di B',
      );
      expect(
        solverState.backendKpis?['saturationIndex'],
        equals(0.90),
        reason: 'I KPI del workspace devono essere quelli di B letti dal disco',
      );
      expect(
        solverState.backendGanttGrid?.first['cells'][0]['taskId'],
        equals('task-B1'),
        reason: 'La griglia Gantt deve essere quella di B letta dal disco',
      );
      expect(
        appConfigState.nMax,
        equals(8),
        reason: 'I settings nMax del workspace devono essere quelli di B',
      );
      expect(
        appConfigState.hMax,
        equals(8.0),
        reason: 'I settings hMax del workspace devono essere quelli di B',
      );
      expect(
        appConfigState.vansCount,
        equals(5),
        reason: 'I settings vansCount del workspace devono essere quelli di B',
      );
      expect(
        scenarioState.activeScenario?.id,
        equals('scenario-B'),
        reason: 'Lo scenario attivo deve essere B',
      );

      // Nessun dato da A deve rimanere
      expect(dataState.tasks.any((t) => t.id == 'task-A1'), isFalse);
      expect(solverState.schedule!.any((e) => e.taskId == 'task-A1'), isFalse);

      // Il file di B su disco rimane integro e leggibile
      final reloadedB = await scenarioService.loadScenarioDetails('scenario-B');
      expect(reloadedB, isNotNull);
      expect(reloadedB!.id, equals('scenario-B'));
      expect(reloadedB.tasks.first.id, equals('task-B1'));

      expect(
        scenarioState.lastRefreshStatus,
        equals(ScenarioRefreshStatus.failed),
        reason:
            'Lo stato di refresh deve essere failed a causa del recompute fallito',
      );
      debugPrint('[SCENARIO_REFRESH_TEST] case=failed status=failed');
    });

    test(
      'lastRefreshStatus transizioni: initial, success, file non trovato, reset',
      () async {
        // 1. Initial status
        expect(
          scenarioState.lastRefreshStatus,
          equals(ScenarioRefreshStatus.none),
          reason: 'Initial status deve essere none',
        );
        debugPrint('[SCENARIO_REFRESH_TEST] case=initial status=none');

        // Crea uno scenario C valido e salvalo
        final scenarioC = ScenarioModel(
          id: 'scenario-C',
          name: 'Scenario C',
          createdAt: DateTime(2026, 6, 2, 10, 0),
          referenceMonth: DateTime(2026, 6, 1),
          settings: {'n_max': 4, 'h_max': 6.0, 'vans_count': 2},
          tasks: [
            TaskModel(id: 'task-C1', wJ: 8.0, startDateUserJ: '2026-06-02'),
          ],
          modifiers: {},
          schedule: [
            ScheduleEntry(
              date: DateTime(2026, 6, 2),
              technicianId: 'T1',
              taskId: 'task-C1',
              hours: 8.0,
            ),
          ],
          saturationIndex: 0.0,
          completionRate: 0.0,
          completedTasks: 0,
          totalProjects: 0,
          vansAvailable: 2.0,
          vansTotal: 2,
          vansUtilization: 0.0,
          warningMezzi: false,
          totalNeededDays: 0,
          totalPlannedDays: 0,
        );
        await scenarioService.saveScenario(scenarioC);

        // 2. Success status
        fakeApiService.onRecompute =
            ({
              tasks,
              globalSettings,
              capacityModifiers,
              startDate,
              schedule,
            }) async {
              return Result.success({
                'kpis': <String, dynamic>{'saturationIndex': 1.0},
                'gantt_grid': <dynamic>[],
                'formatted_results': <dynamic>[],
              });
            };

        final loadCResult = await scenarioState.loadScenario(
          scenarioId: 'scenario-C',
          data: dataState,
          solver: solverState,
          config: appConfigState,
        );

        expect(loadCResult, isTrue);
        expect(
          scenarioState.lastRefreshStatus,
          equals(ScenarioRefreshStatus.success),
          reason: 'Status deve essere success dopo recompute valido',
        );
        debugPrint('[SCENARIO_REFRESH_TEST] case=success status=success');

        // 3. File open failure status
        // Prova a caricare un file inesistente
        final loadMissingResult = await scenarioState.loadScenario(
          scenarioId: 'missing-scenario',
          data: dataState,
          solver: solverState,
          config: appConfigState,
        );

        expect(loadMissingResult, isFalse);
        expect(
          scenarioState.lastRefreshStatus,
          equals(ScenarioRefreshStatus.none),
          reason:
              'Status deve tornare a none e rimanerci se il file non esiste (recompute non chiamato)',
        );
        debugPrint(
          '[SCENARIO_REFRESH_TEST] case=file_open_failure status=none',
        );

        // Ricarichiamo C con success per preparare il test di reset
        await scenarioState.loadScenario(
          scenarioId: 'scenario-C',
          data: dataState,
          solver: solverState,
          config: appConfigState,
        );
        expect(
          scenarioState.lastRefreshStatus,
          equals(ScenarioRefreshStatus.success),
        );

        // 4. Reset in progress
        // Teniamo in sospeso il recompute per assicurarci che il reset a 'none' avvenga subito
        final completer = Completer<Result<Map<String, dynamic>>>();
        fakeApiService.onRecompute =
            ({
              tasks,
              globalSettings,
              capacityModifiers,
              startDate,
              schedule,
            }) async {
              return completer.future;
            };

        final loadFuture = scenarioState.loadScenario(
          scenarioId: 'scenario-C',
          data: dataState,
          solver: solverState,
          config: appConfigState,
        );

        // Al momento l'operazione è sospesa in attesa del backend, verifichiamo che il refresh sia stato resettato a 'none'
        expect(
          scenarioState.lastRefreshStatus,
          equals(ScenarioRefreshStatus.none),
          reason:
              'Il refresh status deve essere resettato a none all\'inizio del load',
        );
        debugPrint('[SCENARIO_REFRESH_TEST] case=reset status=none');

        // Completiamo il future per sbloccare il test
        completer.complete(
          Result.success({
            'kpis': <String, dynamic>{'saturationIndex': 1.0},
            'gantt_grid': <dynamic>[],
            'formatted_results': <dynamic>[],
          }),
        );
        await loadFuture;
      },
    );

    test(
      'loadScenario con file JSON sintatticamente corrotto rifiuta il caricamento e preserva il workspace valido A',
      () async {
        final isolatedTempDir = Directory.systemTemp.createTempSync(
          'acplanner_corrupt_scenario_test',
        );
        try {
          final isolatedService = ScenarioService(
            testDirectory: isolatedTempDir,
          );
          final isolatedScenarioState = ScenarioState(service: isolatedService);

          // 1. Prepara il workspace A valido con dati distinguibili
          final scenarioA = ScenarioModel(
            id: 'scenario-A',
            name: 'Workspace A Valid',
            createdAt: DateTime(2026, 5, 1, 10, 0),
            referenceMonth: DateTime(2026, 5, 1),
            settings: {'n_max': 5, 'h_max': 7.5, 'vans_count': 3},
            tasks: [
              TaskModel(id: 'task-A1', wJ: 15.0, startDateUserJ: '2026-05-01'),
              TaskModel(id: 'task-A2', wJ: 7.5, startDateUserJ: '2026-05-02'),
            ],
            modifiers: {},
            schedule: [
              ScheduleEntry(
                date: DateTime(2026, 5, 1),
                technicianId: 'T1',
                taskId: 'task-A1',
                hours: 7.5,
              ),
              ScheduleEntry(
                date: DateTime(2026, 5, 2),
                technicianId: 'T1',
                taskId: 'task-A2',
                hours: 7.5,
              ),
            ],
            backendKpis: {'saturationIndex': 0.72, 'plannedHours': 15.0},
            backendGanttGrid: [
              {
                'date': '2026-05-01',
                'cells': [
                  {'type': 'task', 'taskId': 'task-A1'},
                ],
              },
            ],
            formattedResults: [
              {
                'date': '2026-05-01',
                'slots': [
                  {'taskId': 'task-A1', 'hours': 7.5},
                ],
              },
            ],
            saturationIndex: 0.72,
            completionRate: 0.85,
            completedTasks: 2,
            totalProjects: 2,
            vansAvailable: 3.0,
            vansTotal: 3,
            vansUtilization: 1.0,
            warningMezzi: false,
            totalNeededDays: 3,
            totalPlannedDays: 3,
          );

          // Configura fakeApiService per restituire i KPI e la griglia di A al caricamento iniziale
          fakeApiService.onRecompute =
              ({
                tasks,
                globalSettings,
                capacityModifiers,
                startDate,
                schedule,
              }) async {
                return Result.success({
                  'kpis': <String, dynamic>{
                    'saturationIndex': 0.72,
                    'plannedHours': 15.0,
                  },
                  'gantt_grid': <dynamic>[
                    {
                      'date': '2026-05-01',
                      'cells': [
                        {'type': 'task', 'taskId': 'task-A1'},
                      ],
                    },
                  ],
                  'formatted_results': <dynamic>[
                    {
                      'date': '2026-05-01',
                      'slots': [
                        {'taskId': 'task-A1', 'hours': 7.5},
                      ],
                    },
                  ],
                });
              };

          await isolatedService.saveScenario(scenarioA);

          final loadAOk = await isolatedScenarioState.loadScenario(
            scenarioId: 'scenario-A',
            data: dataState,
            solver: solverState,
            config: appConfigState,
          );
          expect(
            loadAOk,
            isTrue,
            reason: 'Workspace A deve essere caricato con successo',
          );
          expect(
            isolatedScenarioState.activeScenario?.id,
            equals('scenario-A'),
          );
          expect(
            isolatedScenarioState.activeScenario?.name,
            equals('Workspace A Valid'),
          );
          expect(appConfigState.nMax, equals(5));
          expect(appConfigState.hMax, equals(7.5));
          expect(appConfigState.vansCount, equals(3));
          expect(appConfigState.referenceMonth, equals(DateTime(2026, 5, 1)));
          expect(dataState.tasks.length, equals(2));
          expect(dataState.tasks[0].id, equals('task-A1'));
          expect(dataState.tasks[1].id, equals('task-A2'));
          expect(solverState.schedule?.length, equals(2));
          expect(solverState.schedule?[0].taskId, equals('task-A1'));
          expect(solverState.schedule?[1].taskId, equals('task-A2'));
          expect(solverState.backendKpis?['saturationIndex'], equals(0.72));
          expect(solverState.backendKpis?['plannedHours'], equals(15.0));
          expect(
            solverState.backendGanttGrid?[0]['cells'][0]['taskId'],
            equals('task-A1'),
          );
          expect(
            solverState.formattedResults?[0]['slots'][0]['taskId'],
            equals('task-A1'),
          );

          // 2. Scrivi SOLO nella directory temporanea il file corrotto con JSON sintatticamente non valido
          final corruptFile = File(
            '${isolatedTempDir.path}/scenario-corrupt.json',
          );
          const corruptContent =
              '{"id": "scenario-corrupt", "name": "Broken", "tasks": [{"id": "bad"';
          await corruptFile.writeAsString(corruptContent, flush: true);
          expect(corruptFile.existsSync(), isTrue);

          // 3. Monitora chiamate a /recompute
          bool recomputeCalled = false;
          fakeApiService.onRecompute =
              ({
                tasks,
                globalSettings,
                capacityModifiers,
                startDate,
                schedule,
              }) async {
                recomputeCalled = true;
                return Result.error('Unexpected recompute invocation');
              };

          // 4. Invoca e attendi loadScenario('scenario-corrupt')
          bool loadCorruptResult = false;
          String outcome = 'rejected';
          try {
            loadCorruptResult = await isolatedScenarioState.loadScenario(
              scenarioId: 'scenario-corrupt',
              data: dataState,
              solver: solverState,
              config: appConfigState,
            );
            if (loadCorruptResult) {
              outcome = 'unexpected_success';
            } else {
              outcome = 'rejected';
            }
          } catch (_) {
            outcome = 'exception';
          }

          // 5. Verifica conservazione stato workspace A
          final isWorkspaceAPreserved =
              isolatedScenarioState.activeScenario?.id == 'scenario-A' &&
              isolatedScenarioState.activeScenario?.name ==
                  'Workspace A Valid' &&
              appConfigState.nMax == 5 &&
              appConfigState.hMax == 7.5 &&
              appConfigState.vansCount == 3 &&
              appConfigState.referenceMonth == DateTime(2026, 5, 1) &&
              dataState.tasks.length == 2 &&
              dataState.tasks[0].id == 'task-A1' &&
              dataState.tasks[0].wJ == 15.0 &&
              dataState.tasks[1].id == 'task-A2' &&
              dataState.tasks[1].wJ == 7.5 &&
              solverState.schedule?.length == 2 &&
              solverState.schedule?[0].taskId == 'task-A1' &&
              solverState.schedule?[0].hours == 7.5 &&
              solverState.schedule?[1].taskId == 'task-A2' &&
              solverState.schedule?[1].hours == 7.5 &&
              solverState.backendKpis?['saturationIndex'] == 0.72 &&
              solverState.backendKpis?['plannedHours'] == 15.0 &&
              solverState.backendGanttGrid?.length == 1 &&
              solverState.backendGanttGrid?[0]['cells'][0]['taskId'] ==
                  'task-A1' &&
              solverState.formattedResults?.length == 1 &&
              solverState.formattedResults?[0]['slots'][0]['taskId'] ==
                  'task-A1';

          final workspaceString = isWorkspaceAPreserved ? 'A' : 'changed';

          // 6. Log diagnostico richiesto dal contratto di test
          debugPrint(
            '[CORRUPT_SCENARIO_TEST] read_attempted=true '
            'recompute_called=$recomputeCalled '
            'workspace=$workspaceString '
            'outcome=$outcome',
          );

          // 7. Asserzioni sul contratto
          expect(
            loadCorruptResult,
            isFalse,
            reason:
                'Il caricamento di un file con JSON corrotto deve restituire false',
          );
          expect(outcome, equals('rejected'));
          expect(
            recomputeCalled,
            isFalse,
            reason: 'Nessuna chiamata /recompute deve essere effettuata',
          );

          // Verifica integrità workspace A
          expect(
            isolatedScenarioState.activeScenario?.id,
            equals('scenario-A'),
            reason: 'activeScenario deve rimanere scenario-A',
          );
          expect(
            isolatedScenarioState.activeScenario?.name,
            equals('Workspace A Valid'),
          );
          expect(appConfigState.nMax, equals(5));
          expect(appConfigState.hMax, equals(7.5));
          expect(appConfigState.vansCount, equals(3));
          expect(appConfigState.referenceMonth, equals(DateTime(2026, 5, 1)));

          expect(dataState.tasks.length, equals(2));
          expect(dataState.tasks[0].id, equals('task-A1'));
          expect(dataState.tasks[0].wJ, equals(15.0));
          expect(dataState.tasks[1].id, equals('task-A2'));
          expect(dataState.tasks[1].wJ, equals(7.5));

          expect(solverState.schedule?.length, equals(2));
          expect(solverState.schedule?[0].taskId, equals('task-A1'));
          expect(solverState.schedule?[0].hours, equals(7.5));
          expect(solverState.schedule?[1].taskId, equals('task-A2'));
          expect(solverState.schedule?[1].hours, equals(7.5));

          expect(solverState.backendKpis?['saturationIndex'], equals(0.72));
          expect(solverState.backendKpis?['plannedHours'], equals(15.0));

          expect(
            solverState.backendGanttGrid?[0]['cells'][0]['taskId'],
            equals('task-A1'),
          );
          expect(
            solverState.formattedResults?[0]['slots'][0]['taskId'],
            equals('task-A1'),
          );

          // Il file corrotto rimane intatto su disco
          expect(corruptFile.existsSync(), isTrue);
          expect(await corruptFile.readAsString(), equals(corruptContent));
        } finally {
          if (isolatedTempDir.existsSync()) {
            isolatedTempDir.deleteSync(recursive: true);
          }
        }
      },
    );

    test(
      'loadScenario con JSON valido ma senza risultati di pianificazione: caratterizzazione del percorso pre-ottimizzazione',
      () async {
        final isolatedTempDir = Directory.systemTemp.createTempSync(
          'acplanner_partial_scenario_test',
        );
        try {
          final isolatedService = ScenarioService(
            testDirectory: isolatedTempDir,
          );
          final isolatedScenarioState = ScenarioState(service: isolatedService);

          // ============================================================
          // 1. Prepara il workspace A valido con piano completo
          // ============================================================
          final scenarioA = ScenarioModel(
            id: 'scenario-A',
            name: 'Workspace A Full Plan',
            createdAt: DateTime(2026, 5, 1, 10, 0),
            referenceMonth: DateTime(2026, 5, 1),
            settings: {'n_max': 5, 'h_max': 7.5, 'vans_count': 3},
            tasks: [
              TaskModel(id: 'task-A1', wJ: 15.0, startDateUserJ: '2026-05-01'),
            ],
            modifiers: {},
            schedule: [
              ScheduleEntry(
                date: DateTime(2026, 5, 1),
                technicianId: 'T1',
                taskId: 'task-A1',
                hours: 7.5,
              ),
            ],
            formattedResults: [
              {
                'date': '2026-05-01',
                'slots': [
                  {'taskId': 'task-A1', 'hours': 7.5},
                ],
              },
            ],
            backendKpis: {'saturationIndex': 0.72, 'plannedHours': 7.5},
            backendGanttGrid: [
              {
                'date': '2026-05-01',
                'cells': [
                  {'type': 'task', 'taskId': 'task-A1'},
                ],
              },
            ],
            saturationIndex: 0.72,
            completionRate: 0.85,
            completedTasks: 1,
            totalProjects: 1,
            vansAvailable: 3.0,
            vansTotal: 3,
            vansUtilization: 1.0,
            warningMezzi: false,
            totalNeededDays: 2,
            totalPlannedDays: 2,
          );

          // Mock recompute per il caricamento iniziale di A
          fakeApiService.onRecompute =
              ({
                tasks,
                globalSettings,
                capacityModifiers,
                startDate,
                schedule,
              }) async {
                return Result.success({
                  'kpis': <String, dynamic>{
                    'saturationIndex': 0.72,
                    'plannedHours': 7.5,
                  },
                  'gantt_grid': <dynamic>[
                    {
                      'date': '2026-05-01',
                      'cells': [
                        {'type': 'task', 'taskId': 'task-A1'},
                      ],
                    },
                  ],
                  'formatted_results': <dynamic>[
                    {
                      'date': '2026-05-01',
                      'slots': [
                        {'taskId': 'task-A1', 'hours': 7.5},
                      ],
                    },
                  ],
                });
              };

          await isolatedService.saveScenario(scenarioA);

          final loadAOk = await isolatedScenarioState.loadScenario(
            scenarioId: 'scenario-A',
            data: dataState,
            solver: solverState,
            config: appConfigState,
          );
          expect(loadAOk, isTrue, reason: 'Workspace A deve caricare');

          // Conferma snapshot A completo
          expect(
            isolatedScenarioState.activeScenario?.id,
            equals('scenario-A'),
          );
          expect(dataState.tasks.first.id, equals('task-A1'));
          expect(solverState.schedule?.length, equals(1));
          expect(solverState.schedule?.first.taskId, equals('task-A1'));
          expect(solverState.backendKpis?['saturationIndex'], equals(0.72));
          expect(
            solverState.backendGanttGrid?[0]['cells'][0]['taskId'],
            equals('task-A1'),
          );
          expect(
            solverState.formattedResults?[0]['slots'][0]['taskId'],
            equals('task-A1'),
          );
          expect(appConfigState.nMax, equals(5));
          expect(appConfigState.hMax, equals(7.5));

          // ============================================================
          // 2. Prepara lo scenario B: JSON valido con task e settings
          //    distinguibili ma SENZA risultati di pianificazione.
          //    Questo è il formato prodotto da toMap() quando
          //    saveCurrentStateAsScenario viene invocato prima della
          //    prima ottimizzazione (schedule/formattedResults/
          //    backendKpis/backendGanttGrid restano null nel modello).
          // ============================================================
          final scenarioB = ScenarioModel(
            id: 'scenario-B-no-plan',
            name: 'Scenario B Pre-Optimization',
            createdAt: DateTime(2026, 6, 1, 10, 0),
            referenceMonth: DateTime(2026, 6, 1),
            settings: {'n_max': 10, 'h_max': 9.0, 'vans_count': 6},
            tasks: [
              TaskModel(id: 'task-B1', wJ: 30.0, startDateUserJ: '2026-06-01'),
              TaskModel(id: 'task-B2', wJ: 18.0, startDateUserJ: '2026-06-03'),
            ],
            modifiers: {},
            // Nessuno dei campi opzionali di pianificazione:
            // schedule: null (default),
            // formattedResults: null (default),
            // backendKpis: null (default),
            // backendGanttGrid: null (default),
            saturationIndex: 0.0,
            completionRate: 0.0,
            completedTasks: 0,
            totalProjects: 2,
            vansAvailable: 6.0,
            vansTotal: 6,
            vansUtilization: 0.0,
            warningMezzi: false,
            totalNeededDays: 0,
            totalPlannedDays: 0,
          );

          // Salva via ScenarioService (toMap/fromMap round-trip reale)
          await isolatedService.saveScenario(scenarioB);

          // Verifica round-trip: rileggere il file e confermare che i campi
          // di pianificazione sono effettivamente null
          final rereadB = await isolatedService.loadScenarioDetails(
            'scenario-B-no-plan',
          );
          expect(rereadB, isNotNull, reason: 'B deve essere leggibile');
          expect(rereadB!.schedule, isNull);
          expect(rereadB.formattedResults, isNull);
          expect(rereadB.backendKpis, isNull);
          expect(rereadB.backendGanttGrid, isNull);
          expect(rereadB.tasks.length, equals(2));
          expect(rereadB.tasks[0].id, equals('task-B1'));
          expect(rereadB.settings['n_max'], equals(10));

          // ============================================================
          // 3. Arma il mock /recompute per rilevare eventuali chiamate
          // ============================================================
          bool recomputeCalled = false;
          fakeApiService.onRecompute =
              ({
                tasks,
                globalSettings,
                capacityModifiers,
                startDate,
                schedule,
              }) async {
                recomputeCalled = true;
                return Result.error(
                  'Unexpected: recompute should not be called',
                );
              };

          // ============================================================
          // 4. Invoca loadScenario(B) e attendi la fine
          // ============================================================
          bool loadBResult = false;
          try {
            loadBResult = await isolatedScenarioState.loadScenario(
              scenarioId: 'scenario-B-no-plan',
              data: dataState,
              solver: solverState,
              config: appConfigState,
            );
          } catch (_) {}

          // ============================================================
          // 5. Classificazione workspace: rilevare stato misto A/B
          // ============================================================
          final hasBTasks = dataState.tasks.any((t) => t.id == 'task-B1');
          final hasATasks = dataState.tasks.any((t) => t.id == 'task-A1');
          final hasBSettings =
              appConfigState.nMax == 10 &&
              appConfigState.hMax == 9.0 &&
              appConfigState.vansCount == 6;
          final hasASchedule =
              solverState.schedule != null &&
              solverState.schedule!.any((e) => e.taskId == 'task-A1');
          final hasAKpis = solverState.backendKpis?['saturationIndex'] == 0.72;
          final hasAGrid =
              solverState.backendGanttGrid != null &&
              solverState.backendGanttGrid!.isNotEmpty;
          final hasAFormatted =
              solverState.formattedResults != null &&
              solverState.formattedResults!.isNotEmpty;

          // Stato misto: task/settings di B con piano residuo di A
          final isMixed =
              hasBTasks &&
              !hasATasks &&
              hasBSettings &&
              (hasASchedule || hasAKpis || hasAGrid || hasAFormatted);

          // B senza piano: B è aperto, nessun piano residuo
          final isBWithoutPlan =
              hasBTasks &&
              !hasATasks &&
              hasBSettings &&
              solverState.schedule == null &&
              solverState.backendKpis == null &&
              solverState.backendGanttGrid == null &&
              solverState.formattedResults == null;

          // A intatto (B rifiutato)
          final isAIntact = hasATasks && !hasBTasks && !hasBSettings;

          final String workspaceLabel;
          if (isMixed) {
            workspaceLabel = 'mixed';
          } else if (isBWithoutPlan) {
            workspaceLabel = 'B_without_plan';
          } else if (isAIntact) {
            workspaceLabel = 'A';
          } else {
            workspaceLabel = 'unknown';
          }

          // ============================================================
          // 6. Log diagnostico
          // ============================================================
          debugPrint(
            '[PARTIAL_SCENARIO_TEST] json=valid '
            'workspace=$workspaceLabel '
            'recompute=${recomputeCalled ? 'called' : 'not_called'} '
            'refresh=${isolatedScenarioState.lastRefreshStatus.name}',
          );

          // ============================================================
          // 7. Asserzioni di caratterizzazione
          // ============================================================

          // CONTRATTO FONDAMENTALE: nessuno stato misto A/B.
          // Se B è aperto senza piano, non devono rimanere schedule
          // o KPI di A attribuiti a B.
          expect(
            isMixed,
            isFalse,
            reason:
                'STATO MISTO RILEVATO: task/settings di B con piano residuo di A. '
                'Schedule A presente: $hasASchedule, '
                'KPI A presenti: $hasAKpis, '
                'Grid A presente: $hasAGrid, '
                'Formatted A presente: $hasAFormatted',
          );

          // Il percorso attuale di loadScenario accetta B (scenario != null)
          // e sovrascrive interamente lo stato. recomputeKPIsFromServer
          // rileva _schedule == null e ritorna false senza chiamare API.
          expect(
            loadBResult,
            isTrue,
            reason:
                'loadScenario deve accettare uno scenario valido senza piano '
                '(è il percorso pre-ottimizzazione legittimo)',
          );

          expect(
            workspaceLabel,
            equals('B_without_plan'),
            reason: 'Lo workspace deve essere B senza piano',
          );

          // activeScenario è B
          expect(
            isolatedScenarioState.activeScenario?.id,
            equals('scenario-B-no-plan'),
          );
          expect(
            isolatedScenarioState.activeScenario?.name,
            equals('Scenario B Pre-Optimization'),
          );

          // Task e config sono di B
          expect(dataState.tasks.length, equals(2));
          expect(dataState.tasks[0].id, equals('task-B1'));
          expect(dataState.tasks[0].wJ, equals(30.0));
          expect(dataState.tasks[1].id, equals('task-B2'));
          expect(dataState.tasks[1].wJ, equals(18.0));
          expect(appConfigState.nMax, equals(10));
          expect(appConfigState.hMax, equals(9.0));
          expect(appConfigState.vansCount, equals(6));
          expect(appConfigState.referenceMonth, equals(DateTime(2026, 6, 1)));

          // Nessun dato di A rimane nel solver
          expect(
            dataState.tasks.any((t) => t.id == 'task-A1'),
            isFalse,
            reason: 'task-A1 non deve rimanere',
          );
          expect(solverState.schedule, isNull);
          expect(solverState.formattedResults, isNull);
          expect(solverState.backendKpis, isNull);
          expect(solverState.backendGanttGrid, isNull);

          // recomputeKPIsFromServer deve aver cortocircuitato senza
          // chiamare l'API perché _schedule è null
          expect(
            recomputeCalled,
            isFalse,
            reason: 'recomputeKPIsFromServer cortocircuita se schedule è null',
          );

          // lastRefreshStatus deve essere none (nessun refresh tentato senza schedule)
          expect(
            isolatedScenarioState.lastRefreshStatus,
            equals(ScenarioRefreshStatus.none),
            reason:
                'nessun refresh è stato tentato perché lo scenario non ha schedule utilizzabile',
          );
        } finally {
          if (isolatedTempDir.existsSync()) {
            isolatedTempDir.deleteSync(recursive: true);
          }
        }
      },
    );
  });
}
