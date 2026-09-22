import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:ac_planner/services/api_service.dart';
import 'package:ac_planner/services/backend_manager.dart';
import 'package:ac_planner/state/solver_state.dart';
import 'package:ac_planner/state/app_config_state.dart';
import 'package:ac_planner/state/data_state.dart';
import 'package:ac_planner/models/planner_models.dart';
import 'package:ac_planner/core/failure.dart';

import 'package:ac_planner/services/settings_service.dart';

import 'solver_state_test.mocks.dart';

@GenerateMocks([ApiService, BackendManager, SettingsService])
void main() {
  late SolverState solverState;
  late MockApiService mockApiService;
  late MockSettingsService mockSettingsService;
  late AppConfigState appConfigState;
  late DataState dataState;

  setUp(() {
    mockApiService = MockApiService();
    mockSettingsService = MockSettingsService();

    when(mockSettingsService.getHMax()).thenReturn(6.0);
    when(mockSettingsService.getNMax()).thenReturn(4);
    when(mockSettingsService.getVansCount()).thenReturn(4);
    when(mockSettingsService.getWeightsConfig()).thenReturn(null);
    when(mockSettingsService.getOvertimeLimit()).thenReturn(null);
    when(
      mockApiService.getSolverSettingsMetadata(),
    ).thenAnswer((_) async => Result.success([]));
    when(
      mockApiService.getSolverSettingsRegistry(),
    ).thenAnswer((_) async => Result.success({}));
    when(
      mockApiService.getSettingsSchema(),
    ).thenAnswer((_) async => Result.success({'properties': {}}));

    solverState = SolverState(apiService: mockApiService);
    appConfigState = AppConfigState(
      settingsService: mockSettingsService,
      apiService: mockApiService,
    );
    dataState = DataState();

    solverState.forceRecalculate(appConfigState, dataState);
  });

  ScheduleEntry makeEntry(String taskId, double ore) => ScheduleEntry(
    date: DateTime(2024, 5, 12),
    technicianId: 'T1',
    taskId: taskId,
    hours: ore,
  );

  group('KPI text getters', () {
    test('saturationText restituisce "—" quando isCapacityZero', () {
      appConfigState.setNMax(0);

      solverState.loadResults(
        schedule: [],
        formattedResults: [],
        config: appConfigState,
        data: dataState,
        backendKpis: {
          "plannedHours": 0.0,
          "theoreticalCapacity": 0.0,
          "saturationIndex": 0.0,
          "completionRate": 0.0,
          "completedTasks": 0,
          "totalProjects": 0,
          "vansAvailable": 0.0,
          "vansTotal": 0,
          "vansUtilization": 0.0,
          "warningMezzi": false,
          "isCapacityZero": true,
          "isTaskTotalZero": false,
          "totalNeededDays": 0,
          "totalPlannedDays": 0,
        },
      );

      expect(solverState.isCapacityZero, true);
      expect(solverState.saturationText, "—");
    });

    test('completionText restituisce "—" quando isTaskTotalZero', () {
      solverState.loadResults(
        schedule: [],
        formattedResults: [],
        config: appConfigState,
        data: dataState,
        backendKpis: {
          "plannedHours": 0.0,
          "theoreticalCapacity": 100.0,
          "saturationIndex": 0.0,
          "completionRate": 0.0,
          "completedTasks": 0,
          "totalProjects": 0,
          "vansAvailable": 4.0,
          "vansTotal": 4,
          "vansUtilization": 0.0,
          "warningMezzi": false,
          "isCapacityZero": false,
          "isTaskTotalZero": true,
          "totalNeededDays": 0,
          "totalPlannedDays": 0,
        },
      );

      expect(solverState.isTaskTotalZero, true);
      expect(solverState.completionText, "—");
    });

    test('saturationText ha formato "XX.X%" con schedule valido', () {
      appConfigState.setNMax(1);
      final entries = [makeEntry('T1', 4.0)];

      solverState.loadResults(
        schedule: entries,
        formattedResults: [],
        config: appConfigState,
        data: dataState,
        backendKpis: {
          "plannedHours": 4.0,
          "theoreticalCapacity": 8.0,
          "saturationIndex": 50.0,
          "completionRate": 1.0,
          "completedTasks": 1,
          "totalProjects": 1,
          "vansAvailable": 1.0,
          "vansTotal": 1,
          "vansUtilization": 0.0,
          "warningMezzi": false,
          "isCapacityZero": false,
          "isTaskTotalZero": false,
          "totalNeededDays": 1,
          "totalPlannedDays": 1,
        },
      );

      expect(solverState.saturationText, matches(RegExp(r'^\d+\.\d%$')));
    });
  });

  group('Lock/Unlock solver', () {
    test('lockSolver imposta isSolverLocked = true', () {
      solverState.lockSolver('task-001');
      expect(solverState.isSolverLocked, true);
    });

    test('unlockSolver imposta isSolverLocked = false', () {
      solverState.lockSolver('task-001');
      solverState.unlockSolver('test completato');
      expect(solverState.isSolverLocked, false);
    });

    test('lockSolver notifica i listener', () {
      int callCount = 0;
      solverState.addListener(() => callCount++);

      solverState.lockSolver('task-001');

      expect(callCount, greaterThanOrEqualTo(1));
    });
  });

  group('Progress logica solver', () {
    test('setOptimizing(false) azzera rawProgress', () {
      solverState.setOptimizing(true);
      solverState.rawProgress.value = 50;
      solverState.setOptimizing(false);
      expect(solverState.rawProgress.value, 0);
    });

    test('optimize() aggiorna rawProgress tramite polling', () async {
      // Setup mock per optimizePlanning
      when(
        mockApiService.optimizePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
        ),
      ).thenAnswer((_) async => Result.success({'job_id': 'job-123'}));

      // Stub per getSettingsSchema — chiamato da setBackendRunning(true) via
      // _fetchAndApplySettingsSchema(); deve restituire un Future valido.
      when(
        mockApiService.getSettingsSchema(),
      ).thenAnswer((_) async => Result.success({'properties': {}}));

      // Stub per validateIncomingPayload — chiamato durante il polling sul
      // payload 'completed'; deve completare senza eccezioni.
      when(mockApiService.validateIncomingPayload(any)).thenReturn(null);

      // Setup mock per getJobStatus con risposte multiple
      final responses = [
        Result.success({'status': 'processing', 'progress': 50}),
        Result.success({
          'status': 'completed',
          'progress': 100,
          'schedule': [],
          'formatted_results': [],
        }),
      ];

      when(
        mockApiService.getJobStatus(
          any,
          lastResponse: anyNamed('lastResponse'),
        ),
      ).thenAnswer((_) async => responses.removeAt(0));

      // Mock isSemanticEqual
      when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);

      solverState.setBackendRunning(true);

      // Esegui optimize
      final future = solverState.optimize(
        config: appConfigState,
        dataState: dataState,
      );

      // Aspettiamo un po' per permettere al polling di girare
      await Future.delayed(const Duration(milliseconds: 600));

      // Verifica che rawProgress sia cambiato
      expect(solverState.rawProgress.value, greaterThan(0));

      await future;
      expect(solverState.jobStatus, JobStatus.completed);
      expect(solverState.rawProgress.value, 100);
    });

    test('setOptimizing(true) imposta isOptimizing = true', () {
      solverState.setOptimizing(true);
      expect(solverState.isOptimizing, true);
    });

    test(
      'optimize() interrompe immediatamente il polling al primo errore di connessione',
      () async {
        when(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        ).thenAnswer((_) async => Result.success({'job_id': 'job-err-123'}));

        when(
          mockApiService.getSettingsSchema(),
        ).thenAnswer((_) async => Result.success({'properties': {}}));

        int getStatusCalls = 0;
        when(
          mockApiService.getJobStatus(
            any,
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer((_) async {
          getStatusCalls++;
          return Result.error('Errore di connessione server');
        });

        solverState.setBackendRunning(true);
        final future = solverState.optimize(
          config: appConfigState,
          dataState: dataState,
        );
        await future;
        await Future.delayed(const Duration(milliseconds: 1500));

        expect(getStatusCalls, equals(3));
        expect(solverState.jobStatus, JobStatus.failed);
        expect(solverState.isOptimizing, false);
        expect(
          solverState.lastError?.message,
          contains('Impossibile raggiungere il server backend'),
        );
      },
    );
  });

  group('getPianificate', () {
    test('getPianificate restituisce 0.0 per task senza schedule', () {
      expect(solverState.getPianificate('task-inesistente'), 0.0);
    });

    test('getPianificate somma le ore di un task dal schedule', () {
      final entries = [
        makeEntry('T1', 4.0),
        makeEntry('T1', 3.5),
        makeEntry('T2', 2.0),
      ];
      solverState.setScheduleForTesting(entries, appConfigState, dataState);

      expect(solverState.getPianificate('T1'), 7.5);
      expect(solverState.getPianificate('T2'), 2.0);
    });
  });

  group('clearResults', () {
    test('clearResults azzera formattedResults e schedule', () {
      solverState.setScheduleForTesting(
        [makeEntry('T1', 4.0)],
        appConfigState,
        dataState,
      );
      expect(solverState.schedule, isNotNull);

      solverState.clearResults();

      expect(solverState.schedule, null);
      expect(solverState.formattedResults, null);
    });
  });

  group('ApiService Payload validation', () {
    final apiService = ApiService();

    test('validateIncomingPayload passes for correct payload', () {
      final validPayload = {
        'status': 'completed',
        'schedule': [
          {'task_id': 'T1', 'hours': 8.0},
        ],
        'gantt_grid': [
          {
            'date': '2024-05-01',
            'cells': [
              {'colIndex': 0, 'type': 'task'},
            ],
          },
        ],
        'kpis': {
          'plannedHours': 8.0,
          'theoreticalCapacity': 100.0,
          'saturationIndex': 8.0,
          'completionRate': 1.0,
          'completedTasks': 1,
          'totalProjects': 1,
          'vansAvailable': 1.0,
          'vansTotal': 2,
          'vansUtilization': 0.5,
          'warningMezzi': false,
          'isCapacityZero': false,
          'isTaskTotalZero': false,
          'totalNeededDays': 1,
          'totalPlannedDays': 1,
          'tasksWithMultiBlock': 0,
        },
      };

      expect(
        () => apiService.validateIncomingPayload(validPayload),
        returnsNormally,
      );
    });

    test(
      'validateIncomingPayload throws PayloadInconsistencyException on missing kpis',
      () {
        final invalidPayload = {
          'status': 'completed',
          'schedule': [],
          'gantt_grid': [],
        };

        expect(
          () => apiService.validateIncomingPayload(invalidPayload),
          throwsA(isA<PayloadInconsistencyException>()),
        );
      },
    );

    test(
      'validateIncomingPayload throws PayloadInconsistencyException on malformed types',
      () {
        final invalidPayload = {
          'status': 'completed',
          'schedule': [
            {'task_id': 123, 'hours': 'not_a_num'},
          ],
          'gantt_grid': [],
          'kpis': {},
        };

        expect(
          () => apiService.validateIncomingPayload(invalidPayload),
          throwsA(isA<PayloadInconsistencyException>()),
        );
      },
    );
  });

  // -----------------------------------------------------------------------
  // Solver Settings Contract Tests
  // -----------------------------------------------------------------------
  //
  // Architettura SSOT protetta da questo gruppo di test:
  //
  // - Test 1, 2, 5: il payload REST inviato al backend contiene esattamente
  //   le chiavi visible=true del contratto, senza chiavi legacy, e i valori
  //   corrispondono a quelli salvati in AppConfigState.
  //
  // - Test 3, 6: la normalizzazione legacy al boundary di caricamento
  //   (SolverWeightsConfig.fromJson) converte correttamente valori fuori
  //   range o non quantizzati salvati su disco da versioni precedenti.
  //
  // - Test 4: il fallback di bootstrap statico in SolverMetadataRegistry
  //   contiene i metadati coerenti col backend (time_penalty_weight).
  //
  // Fonte canonica: backend/models.py → SOLVER_SETTINGS_REGISTRY
  // -----------------------------------------------------------------------
  group('Solver Settings Contract Tests', () {
    test(
      '1. Il payload di optimize contiene tutte e 10 le chiavi visible=true',
      () async {
        late Map<String, dynamic> capturedSettings;

        when(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        ).thenAnswer((invocation) async {
          capturedSettings =
              invocation.namedArguments[#globalSettings]
                  as Map<String, dynamic>;
          return Result.success({'job_id': 'job-contract-1'});
        });

        when(
          mockApiService.getSettingsSchema(),
        ).thenAnswer((_) async => Result.success({'properties': {}}));
        when(mockApiService.validateIncomingPayload(any)).thenReturn(null);

        final responses = [
          Result.success({
            'status': 'completed',
            'progress': 100,
            'schedule': [],
            'formatted_results': [],
          }),
        ];
        when(
          mockApiService.getJobStatus(
            any,
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer((_) async => responses.removeAt(0));

        solverState.setBackendRunning(true);
        await solverState.optimize(
          config: appConfigState,
          dataState: dataState,
        );

        final expectedVisibleKeys = [
          'relative_gap_limit',
          'max_time_in_seconds',
          'weight_multi_block_penalty',
          'weight_week_homogeneity_penalty',
          'weight_delay_penalty',
          'weightperfectfitbonus',
          'completion_bonus',
          'hourly_base',
        ];

        for (final key in expectedVisibleKeys) {
          expect(
            capturedSettings.containsKey(key),
            isTrue,
            reason: 'Il payload deve contenere la chiave visible=true $key',
          );
        }

        final expectedGeneralKeys = ['H_max', 'N_max', 'N_vans', 'Time_Fence'];
        for (final key in expectedGeneralKeys) {
          expect(
            capturedSettings.containsKey(key),
            isTrue,
            reason: 'Il payload deve contenere la chiave generale $key',
          );
        }
      },
    );

    test(
      '2. Ogni valore nel payload coincide con quello salvato in AppConfigState',
      () async {
        appConfigState.updateSolverWeight('max_time_in_seconds', 120);
        appConfigState.updateSolverWeight('completion_bonus', 8000000);
        appConfigState.updateSolverWeight('weight_delay_penalty', -2000);
        appConfigState.updateSolverWeight('hourly_base', 50000);

        late Map<String, dynamic> capturedSettings;

        when(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        ).thenAnswer((invocation) async {
          capturedSettings =
              invocation.namedArguments[#globalSettings]
                  as Map<String, dynamic>;
          return Result.success({'job_id': 'job-contract-2'});
        });

        when(
          mockApiService.getSettingsSchema(),
        ).thenAnswer((_) async => Result.success({'properties': {}}));
        when(mockApiService.validateIncomingPayload(any)).thenReturn(null);

        when(
          mockApiService.getJobStatus(
            any,
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer(
          (_) async => Result.success({
            'status': 'completed',
            'progress': 100,
            'schedule': [],
            'formatted_results': [],
          }),
        );

        solverState.setBackendRunning(true);
        await solverState.optimize(
          config: appConfigState,
          dataState: dataState,
        );

        expect(capturedSettings['max_time_in_seconds'], equals(120));
        expect(capturedSettings['completion_bonus'], equals(8000000));
        expect(capturedSettings['weight_delay_penalty'], equals(-2000));
        expect(capturedSettings['hourly_base'], equals(50000));
        expect(
          capturedSettings['relative_gap_limit'],
          equals(appConfigState.relativeGapLimit),
        );
      },
    );

    test('3. il valore legacy 30 viene normalizzato a 60, non a 90', () {
      appConfigState.updateSolverWeight('max_time_in_seconds', 30);
      expect(
        appConfigState.maxTimeInSeconds,
        equals(60),
        reason: 'Il valore 30 viene normalizzato al minimo valido 60',
      );
      expect(
        appConfigState.maxTimeInSeconds,
        isNot(equals(90)),
        reason: 'Non deve essere convertito a 90',
      );
    });

    test('4. Il registry Flutter statico include weight_multi_block_penalty', () {
      final param = SolverMetadataRegistry.get('weight_multi_block_penalty');
      expect(
        param,
        isNotNull,
        reason:
            'weight_multi_block_penalty deve essere presente nel registry statico',
      );
      expect(param!.defaultValue, equals(-500000000));
      expect(param.min, equals(-2500000000));
      expect(param.max, equals(-50000000));
      expect(param.step, equals(25000000));
    });

    test('5. Nessuna chiave legacy finisce nel payload optimize', () async {
      late Map<String, dynamic> capturedSettings;

      when(
        mockApiService.optimizePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
        ),
      ).thenAnswer((invocation) async {
        capturedSettings =
            invocation.namedArguments[#globalSettings] as Map<String, dynamic>;
        return Result.success({'job_id': 'job-contract-5'});
      });

      when(
        mockApiService.getSettingsSchema(),
      ).thenAnswer((_) async => Result.success({'properties': {}}));
      when(mockApiService.validateIncomingPayload(any)).thenReturn(null);

      when(
        mockApiService.getJobStatus(
          any,
          lastResponse: anyNamed('lastResponse'),
        ),
      ).thenAnswer(
        (_) async => Result.success({
          'status': 'completed',
          'progress': 100,
          'schedule': [],
          'formatted_results': [],
        }),
      );

      solverState.setBackendRunning(true);
      await solverState.optimize(config: appConfigState, dataState: dataState);

      final legacyKeys = [
        'weight_tech_stability_bonus',
        'weight_parallelism_bonus',
        'weight_continuity_bonus',
        'weight_team_target_bonus',
        'threshold_medium_task_limit',
        'split_threshold',
      ];

      for (final key in legacyKeys) {
        expect(
          capturedSettings.containsKey(key),
          isFalse,
          reason: 'La chiave legacy $key non deve essere nel payload',
        );
      }
    });

    test(
      '6. SolverWeightsConfig.fromJson() normalizza i valori legacy da disco con clamp e quantizzazione step',
      () {
        final config = SolverWeightsConfig.fromJson({
          'max_time_in_seconds': 30,
          'relative_gap_limit': 0.005,
        });
        expect(
          config.maxTimeInSeconds,
          equals(60),
          reason: 'Il valore 30 da JSON viene normalizzato a 60',
        );
        expect(
          config.maxTimeInSeconds,
          isNot(equals(90)),
          reason: 'Non viene convertito a 90',
        );
        expect(
          config.relativeGapLimit,
          equals(0.005),
          reason: 'Il valore valido resta invariato',
        );

        // Quantizzazione step: max_time_in_seconds (min=60, step=60)
        final c61 = SolverWeightsConfig.fromJson({'max_time_in_seconds': 61});
        expect(c61.maxTimeInSeconds, equals(60), reason: '61 quantizzato a 60');

        final c119 = SolverWeightsConfig.fromJson({'max_time_in_seconds': 119});
        expect(
          c119.maxTimeInSeconds,
          equals(120),
          reason: '119 quantizzato a 120',
        );

        final c180 = SolverWeightsConfig.fromJson({'max_time_in_seconds': 180});
        expect(
          c180.maxTimeInSeconds,
          equals(180),
          reason: '180 già allineato resta 180',
        );

        // Quantizzazione step con step=1000: hourly_base
        final c52400 = SolverWeightsConfig.fromJson({'hourly_base': 52400});
        expect(
          c52400.hourlyBase,
          equals(52000),
          reason: '52400 quantizzato al multiplo di 1000 -> 52000',
        );

        final c52600 = SolverWeightsConfig.fromJson({'hourly_base': 52600});
        expect(
          c52600.hourlyBase,
          equals(53000),
          reason: '52600 quantizzato al multiplo di 1000 -> 53000',
        );

        // Quantizzazione step double: relative_gap_limit (min=0.0001, step=0.0005)
        final c0051 = SolverWeightsConfig.fromJson({
          'relative_gap_limit': 0.0051,
        });
        expect(
          c0051.relativeGapLimit,
          closeTo(0.005, 1e-6),
          reason: '0.0051 quantizzato a 0.005',
        );

        final c005 = SolverWeightsConfig.fromJson({
          'relative_gap_limit': 0.005,
        });
        expect(
          c005.relativeGapLimit,
          equals(0.005),
          reason: '0.005 già allineato resta 0.005',
        );
      },
    );
  });

  group('Results stale and swap guard', () {
    test('resultsStale è false all\'inizio', () {
      expect(solverState.resultsStale, isFalse);
    });

    test(
      'resultsStale diventa true su fallimento del job e blocca lo swap',
      () async {
        final taskA = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
        );
        final taskB = TaskModel(
          id: 'T2',
          wJ: 6.0,
          startDateUserJ: '2026-05-02',
        );
        dataState.loadTasks([], [taskA, taskB]);

        solverState.loadResults(
          schedule: [makeEntry('T1', 6.0), makeEntry('T2', 6.0)],
          formattedResults: [
            {'date': '2026-05-01', 'slots': []},
          ],
          config: appConfigState,
          data: dataState,
        );

        expect(solverState.resultsStale, isFalse);

        // Simula fallimento ottimizzazione
        when(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        ).thenAnswer((_) async => Result.error('Errore simulato solver'));

        solverState.setBackendRunning(true);
        await solverState.optimize(
          config: appConfigState,
          dataState: dataState,
        );

        expect(solverState.resultsStale, isTrue);

        // Tentativo di swap: deve essere rifiutato
        solverState.setSwapSource(taskA);
        final swapOk = solverState.executeSwap(
          taskB,
          appConfigState,
          dataState,
        );

        expect(swapOk, isFalse);
        expect(solverState.lastError, isNotNull);
        expect(
          solverState.lastError!.message,
          contains(
            "I risultati mostrati non corrispondono ai dati attuali (ultimo calcolo fallito). Rieseguire l'ottimizzazione prima di modificare manualmente il piano.",
          ),
        );

        // Nuovo loadResults riuscito ripristina resultsStale a false e riabilita lo swap
        when(
          mockApiService.recomputePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
            schedule: anyNamed('schedule'),
          ),
        ).thenAnswer(
          (_) async => Result.success({
            'kpis': {'saturationIndex': 50.0},
            'gantt_grid': [],
            'formatted_results': [
              {'date': '2026-05-01', 'slots': []},
            ],
          }),
        );

        solverState.loadResults(
          schedule: [makeEntry('T1', 6.0), makeEntry('T2', 6.0)],
          formattedResults: [
            {'date': '2026-05-01', 'slots': []},
          ],
          config: appConfigState,
          data: dataState,
        );

        expect(solverState.resultsStale, isFalse);
        solverState.setSwapSource(taskA);
        final swapOkAfter = solverState.executeSwap(
          taskB,
          appConfigState,
          dataState,
        );
        expect(swapOkAfter, isTrue);
      },
    );
  });
}
