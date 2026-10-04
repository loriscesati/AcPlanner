import 'dart:async';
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

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ac_planner/widgets/status_widgets.dart';
import 'package:ac_planner/services/settings_service.dart';
import 'package:ac_planner/services/job_polling_service.dart';

import 'solver_state_test.mocks.dart';

@GenerateMocks([ApiService, BackendManager, SettingsService])
void main() {
  late SolverState solverState;
  late MockApiService mockApiService;
  late MockSettingsService mockSettingsService;
  late MockBackendManager mockBackendManager;
  late AppConfigState appConfigState;
  late DataState dataState;

  setUp(() {
    mockApiService = MockApiService();
    mockSettingsService = MockSettingsService();
    mockBackendManager = MockBackendManager();

    when(mockBackendManager.initBackend(any)).thenAnswer((_) async {});
    when(mockApiService.checkHealth()).thenAnswer((_) async => Result.success(true));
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
        final swapOk = await solverState.executeSwap(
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
        final swapOkAfter = await solverState.executeSwap(
          taskB,
          appConfigState,
          dataState,
        );
        expect(swapOkAfter, isTrue);
      },
    );

    test('executeSwap mantiene piano precedente se recompute fallisce', () async {
      final taskA = TaskModel(
        id: 'T1',
        wJ: 6.0,
        startDateUserJ: '2026-05-01',
        isManualModification: false,
      );
      final taskB = TaskModel(
        id: 'T2',
        wJ: 6.0,
        startDateUserJ: '2026-05-02',
        isManualModification: false,
      );
      dataState.loadTasks([], [taskA, taskB]);

      final initialSchedule = [makeEntry('T1', 6.0), makeEntry('T2', 6.0)];
      final initialFormattedResults = [
        {'date': '2026-05-01', 'slots': []},
      ];
      final initialKpis = {
        'plannedHours': 12.0,
        'saturationIndex': 50.0,
        'completionRate': 1.0,
      };
      final initialGanttGrid = [
        {
          'date': '2026-05-01',
          'cells': [
            {'colIndex': 0, 'type': 'task', 'taskId': 'T1', 'hours': 6.0},
          ],
        },
      ];

      solverState.loadResults(
        schedule: initialSchedule,
        formattedResults: initialFormattedResults,
        config: appConfigState,
        data: dataState,
        backendKpis: initialKpis,
        backendGanttGrid: initialGanttGrid,
      );

      expect(solverState.resultsStale, isFalse);

      // Snapshot indipendente prima dello swap
      final originalDateA = taskA.startDateUserJ;
      final originalDateB = taskB.startDateUserJ;
      final originalManualA = taskA.isManualModification;
      final originalManualB = taskB.isManualModification;
      final originalSchedule = solverState.schedule!
          .map(
            (e) => ScheduleEntry(
              date: e.date,
              technicianId: e.technicianId,
              taskId: e.taskId,
              hours: e.hours,
              workingDaysNeeded: e.workingDaysNeeded,
              workingDaysPlanned: e.workingDaysPlanned,
              isCompletedReal: e.isCompletedReal,
              isCompletedSolver: e.isCompletedSolver,
              progressReal: e.progressReal,
            ),
          )
          .toList();
      final originalKpis = Map<String, dynamic>.from(
        solverState.backendKpis ?? {},
      );
      final originalGanttGrid = List<dynamic>.from(
        solverState.backendGanttGrid ?? [],
      );

      // Configurazione deterministica dell'asincronia del mock
      final recomputeCalled = Completer<void>();
      final recomputeResponse = Completer<Result<Map<String, dynamic>>>();

      when(
        mockApiService.recomputePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
          schedule: anyNamed('schedule'),
        ),
      ).thenAnswer((_) {
        if (!recomputeCalled.isCompleted) {
          recomputeCalled.complete();
        }
        return recomputeResponse.future;
      });

      // Avvio swap con task compatibili
      solverState.setSwapSource(taskA);
      final pendingSwap = solverState.executeSwap(
        taskB,
        appConfigState,
        dataState,
      );

      // Attendiamo che la richiesta HTTP verso recompute sia stata emessa
      await recomputeCalled.future;

      // Prima di completare la risposta verifichiamo che lo stato visibile sia ancora quello originale
      final preTaskA = dataState.tasks.firstWhere((t) => t.id == taskA.id);
      final preTaskB = dataState.tasks.firstWhere((t) => t.id == taskB.id);
      expect(preTaskA.startDateUserJ, equals(originalDateA));
      expect(preTaskB.startDateUserJ, equals(originalDateB));
      expect(preTaskA.isManualModification, equals(originalManualA));
      expect(preTaskB.isManualModification, equals(originalManualB));
      expect(
        solverState.schedule!.map((e) => e.taskId).toList(),
        equals(originalSchedule.map((e) => e.taskId).toList()),
      );

      // Simuliamo la risposta di fallimento del server
      recomputeResponse.complete(
        Result.error('HTTP 400: Inconsistenza ore pianificate'),
      );

      expect(await pendingSwap, isFalse);

      // Attendiamo che tutti i microtask e l'elaborazione del failure si siano conclusi
      await pumpEventQueue();

      // Controllo stato e log diagnostico
      final currentTaskA = dataState.tasks.firstWhere((t) => t.id == taskA.id);
      final currentTaskB = dataState.tasks.firstWhere((t) => t.id == taskB.id);

      final bool isRestored =
          currentTaskA.startDateUserJ == originalDateA &&
          currentTaskB.startDateUserJ == originalDateB &&
          currentTaskA.isManualModification == originalManualA &&
          currentTaskB.isManualModification == originalManualB &&
          solverState.schedule != null &&
          solverState.schedule!.length == originalSchedule.length &&
          solverState.schedule!.first.taskId == originalSchedule.first.taskId;

      debugPrint(
        '[SWAP_ATOMICITY_TEST] phase=recompute_failed '
        'state=${isRestored ? 'restored' : 'not_restored'}',
      );

      // Asserzioni di integrità e rollback transazionale:
      // 1. Le date e i flag manuali dei task devono tornare allo stato pre-swap
      expect(
        currentTaskA.startDateUserJ,
        equals(originalDateA),
        reason: 'La data del task A deve tornare a quella pre-swap',
      );
      expect(
        currentTaskB.startDateUserJ,
        equals(originalDateB),
        reason: 'La data del task B deve tornare a quella pre-swap',
      );
      expect(
        currentTaskA.isManualModification,
        equals(originalManualA),
        reason:
            'Il flag manuale del task A non deve essere alterato su fallimento',
      );
      expect(
        currentTaskB.isManualModification,
        equals(originalManualB),
        reason:
            'Il flag manuale del task B non deve essere alterato su fallimento',
      );

      // 2. Lo schedule deve coincidere esattamente con il pre-swap
      expect(
        solverState.schedule!.map((e) => e.taskId).toList(),
        equals(originalSchedule.map((e) => e.taskId).toList()),
        reason:
            'I taskId nello schedule devono essere ripristinati allo stato pre-swap',
      );

      // 3. I KPI e la griglia backend devono rimanere coerenti con il piano precedente
      expect(
        solverState.backendKpis,
        equals(originalKpis),
        reason: 'I backendKpis devono restare coerenti con il piano pre-swap',
      );
      expect(
        solverState.backendGanttGrid,
        equals(originalGanttGrid),
        reason:
            'La backendGanttGrid deve restare coerente con il piano pre-swap',
      );

      // 4. Il mock deve essere stato chiamato una volta sola
      verify(
        mockApiService.recomputePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
          schedule: anyNamed('schedule'),
        ),
      ).called(1);
    });

    test(
      'executeSwap commit positivo: nessuna mutazione prima della risposta valida, commit atomico dopo conferma',
      () async {
        final taskA = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
          isManualModification: false,
        );
        final taskB = TaskModel(
          id: 'T2',
          wJ: 6.0,
          startDateUserJ: '2026-05-02',
          isManualModification: false,
        );
        dataState.loadTasks([], [taskA, taskB]);

        final initialSchedule = [makeEntry('T1', 6.0), makeEntry('T2', 6.0)];
        final initialFormattedResults = [
          {'date': '2026-05-01', 'slots': []},
        ];
        final initialKpis = {
          'plannedHours': 12.0,
          'saturationIndex': 50.0,
          'completionRate': 1.0,
        };
        final initialGanttGrid = [
          {
            'date': '2026-05-01',
            'cells': [
              {'colIndex': 0, 'type': 'task', 'taskId': 'T1', 'hours': 6.0},
            ],
          },
        ];

        solverState.loadResults(
          schedule: initialSchedule,
          formattedResults: initialFormattedResults,
          config: appConfigState,
          data: dataState,
          backendKpis: initialKpis,
          backendGanttGrid: initialGanttGrid,
        );

        final recomputeCalled = Completer<void>();
        final recomputeResponse = Completer<Result<Map<String, dynamic>>>();

        when(
          mockApiService.recomputePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
            schedule: anyNamed('schedule'),
          ),
        ).thenAnswer((_) {
          if (!recomputeCalled.isCompleted) {
            recomputeCalled.complete();
          }
          return recomputeResponse.future;
        });

        solverState.setSwapSource(taskA);
        final pendingSwap = solverState.executeSwap(
          taskB,
          appConfigState,
          dataState,
        );

        await recomputeCalled.future;

        // Prima della risposta: zero mutazioni a DataState o schedule
        expect(
          dataState.tasks.firstWhere((t) => t.id == 'T1').startDateUserJ,
          equals('2026-05-01'),
        );
        expect(
          dataState.tasks.firstWhere((t) => t.id == 'T2').startDateUserJ,
          equals('2026-05-02'),
        );
        expect(solverState.schedule!.first.taskId, equals('T1'));

        final updatedKpis = {
          'plannedHours': 12.0,
          'saturationIndex': 65.0,
          'completionRate': 1.0,
        };
        final updatedGanttGrid = [
          {
            'date': '2026-05-01',
            'cells': [
              {'colIndex': 0, 'type': 'task', 'taskId': 'T2', 'hours': 6.0},
            ],
          },
        ];
        final updatedFormatted = [
          {
            'date': '2026-05-01',
            'slots': [
              {'taskId': 'T2', 'hours': 6.0},
            ],
          },
        ];

        recomputeResponse.complete(
          Result.success({
            'kpis': updatedKpis,
            'gantt_grid': updatedGanttGrid,
            'formatted_results': updatedFormatted,
            'schedule': [
              {
                'date': '2026-05-01',
                'technician_id': 'T1',
                'task_id': 'T2',
                'hours': 6.0,
              },
              {
                'date': '2026-05-02',
                'technician_id': 'T1',
                'task_id': 'T1',
                'hours': 6.0,
              },
            ],
          }),
        );

        final swapOutcome = await pendingSwap;
        expect(swapOutcome, isTrue);

        // Dopo risposta valida: commit atomico
        final finalTaskA = dataState.tasks.firstWhere((t) => t.id == 'T1');
        final finalTaskB = dataState.tasks.firstWhere((t) => t.id == 'T2');
        expect(finalTaskA.startDateUserJ, equals('2026-05-02'));
        expect(finalTaskA.isManualModification, isTrue);
        expect(finalTaskB.startDateUserJ, equals('2026-05-01'));
        expect(finalTaskB.isManualModification, isTrue);

        expect(solverState.schedule![0].taskId, equals('T2'));
        expect(solverState.schedule![1].taskId, equals('T1'));
        expect(solverState.backendKpis, equals(updatedKpis));
        expect(solverState.backendGanttGrid, equals(updatedGanttGrid));
        expect(solverState.formattedResults, equals(updatedFormatted));
        expect(solverState.swapSource, isNull);
      },
    );

    test(
      'executeSwap risposta obsoleta: risposta tardiva dopo caricamento nuovo scenario viene scartata e non sovrascrive',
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
          formattedResults: [],
          config: appConfigState,
          data: dataState,
          backendKpis: {'saturationIndex': 10.0},
          backendGanttGrid: [],
        );

        final recomputeCalled = Completer<void>();
        final recomputeResponse = Completer<Result<Map<String, dynamic>>>();

        when(
          mockApiService.recomputePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
            schedule: anyNamed('schedule'),
          ),
        ).thenAnswer((_) {
          if (!recomputeCalled.isCompleted) {
            recomputeCalled.complete();
          }
          return recomputeResponse.future;
        });

        // 1. Avvio swap sul piano attuale
        solverState.setSwapSource(taskA);
        final pendingSwap = solverState.executeSwap(
          taskB,
          appConfigState,
          dataState,
        );

        await recomputeCalled.future;

        // 2. Nel frattempo viene caricato un nuovo scenario
        final newScenarioSchedule = [makeEntry('NEW_TASK', 8.0)];
        final newScenarioKpis = {'saturationIndex': 99.0};
        solverState.loadResults(
          schedule: newScenarioSchedule,
          formattedResults: [],
          config: appConfigState,
          data: dataState,
          backendKpis: newScenarioKpis,
          backendGanttGrid: [],
        );

        // 3. Arriva in ritardo la risposta del vecchio swap
        recomputeResponse.complete(
          Result.success({
            'kpis': {'saturationIndex': 40.0},
            'gantt_grid': [],
            'formatted_results': [],
            'schedule': [],
          }),
        );

        final swapOutcome = await pendingSwap;
        expect(
          swapOutcome,
          isFalse,
          reason: 'La risposta obsoleta deve essere scartata',
        );

        // 4. Lo stato del nuovo scenario NON deve essere stato sovrascritto
        expect(solverState.schedule, equals(newScenarioSchedule));
        expect(solverState.backendKpis, equals(newScenarioKpis));
      },
    );

    test('executeSwap scarta risposta se cambia un task durante recompute', () async {
      final taskA = TaskModel(
        id: 'T1',
        wJ: 6.0,
        startDateUserJ: '2026-05-01',
        priorita: 5,
      );
      final taskB = TaskModel(
        id: 'T2',
        wJ: 6.0,
        startDateUserJ: '2026-05-02',
        priorita: 5,
      );
      final taskC = TaskModel(
        id: 'T3',
        wJ: 6.0,
        startDateUserJ: '2026-05-03',
        priorita: 5,
      );
      dataState.loadTasks([], [taskA, taskB, taskC]);

      final initialSchedule = [
        makeEntry('T1', 6.0),
        makeEntry('T2', 6.0),
        makeEntry('T3', 6.0),
      ];
      final initialKpis = {'plannedHours': 18.0, 'saturationIndex': 50.0};
      final initialGanttGrid = [
        {
          'date': '2026-05-01',
          'cells': [
            {'colIndex': 0, 'type': 'task', 'taskId': 'T1', 'hours': 6.0},
          ],
        },
      ];

      solverState.loadResults(
        schedule: initialSchedule,
        formattedResults: [],
        config: appConfigState,
        data: dataState,
        backendKpis: initialKpis,
        backendGanttGrid: initialGanttGrid,
      );

      final recomputeCalled = Completer<void>();
      final recomputeResponse = Completer<Result<Map<String, dynamic>>>();
      List<Map<String, dynamic>>? capturedTasksPayload;

      when(
        mockApiService.recomputePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
          schedule: anyNamed('schedule'),
        ),
      ).thenAnswer((invocation) {
        final tasksArg = invocation.namedArguments[#tasks] as List<dynamic>?;
        if (tasksArg != null) {
          capturedTasksPayload = tasksArg
              .map((t) => Map<String, dynamic>.from(t as Map))
              .toList();
        }
        if (!recomputeCalled.isCompleted) {
          recomputeCalled.complete();
        }
        return recomputeResponse.future;
      });

      // 1. Avvio swap tra T1 e T2
      solverState.setSwapSource(taskA);
      final pendingSwap = solverState.executeSwap(
        taskB,
        appConfigState,
        dataState,
      );

      // 2. Attesa deterministica ricezione richiesta dal mock
      await recomputeCalled.future;

      // 3. Verifica payload inviato per T3
      expect(capturedTasksPayload, isNotNull);
      final capturedT3 = capturedTasksPayload!.firstWhere(
        (t) => t['ID_Task'] == 'T3',
      );
      expect(capturedT3['Priorita'], equals(5));

      // 4. Modifica di T3 in DataState prima della risposta backend
      dataState.updateTaskProperty('T3', (t) => t.copyWith(priorita: 10));

      // Verifica che T3 nello stato differisca da quello inviato
      final currentT3 = dataState.tasks.firstWhere((t) => t.id == 'T3');
      expect(currentT3.priorita, equals(10));
      expect(currentT3.priorita, isNot(equals(capturedT3['Priorita'])));

      // Verifica che lo schedule non sia stato alterato nel frattempo
      expect(solverState.schedule, equals(initialSchedule));

      // 5. Completamento mock con risposta formalmente valida per il vecchio payload
      recomputeResponse.complete(
        Result.success({
          'kpis': {'saturationIndex': 80.0, 'plannedHours': 18.0},
          'gantt_grid': [
            {
              'date': '2026-05-01',
              'cells': [
                {'colIndex': 0, 'type': 'task', 'taskId': 'T2', 'hours': 6.0},
              ],
            },
          ],
          'formatted_results': [
            {
              'date': '2026-05-01',
              'slots': [
                {'taskId': 'T2', 'hours': 6.0},
              ],
            },
          ],
        }),
      );

      final swapOutcome = await pendingSwap;

      debugPrint(
        '[SWAP_STALE_INPUT_TEST] changed=data_task request_seen=true response=success commit=$swapOutcome',
      );

      // 6. Aspettative: la risposta deve essere scartata
      expect(
        swapOutcome,
        isFalse,
        reason:
            'La risposta deve essere scartata perché i dati dei task sono cambiati durante recompute',
      );

      // T1 e T2 non devono essere stati scambiati
      final finalT1 = dataState.tasks.firstWhere((t) => t.id == 'T1');
      final finalT2 = dataState.tasks.firstWhere((t) => t.id == 'T2');
      expect(finalT1.startDateUserJ, equals('2026-05-01'));
      expect(finalT2.startDateUserJ, equals('2026-05-02'));

      // La modifica a T3 deve essere preservata
      final finalT3 = dataState.tasks.firstWhere((t) => t.id == 'T3');
      expect(finalT3.priorita, equals(10));

      // Schedule, KPI e griglia non devono essere sovrascritti dai dati vecchi
      expect(solverState.schedule, equals(initialSchedule));
      expect(solverState.backendKpis, equals(initialKpis));
      expect(solverState.backendGanttGrid, equals(initialGanttGrid));
    });

    test(
      'executeSwap scarta risposta se cambiano i settings durante recompute',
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

        final initialSchedule = [makeEntry('T1', 6.0), makeEntry('T2', 6.0)];
        final initialKpis = {'plannedHours': 12.0, 'saturationIndex': 50.0};
        final initialGanttGrid = [
          {
            'date': '2026-05-01',
            'cells': [
              {'colIndex': 0, 'type': 'task', 'taskId': 'T1', 'hours': 6.0},
            ],
          },
        ];

        solverState.loadResults(
          schedule: initialSchedule,
          formattedResults: [],
          config: appConfigState,
          data: dataState,
          backendKpis: initialKpis,
          backendGanttGrid: initialGanttGrid,
        );

        final recomputeCalled = Completer<void>();
        final recomputeResponse = Completer<Result<Map<String, dynamic>>>();

        when(
          mockApiService.recomputePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
            schedule: anyNamed('schedule'),
          ),
        ).thenAnswer((_) {
          if (!recomputeCalled.isCompleted) {
            recomputeCalled.complete();
          }
          return recomputeResponse.future;
        });

        // 1. Avvio swap tra T1 e T2
        solverState.setSwapSource(taskA);
        final pendingSwap = solverState.executeSwap(
          taskB,
          appConfigState,
          dataState,
        );

        await recomputeCalled.future;

        // 2. Modifica settings (hMax) mentre HTTP è pendente
        appConfigState.setHMax(8.0);

        // 3. Completamento mock con risposta positiva per il vecchio payload
        recomputeResponse.complete(
          Result.success({
            'kpis': {'saturationIndex': 80.0, 'plannedHours': 12.0},
            'gantt_grid': [
              {
                'date': '2026-05-01',
                'cells': [
                  {'colIndex': 0, 'type': 'task', 'taskId': 'T2', 'hours': 6.0},
                ],
              },
            ],
            'formatted_results': [
              {
                'date': '2026-05-01',
                'slots': [
                  {'taskId': 'T2', 'hours': 6.0},
                ],
              },
            ],
          }),
        );

        final swapOutcome = await pendingSwap;

        expect(
          swapOutcome,
          isFalse,
          reason:
              'La risposta deve essere scartata perché i settings sono cambiati durante recompute',
        );

        // T1 e T2 non devono essere stati scambiati
        final finalT1 = dataState.tasks.firstWhere((t) => t.id == 'T1');
        final finalT2 = dataState.tasks.firstWhere((t) => t.id == 'T2');
        expect(finalT1.startDateUserJ, equals('2026-05-01'));
        expect(finalT2.startDateUserJ, equals('2026-05-02'));

        // Schedule e KPI non sovrascritti
        expect(solverState.schedule, equals(initialSchedule));
        expect(solverState.backendKpis, equals(initialKpis));
        expect(solverState.backendGanttGrid, equals(initialGanttGrid));
      },
    );
  });

  group('recomputeKPIsFromServer return contract', () {
    test(
      'recomputeKPIsFromServer ritorna false su Result.error del backend e non altera lo stato',
      () async {
        final taskA = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
        );
        dataState.loadTasks([], [taskA]);

        final initialSchedule = [makeEntry('T1', 6.0)];
        final initialFormattedResults = [
          {'date': '2026-05-01', 'slots': []},
        ];
        final initialKpis = {'plannedHours': 6.0, 'saturationIndex': 50.0};
        final initialGanttGrid = [
          {
            'date': '2026-05-01',
            'cells': [
              {'colIndex': 0, 'type': 'task', 'taskId': 'T1', 'hours': 6.0},
            ],
          },
        ];

        solverState.loadResults(
          schedule: initialSchedule,
          formattedResults: initialFormattedResults,
          config: appConfigState,
          data: dataState,
          backendKpis: initialKpis,
          backendGanttGrid: initialGanttGrid,
        );

        when(
          mockApiService.recomputePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
            schedule: anyNamed('schedule'),
          ),
        ).thenAnswer(
          (_) async => Result.error('HTTP 500: Errore simulato backend'),
        );

        final outcome = await solverState.recomputeKPIsFromServer(
          appConfigState,
          dataState,
        );

        expect(
          outcome,
          isFalse,
          reason: 'Su Result.error deve ritornare false',
        );
        expect(solverState.backendKpis, equals(initialKpis));
        expect(solverState.backendGanttGrid, equals(initialGanttGrid));
        expect(solverState.formattedResults, equals(initialFormattedResults));
      },
    );

    test(
      'recomputeKPIsFromServer ritorna true e aggiorna i risultati su Result.success valido',
      () async {
        final taskA = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
        );
        dataState.loadTasks([], [taskA]);

        final initialSchedule = [makeEntry('T1', 6.0)];
        final initialFormattedResults = [
          {'date': '2026-05-01', 'slots': []},
        ];
        final initialKpis = {'plannedHours': 6.0, 'saturationIndex': 50.0};
        final initialGanttGrid = [
          {
            'date': '2026-05-01',
            'cells': [
              {'colIndex': 0, 'type': 'task', 'taskId': 'T1', 'hours': 6.0},
            ],
          },
        ];

        solverState.loadResults(
          schedule: initialSchedule,
          formattedResults: initialFormattedResults,
          config: appConfigState,
          data: dataState,
          backendKpis: initialKpis,
          backendGanttGrid: initialGanttGrid,
        );

        final updatedKpis = {
          'plannedHours': 6.0,
          'saturationIndex': 80.0,
          'completionRate': 1.0,
        };
        final updatedGanttGrid = [
          {
            'date': '2026-05-01',
            'cells': [
              {'colIndex': 0, 'type': 'task', 'taskId': 'T1', 'hours': 6.0},
              {'colIndex': 1, 'type': 'idle'},
            ],
          },
        ];
        final updatedFormatted = [
          {
            'date': '2026-05-01',
            'slots': [
              {'taskId': 'T1', 'hours': 6.0},
            ],
          },
        ];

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
            'kpis': updatedKpis,
            'gantt_grid': updatedGanttGrid,
            'formatted_results': updatedFormatted,
          }),
        );

        final outcome = await solverState.recomputeKPIsFromServer(
          appConfigState,
          dataState,
        );

        expect(
          outcome,
          isTrue,
          reason: 'Su Result.success valido deve ritornare true',
        );
        expect(solverState.backendKpis, equals(updatedKpis));
        expect(solverState.backendGanttGrid, equals(updatedGanttGrid));
        expect(solverState.formattedResults, equals(updatedFormatted));
      },
    );
  });

  // -----------------------------------------------------------------------
  // Deferred Gantt update after stand-by toggle
  // -----------------------------------------------------------------------
  //
  // Contratto verificato:
  //   Quando l'utente toglie/rimette in stand-by una divisione, il flag
  //   isStandby nel DataState cambia immediatamente, ma il risultato Gantt
  //   (formattedResults / backendGanttGrid) resta invariato finché non viene
  //   avviata esplicitamente una nuova ottimizzazione.
  //
  //   Il backend (preprocessor.py) è responsabile di filtrare i cantieri
  //   con Is_Standby=true; il payload Flutter li include sempre tutti con
  //   il flag aggiornato.
  // -----------------------------------------------------------------------
  group('Deferred Gantt update after stand-by toggle', () {
    late List<Map<String, dynamic>> capturedTasksPayloads;
    late int optimizeCalls;

    // Contatori e stato condiviso per il gruppo
    setUp(() {
      capturedTasksPayloads = [];
      optimizeCalls = 0;
    });

    test(
      'stand-by toggle modifica i dati editabili subito, il Gantt cambia solo dopo ottimizzazione esplicita',
      () async {
        // -- Fixture: divisione A attiva, divisione B in stand-by,
        //    Gantt iniziale riconoscibile con A schedulata.
        final divA = TaskModel(
          id: 'DIV_A',
          wJ: 12.0,
          startDateUserJ: '2026-06-01',
          isStandby: false,
        );
        final divB = TaskModel(
          id: 'DIV_B',
          wJ: 8.0,
          startDateUserJ: '2026-06-03',
          isStandby: true,
        );
        dataState.loadTasks([], [divA, divB]);

        final initialSchedule = [
          ScheduleEntry(
            date: DateTime(2026, 6, 2),
            technicianId: 'T1',
            taskId: 'DIV_A',
            hours: 6.0,
          ),
          ScheduleEntry(
            date: DateTime(2026, 6, 3),
            technicianId: 'T1',
            taskId: 'DIV_A',
            hours: 6.0,
          ),
        ];

        // formattedResults.slots.length == NMax (4); null = slot vuoto
        final initialFormattedResults = <Map<String, dynamic>>[
          {
            'date': '2026-06-02',
            'slots': [
              {'taskId': 'DIV_A', 'hours': 6.0},
              null,
              null,
              null,
            ],
          },
          {
            'date': '2026-06-03',
            'slots': [
              {'taskId': 'DIV_A', 'hours': 6.0},
              null,
              null,
              null,
            ],
          },
        ];
        final initialKpis = <String, dynamic>{
          'plannedHours': 12.0,
          'saturationIndex': 40.0,
          'completionRate': 0.5,
        };
        final initialGanttGrid = <dynamic>[
          {
            'date': '2026-06-02',
            'cells': [
              {'colIndex': 0, 'type': 'task', 'taskId': 'DIV_A', 'hours': 6.0},
            ],
          },
        ];

        solverState.loadResults(
          schedule: initialSchedule,
          formattedResults: initialFormattedResults,
          config: appConfigState,
          data: dataState,
          backendKpis: initialKpis,
          backendGanttGrid: initialGanttGrid,
        );

        // Snapshot del Gantt iniziale per confronto identità
        final ganttBefore = solverState.formattedResults;
        final ganttGridBefore = solverState.backendGanttGrid;

        // Precondizione: B è in stand-by
        expect(
          dataState.tasks.firstWhere((t) => t.id == 'DIV_B').isStandby,
          isTrue,
          reason: 'Precondizione: DIV_B deve essere in stand-by',
        );

        // =====================================================================
        // FASE 1: Disattivare lo stand-by di B (via il percorso reale della UI)
        // =====================================================================
        debugPrint(
          '[B_GANTT_DEFERRED] phase=toggle standby=false '
          'optimize_calls=$optimizeCalls gantt=previous',
        );

        dataState.updateTaskProperty(
          'DIV_B',
          (t) => t.copyWith(isStandby: false, isManualModification: true),
        );

        // B non è più in stand-by nei dati editabili
        final bAfterToggleOff = dataState.tasks.firstWhere(
          (t) => t.id == 'DIV_B',
        );
        expect(
          bAfterToggleOff.isStandby,
          isFalse,
          reason: 'Dopo toggle, DIV_B deve essere attiva nei dati editabili',
        );
        expect(
          bAfterToggleOff.isManualModification,
          isTrue,
          reason:
              'Il flag isManualModification deve essere impostato dal toggle',
        );

        // Nessuna ottimizzazione implicita è partita
        verifyNever(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        );

        // Il Gantt precedente è ancora invariato (identità referenziale)
        expect(
          identical(solverState.formattedResults, ganttBefore),
          isTrue,
          reason:
              'Il Gantt (formattedResults) non deve cambiare dopo un semplice toggle',
        );
        expect(
          identical(solverState.backendGanttGrid, ganttGridBefore),
          isTrue,
          reason:
              'La backendGanttGrid non deve cambiare dopo un semplice toggle',
        );

        debugPrint(
          '[B_GANTT_DEFERRED] phase=toggle standby=false '
          'optimize_calls=0 gantt=previous',
        );

        // =====================================================================
        // FASE 2: Avviare esplicitamente una nuova ottimizzazione
        // =====================================================================
        // Mock deterministico: catturiamo il payload e completiamo con risultato nuovo
        final optimizeCalled = Completer<void>();

        when(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        ).thenAnswer((invocation) async {
          optimizeCalls++;
          final tasks =
              invocation.namedArguments[#tasks] as List<Map<String, dynamic>>;
          capturedTasksPayloads = tasks;
          if (!optimizeCalled.isCompleted) {
            optimizeCalled.complete();
          }
          return Result.success({'job_id': 'job-gantt-deferred-1'});
        });

        when(
          mockApiService.getSettingsSchema(),
        ).thenAnswer((_) async => Result.success({'properties': {}}));
        when(mockApiService.validateIncomingPayload(any)).thenReturn(null);
        when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);

        // Risultato aggiornato che include B nel Gantt
        final updatedFormattedResults = <Map<String, dynamic>>[
          {
            'date': '2026-06-02',
            'slots': [
              {'taskId': 'DIV_A', 'hours': 6.0},
              {'taskId': 'DIV_B', 'hours': 4.0},
              null,
              null,
            ],
          },
          {
            'date': '2026-06-03',
            'slots': [
              {'taskId': 'DIV_A', 'hours': 6.0},
              {'taskId': 'DIV_B', 'hours': 4.0},
              null,
              null,
            ],
          },
        ];

        when(
          mockApiService.getJobStatus(
            any,
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer(
          (_) async => Result.success({
            'status': 'completed',
            'progress': 100,
            'schedule': [
              {
                'date': '2026-06-02',
                'technician_id': 'T1',
                'task_id': 'DIV_A',
                'hours': 6.0,
              },
              {
                'date': '2026-06-02',
                'technician_id': 'T1',
                'task_id': 'DIV_B',
                'hours': 4.0,
              },
              {
                'date': '2026-06-03',
                'technician_id': 'T1',
                'task_id': 'DIV_A',
                'hours': 6.0,
              },
              {
                'date': '2026-06-03',
                'technician_id': 'T1',
                'task_id': 'DIV_B',
                'hours': 4.0,
              },
            ],
            'formatted_results': updatedFormattedResults,
            'kpis': {
              'plannedHours': 20.0,
              'saturationIndex': 70.0,
              'completionRate': 1.0,
            },
            'gantt_grid': [
              {
                'date': '2026-06-02',
                'cells': [
                  {
                    'colIndex': 0,
                    'type': 'task',
                    'taskId': 'DIV_A',
                    'hours': 6.0,
                  },
                  {
                    'colIndex': 1,
                    'type': 'task',
                    'taskId': 'DIV_B',
                    'hours': 4.0,
                  },
                ],
              },
            ],
          }),
        );

        // Verifica che il Gantt NON sia ancora cambiato prima di optimize
        expect(
          solverState.formattedResults,
          equals(initialFormattedResults),
          reason:
              'Prima di optimize, il Gantt deve essere ancora quello iniziale',
        );

        solverState.setBackendRunning(true);
        final optimizeResult = await solverState.optimize(
          config: appConfigState,
          dataState: dataState,
        );

        // Attendiamo polling e risultati
        await Future.delayed(const Duration(milliseconds: 600));

        debugPrint(
          '[B_GANTT_DEFERRED] phase=optimize standby=false '
          'optimize_calls=$optimizeCalls gantt=updated',
        );

        expect(optimizeResult, isTrue);
        expect(optimizeCalls, equals(1));

        // B risulta attiva (isStandby=false) nel payload inviato al backend
        final capturedB = capturedTasksPayloads.firstWhere(
          (t) => t['ID_Task'] == 'DIV_B',
        );
        expect(
          capturedB['IsStandby'],
          isFalse,
          reason: 'DIV_B deve avere IsStandby=false nel payload di optimize',
        );

        // Il Gantt adesso è aggiornato con il risultato che include B
        expect(
          solverState.formattedResults,
          equals(updatedFormattedResults),
          reason:
              'Dopo optimize, il Gantt deve essere aggiornato con il nuovo risultato',
        );
        expect(
          solverState.formattedResults,
          isNot(equals(initialFormattedResults)),
          reason: 'Il Gantt aggiornato deve differire da quello iniziale',
        );

        // Snapshot del Gantt dopo la prima ottimizzazione
        final ganttAfterFirstOptimize = solverState.formattedResults;
        final ganttGridAfterFirstOptimize = solverState.backendGanttGrid;

        // =====================================================================
        // FASE 3: Riattivare lo stand-by di B
        // =====================================================================
        debugPrint(
          '[B_GANTT_DEFERRED] phase=toggle standby=true '
          'optimize_calls=$optimizeCalls gantt=previous',
        );

        // Reset contatore chiamate di optimize per la fase 3
        final preToggleOptimizeCalls = optimizeCalls;

        dataState.updateTaskProperty(
          'DIV_B',
          (t) => t.copyWith(isStandby: true, isManualModification: true),
        );

        final bAfterToggleOn = dataState.tasks.firstWhere(
          (t) => t.id == 'DIV_B',
        );
        expect(
          bAfterToggleOn.isStandby,
          isTrue,
          reason: 'Dopo re-toggle, DIV_B deve essere in stand-by',
        );

        // Nessuna nuova ottimizzazione implicita
        expect(
          optimizeCalls,
          equals(preToggleOptimizeCalls),
          reason: 'Nessuna ottimizzazione implicita dopo re-toggle stand-by',
        );

        // Il Gantt resta quello dell'ultima ottimizzazione
        expect(
          identical(solverState.formattedResults, ganttAfterFirstOptimize),
          isTrue,
          reason: 'Il Gantt non deve cambiare dopo re-toggle stand-by',
        );
        expect(
          identical(solverState.backendGanttGrid, ganttGridAfterFirstOptimize),
          isTrue,
          reason: 'La ganttGrid non deve cambiare dopo re-toggle stand-by',
        );

        debugPrint(
          '[B_GANTT_DEFERRED] phase=toggle standby=true '
          'optimize_calls=$optimizeCalls gantt=previous',
        );

        // =====================================================================
        // FASE 4: Seconda ottimizzazione — B in stand-by, il backend la esclude
        // =====================================================================
        // Il confine reale è: Flutter invia B con IsStandby=true nel payload,
        // il backend preprocessor la filtra e non la assegna.
        final optimize2Called = Completer<void>();
        late List<Map<String, dynamic>> capturedTasks2;

        when(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        ).thenAnswer((invocation) async {
          optimizeCalls++;
          capturedTasks2 =
              invocation.namedArguments[#tasks] as List<Map<String, dynamic>>;
          if (!optimize2Called.isCompleted) {
            optimize2Called.complete();
          }
          return Result.success({'job_id': 'job-gantt-deferred-2'});
        });

        // Risultato senza B (backend l'ha esclusa come stand-by)
        final afterStandbyFormattedResults = <Map<String, dynamic>>[
          {
            'date': '2026-06-02',
            'slots': [
              {'taskId': 'DIV_A', 'hours': 6.0},
              null,
              null,
              null,
            ],
          },
          {
            'date': '2026-06-03',
            'slots': [
              {'taskId': 'DIV_A', 'hours': 6.0},
              null,
              null,
              null,
            ],
          },
        ];

        when(
          mockApiService.getJobStatus(
            any,
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer(
          (_) async => Result.success({
            'status': 'completed',
            'progress': 100,
            'schedule': [
              {
                'date': '2026-06-02',
                'technician_id': 'T1',
                'task_id': 'DIV_A',
                'hours': 6.0,
              },
              {
                'date': '2026-06-03',
                'technician_id': 'T1',
                'task_id': 'DIV_A',
                'hours': 6.0,
              },
            ],
            'formatted_results': afterStandbyFormattedResults,
            'kpis': {
              'plannedHours': 12.0,
              'saturationIndex': 40.0,
              'completionRate': 0.5,
            },
            'gantt_grid': [
              {
                'date': '2026-06-02',
                'cells': [
                  {
                    'colIndex': 0,
                    'type': 'task',
                    'taskId': 'DIV_A',
                    'hours': 6.0,
                  },
                ],
              },
            ],
          }),
        );

        final optimize2Result = await solverState.optimize(
          config: appConfigState,
          dataState: dataState,
        );

        await Future.delayed(const Duration(milliseconds: 600));

        debugPrint(
          '[B_GANTT_DEFERRED] phase=optimize standby=true '
          'optimize_calls=$optimizeCalls gantt=updated',
        );

        expect(optimize2Result, isTrue);
        expect(optimizeCalls, equals(2));

        // B è nel payload con IsStandby=true (il backend la filtra)
        final captured2B = capturedTasks2.firstWhere(
          (t) => t['ID_Task'] == 'DIV_B',
        );
        expect(
          captured2B['IsStandby'],
          isTrue,
          reason:
              'DIV_B deve avere IsStandby=true nel payload, il backend la esclude',
        );

        // Il Gantt si è aggiornato: B non è più presente (backend l'ha esclusa)
        expect(
          solverState.formattedResults,
          equals(afterStandbyFormattedResults),
          reason:
              'Dopo ottimizzazione con B in stand-by, il Gantt deve riflettere solo A',
        );
        expect(
          solverState.formattedResults,
          isNot(equals(updatedFormattedResults)),
          reason:
              'Il Gantt dopo la seconda ottimizzazione deve differire da quello con B attiva',
        );
      },
    );
  });

  group('JobPollingService timeout characterization', () {
    test(
      'startPolling alla deadline esegue una lettura finale prima del timeout e recupera risultato completed',
      () async {
        var statusReads = 0;
        var currentElapsed = const Duration(seconds: 10);

        when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);

        final validTerminalPayload = {
          'status': 'completed',
          'progress': 100,
          'gap': 0.0,
          'kpis': {
            'plannedHours': 10.0,
            'theoreticalCapacity': 20.0,
            'saturationIndex': 50.0,
            'completionRate': 100.0,
            'completedTasks': 1,
            'totalProjects': 1,
            'vansAvailable': 2.0,
            'vansTotal': 2,
            'vansUtilization': 50.0,
            'warningMezzi': false,
            'isCapacityZero': false,
            'isTaskTotalZero': false,
            'totalNeededDays': 1,
            'totalPlannedDays': 1,
          },
          'gantt_grid': [],
          'schedule': [],
          'formatted_results': [],
        };

        when(
          mockApiService.getJobStatus(
            'job_final_read_test',
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer((_) async {
          statusReads++;
          if (statusReads == 1) {
            currentElapsed = const Duration(seconds: 305);
            return Result.success({
              'status': 'processing',
              'progress': 40,
              'gap': 0.15,
            });
          } else {
            return Result.success(validTerminalPayload);
          }
        });

        final pollingService = JobPollingService(
          mockApiService,
          elapsedProvider: () => currentElapsed,
        );

        final events = <JobPollEvent>[];
        await for (final event in pollingService.startPolling(
          'job_final_read_test',
          isOptimizing: () => true,
        )) {
          events.add(event);
        }

        final finalEvent = events.isNotEmpty ? events.last : null;

        debugPrint(
          '[POLL_FINAL_READ_CONTRACT]\n'
          'elapsed_s=${currentElapsed.inSeconds}\n'
          'status_reads=$statusReads\n'
          'final_event=${finalEvent?.type}',
        );

        // Contratto desiderato: 2 letture di stato e completamento valido, invece del timeout a 1 lettura
        expect(statusReads, equals(2));
        verify(
          mockApiService.getJobStatus(
            'job_final_read_test',
            lastResponse: anyNamed('lastResponse'),
          ),
        ).called(2);

        expect(finalEvent?.type, equals(JobPollEventType.completed));
        expect(
          events.any((e) => e.type == JobPollEventType.error),
          isFalse,
          reason: 'Non deve essere emesso alcun errore di timeout se la lettura finale completa il job',
        );
      },
    );

    test(
      'startPolling con timeout esplicito 360s continua polling a 305s ed emette completed su risposta terminale valida',
      () async {
        var statusReads = 0;
        var currentElapsed = const Duration(seconds: 10);

        when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);

        final validTerminalPayload = {
          'status': 'completed',
          'progress': 100,
          'gap': 0.0,
          'kpis': {
            'plannedHours': 10.0,
            'theoreticalCapacity': 20.0,
            'saturationIndex': 50.0,
            'completionRate': 100.0,
            'completedTasks': 1,
            'totalProjects': 1,
            'vansAvailable': 2.0,
            'vansTotal': 2,
            'vansUtilization': 50.0,
            'warningMezzi': false,
            'isCapacityZero': false,
            'isTaskTotalZero': false,
            'totalNeededDays': 1,
            'totalPlannedDays': 1,
          },
          'gantt_grid': [],
          'schedule': [],
          'formatted_results': [],
        };

        when(
          mockApiService.getJobStatus(
            'job_360_test',
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer((_) async {
          statusReads++;
          if (statusReads == 1) {
            currentElapsed = const Duration(seconds: 305);
            return Result.success({
              'status': 'processing',
              'progress': 40,
              'gap': 0.15,
            });
          } else {
            return Result.success(validTerminalPayload);
          }
        });

        final pollingService = JobPollingService(
          mockApiService,
          elapsedProvider: () => currentElapsed,
        );

        final events = <JobPollEvent>[];
        await for (final event in pollingService.startPolling(
          'job_360_test',
          isOptimizing: () => true,
          timeout: const Duration(seconds: 360),
        )) {
          events.add(event);
        }

        expect(statusReads, equals(2));
        verify(
          mockApiService.getJobStatus(
            'job_360_test',
            lastResponse: anyNamed('lastResponse'),
          ),
        ).called(2);

        expect(events.length, equals(3));
        expect(events[0].type, equals(JobPollEventType.progress));
        expect(events[0].elapsed, equals(const Duration(seconds: 10)));

        expect(events[1].type, equals(JobPollEventType.progress));
        expect(events[1].elapsed, equals(const Duration(seconds: 305)));

        final finalEvent = events.last;
        expect(finalEvent.type, equals(JobPollEventType.completed));
        expect(finalEvent.elapsed, equals(const Duration(seconds: 305)));
        expect(finalEvent.data?['status'], equals('completed'));
        expect(
          events.any((e) => e.type == JobPollEventType.error),
          isFalse,
          reason: 'Non deve essere emesso alcun errore di timeout a 305s',
        );

        debugPrint(
          '[POLL_EXPLICIT_BUDGET]\n'
          'budget_s=360\n'
          'elapsed_s=${finalEvent.elapsed.inSeconds}\n'
          'status_reads=$statusReads\n'
          'final_event=${finalEvent.type}',
        );
      },
    );

    test(
      'optimize() usa il budget max_time_in_seconds della snapshot inviata anche se config viene mutata durante il polling',
      () async {
        appConfigState.updateWeights(
          appConfigState.weightsConfig.copyWith(
            newValues: {'max_time_in_seconds': 360},
          ),
        );
        var currentElapsed = const Duration(seconds: 10);
        var statusReads = 0;
        Map<String, dynamic>? capturedGlobalSettings;

        when(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        ).thenAnswer((invocation) async {
          capturedGlobalSettings = invocation.namedArguments[const Symbol('globalSettings')] as Map<String, dynamic>?;
          return Result.success({'job_id': 'job-snapshot-contract-123'});
        });

        when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);

        final validTerminalPayload = {
          'status': 'completed',
          'progress': 100,
          'gap': 0.0,
          'kpis': {
            'plannedHours': 10.0,
            'theoreticalCapacity': 20.0,
            'saturationIndex': 50.0,
            'completionRate': 100.0,
            'completedTasks': 1,
            'totalProjects': 1,
            'vansAvailable': 2.0,
            'vansTotal': 2,
            'vansUtilization': 50.0,
            'warningMezzi': false,
            'isCapacityZero': false,
            'isTaskTotalZero': false,
            'totalNeededDays': 1,
            'totalPlannedDays': 1,
          },
          'gantt_grid': [],
          'schedule': [],
          'formatted_results': [],
        };

        when(
          mockApiService.getJobStatus(
            'job-snapshot-contract-123',
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer((_) async {
          statusReads++;
          if (statusReads == 1) {
            // Dopo il primo tick, mutiamo la configurazione a 60s e avanziamo l'elapsed a 305s
            appConfigState.updateWeights(
              appConfigState.weightsConfig.copyWith(
                newValues: {'max_time_in_seconds': 60},
              ),
            );
            currentElapsed = const Duration(seconds: 305);
            return Result.success({
              'status': 'processing',
              'progress': 50,
              'gap': 0.12,
            });
          } else {
            return Result.success(validTerminalPayload);
          }
        });

        final customSolverState = SolverState(
          apiService: mockApiService,
          pollingElapsedProvider: () => currentElapsed,
        );
        customSolverState.setBackendRunning(true);

        final optimizeResult = await customSolverState.optimize(
          config: appConfigState,
          dataState: dataState,
        );

        expect(optimizeResult, isTrue);

        // Attesa breve per consentire al polling di completare i tick
        await Future.delayed(const Duration(milliseconds: 600));

        expect(capturedGlobalSettings?['max_time_in_seconds'], equals(360));
        expect(appConfigState.maxTimeInSeconds, equals(60));
        expect(statusReads, equals(2));
        expect(customSolverState.lastError, isNull);
        expect(customSolverState.jobStatus, equals(JobStatus.completed));
        expect(customSolverState.isOptimizing, isFalse);

        debugPrint(
          '[POLL_SNAPSHOT_CONTRACT]\n'
          'sent_solver_s=${capturedGlobalSettings?['max_time_in_seconds']}\n'
          'mutated_config_s=${appConfigState.maxTimeInSeconds}\n'
          'elapsed_s=${currentElapsed.inSeconds}\n'
          'status_reads=$statusReads\n'
          'final_status=${customSolverState.jobStatus.name}',
        );
      },
    );

    test(
      'startPolling alla deadline con completamento tardivo backend (dopo risposta processing della lettura finale) emette timeout e non recupera il job',
      () async {
        var statusReads = 0;
        var currentElapsed = const Duration(seconds: 10);
        var backendStatus = 'processing';

        when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);

        when(
          mockApiService.getJobStatus(
            'job_late_done_test',
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer((_) async {
          statusReads++;
          if (statusReads == 1) {
            currentElapsed = const Duration(seconds: 305);
            return Result.success({
              'status': 'processing',
              'progress': 40,
              'gap': 0.15,
            });
          } else {
            // Lettura finale alla deadline: il backend risponde ancora processing
            return Result.success({
              'status': 'processing',
              'progress': 95,
              'gap': 0.02,
            });
          }
        });

        final pollingService = JobPollingService(
          mockApiService,
          elapsedProvider: () => currentElapsed,
        );

        final events = <JobPollEvent>[];
        await for (final event in pollingService.startPolling(
          'job_late_done_test',
          isOptimizing: () => true,
        )) {
          events.add(event);
        }

        // Solo DOPO che la lettura finale ha risposto e lo stream e' terminato, il backend passa a done
        backendStatus = 'done';

        final terminalEvents = events.where((e) =>
            e.type == JobPollEventType.completed ||
            e.type == JobPollEventType.failed ||
            e.type == JobPollEventType.infeasible ||
            e.type == JobPollEventType.error).toList();

        final finalEvent = events.isNotEmpty ? events.last : null;

        debugPrint(
          '[POLL_LATE_DONE_CONTRACT]\n'
          'status_reads=$statusReads\n'
          'terminal_events=${terminalEvents.length}\n'
          'final_event=${finalEvent?.type}\n'
          'backend_after_final_get=$backendStatus',
        );

        // Asserzioni di contratto:
        // 1. Esattamente 2 letture di stato effettuate (tick 1 e lettura finale)
        expect(statusReads, equals(2));
        verify(
          mockApiService.getJobStatus(
            'job_late_done_test',
            lastResponse: anyNamed('lastResponse'),
          ),
        ).called(2);

        // 2. Esattamente un solo evento terminale emesso, di tipo error (Timeout)
        expect(terminalEvents.length, equals(1));
        expect(finalEvent?.type, equals(JobPollEventType.error));
        expect(finalEvent?.failure?.message, equals("Timeout: L'ottimizzazione sta impiegando troppo tempo."));
        expect(finalEvent?.failure?.kind, equals(FailureKind.localPollingTimeout));

        // 3. Nessun evento completed emesso
        expect(
          events.any((e) => e.type == JobPollEventType.completed),
          isFalse,
          reason: 'Il job passato a done tardivamente non deve essere considerato completato dal polling gia chiuso',
        );
      },
    );
  });

  group('SolverState recoverCurrentJob', () {
    final validTerminalPayload = {
      'status': 'completed',
      'progress': 100,
      'gap': 0.0,
      'kpis': {
        'plannedHours': 10.0,
        'theoreticalCapacity': 20.0,
        'saturationIndex': 50.0,
        'completionRate': 100.0,
        'completedTasks': 1,
        'totalProjects': 1,
        'vansAvailable': 2.0,
        'vansTotal': 2,
        'vansUtilization': 50.0,
        'warningMezzi': false,
        'isCapacityZero': false,
        'isTaskTotalZero': false,
        'totalNeededDays': 1,
        'totalPlannedDays': 1,
      },
      'gantt_grid': [],
      'schedule': [
        {
          'task_id': 'T1',
          'date': '2026-05-04',
          'technician_id': 'Tech1',
          'hours': 8.0,
        }
      ],
      'formatted_results': [
        {
          'date': '2026-05-04',
          'slots': [
            {'task_id': 'T1', 'hours': 8.0}
          ]
        }
      ],
    };

    test('recoverCurrentJob recupera done tardivo senza nuova POST', () async {
      when(
        mockApiService.optimizePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
        ),
      ).thenAnswer((_) async => Result.success({'job_id': 'job-recover-done-123'}));

      when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);
      when(mockApiService.validateIncomingPayload(any)).thenReturn(null);

      var elapsed = const Duration(seconds: 10);
      var getReads = 0;

      when(
        mockApiService.getJobStatus(
          'job-recover-done-123',
          lastResponse: anyNamed('lastResponse'),
        ),
      ).thenAnswer((_) async {
        getReads++;
        if (getReads == 1) {
          // Polling tick 1: processing
          elapsed = const Duration(seconds: 305);
          return Result.success({'status': 'processing', 'progress': 50});
        } else if (getReads == 2) {
          // Polling final read: processing (timeout)
          return Result.success({'status': 'processing', 'progress': 95});
        } else {
          // Recovery manual GET: backend completed
          return Result.success(validTerminalPayload);
        }
      });

      final customSolverState = SolverState(
        apiService: mockApiService,
        pollingElapsedProvider: () => elapsed,
      );
      customSolverState.setBackendRunning(true);

      // 1. Iniziamo l'ottimizzazione che andra in timeout
      final optimizeFuture = customSolverState.optimize(
        config: appConfigState,
        dataState: dataState,
      );
      await Future.delayed(const Duration(milliseconds: 600));
      await optimizeFuture;

      expect(customSolverState.jobStatus, equals(JobStatus.failed));
      expect(customSolverState.lastError?.message, contains('Timeout'));
      expect(customSolverState.jobId, equals('job-recover-done-123'));
      expect(getReads, equals(2));

      // Reset mock per verificare la sola fase di recovery
      clearInteractions(mockApiService);
      when(mockApiService.validateIncomingPayload(any)).thenReturn(null);
      when(
        mockApiService.getJobStatus(
          'job-recover-done-123',
          lastResponse: anyNamed('lastResponse'),
        ),
      ).thenAnswer((_) async {
        getReads++;
        return Result.success(validTerminalPayload);
      });

      // 2. Chiamata recovery manuale
      await customSolverState.recoverCurrentJob(
        config: appConfigState,
        dataState: dataState,
      );

      // Verifiche:
      // - Nessuna nuova POST
      verifyNever(
        mockApiService.optimizePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
        ),
      );
      // - Esattamente 1 GET di recovery
      verify(
        mockApiService.getJobStatus(
          'job-recover-done-123',
          lastResponse: anyNamed('lastResponse'),
        ),
      ).called(1);

      expect(customSolverState.jobId, equals('job-recover-done-123'));
      expect(customSolverState.jobStatus, equals(JobStatus.completed));
      expect(customSolverState.lastError, isNull);
      expect(customSolverState.schedule, isNotNull);
      expect(customSolverState.schedule!.length, equals(1));
      expect(customSolverState.formattedResults, isNotNull);
      expect(customSolverState.isOptimizing, isFalse);
    });

    test('recoverCurrentJob con processing conserva job recuperabile', () async {
      when(
        mockApiService.optimizePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
        ),
      ).thenAnswer((_) async => Result.success({'job_id': 'job-recover-proc-123'}));

      when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);

      var elapsed = const Duration(seconds: 10);
      var getReads = 0;

      when(
        mockApiService.getJobStatus(
          'job-recover-proc-123',
          lastResponse: anyNamed('lastResponse'),
        ),
      ).thenAnswer((_) async {
        getReads++;
        if (getReads == 1) {
          elapsed = const Duration(seconds: 305);
          return Result.success({'status': 'processing', 'progress': 50});
        } else {
          return Result.success({'status': 'processing', 'progress': 95});
        }
      });

      final customSolverState = SolverState(
        apiService: mockApiService,
        pollingElapsedProvider: () => elapsed,
      );
      customSolverState.setBackendRunning(true);

      final optimizeFuture = customSolverState.optimize(
        config: appConfigState,
        dataState: dataState,
      );
      await Future.delayed(const Duration(milliseconds: 600));
      await optimizeFuture;

      expect(customSolverState.jobStatus, equals(JobStatus.failed));
      expect(customSolverState.jobId, equals('job-recover-proc-123'));

      clearInteractions(mockApiService);
      when(
        mockApiService.getJobStatus(
          'job-recover-proc-123',
          lastResponse: anyNamed('lastResponse'),
        ),
      ).thenAnswer((_) async {
        return Result.success({'status': 'processing', 'progress': 98});
      });

      // Chiamata recovery manuale mentre il backend e ancora processing
      await customSolverState.recoverCurrentJob(
        config: appConfigState,
        dataState: dataState,
      );

      // Verifiche:
      verifyNever(
        mockApiService.optimizePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
        ),
      );
      verify(
        mockApiService.getJobStatus(
          'job-recover-proc-123',
          lastResponse: anyNamed('lastResponse'),
        ),
      ).called(1);

      expect(customSolverState.jobId, equals('job-recover-proc-123'));
      expect(customSolverState.jobStatus, isNot(equals(JobStatus.completed)));
      expect(customSolverState.schedule, isNull);
      expect(
        customSolverState.lastError?.message,
        contains('ancora in elaborazione'),
      );
      expect(customSolverState.isOptimizing, isFalse);
    });

    test('recoverCurrentJob senza jobId non chiama API', () async {
      final customSolverState = SolverState(apiService: mockApiService);

      expect(customSolverState.jobId, isNull);

      await customSolverState.recoverCurrentJob(
        config: appConfigState,
        dataState: dataState,
      );

      verifyNever(
        mockApiService.optimizePlanning(
          tasks: anyNamed('tasks'),
          globalSettings: anyNamed('globalSettings'),
          capacityModifiers: anyNamed('capacityModifiers'),
          startDate: anyNamed('startDate'),
        ),
      );
      verifyNever(
        mockApiService.getJobStatus(
          any,
          lastResponse: anyNamed('lastResponse'),
        ),
      );
      expect(customSolverState.jobId, isNull);
    });

    test(
      'timeout locale tipizzato conserva jobId e recovery done applica risultato senza nuova POST',
      () async {
        const testJobId = 'job-e2e-late-done-123';
        var postRequests = 0;
        var pollGets = 0;
        var recoveryGets = 0;

        when(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        ).thenAnswer((_) async {
          postRequests++;
          return Result.success({'job_id': testJobId});
        });

        when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);
        when(mockApiService.validateIncomingPayload(any)).thenReturn(null);

        var elapsed = const Duration(seconds: 10);

        when(
          mockApiService.getJobStatus(
            testJobId,
            lastResponse: anyNamed('lastResponse'),
          ),
        ).thenAnswer((_) async {
          if (pollGets < 2) {
            pollGets++;
            if (pollGets == 1) {
              // Polling tick 1: processing, tempo virtuale salta a oltre deadline (305s > 180s)
              elapsed = const Duration(seconds: 305);
              return Result.success({'status': 'processing', 'progress': 50});
            } else {
              // Polling GET finale alla deadline: ancora processing -> emette timeout locale tipizzato
              return Result.success({'status': 'processing', 'progress': 95});
            }
          } else {
            // Recovery manuale GET: backend completato con payload terminale valido
            recoveryGets++;
            return Result.success(validTerminalPayload);
          }
        });

        final customSolverState = SolverState(
          apiService: mockApiService,
          pollingElapsedProvider: () => elapsed,
        );
        customSolverState.setBackendRunning(true);

        // 1. Avvio optimize che raggiunge il timeout locale
        final optimizeFuture = customSolverState.optimize(
          config: appConfigState,
          dataState: dataState,
        );
        await Future.delayed(const Duration(milliseconds: 600));
        await optimizeFuture;

        // 4. Asserzioni post-timeout
        expect(customSolverState.lastError, isNotNull);
        expect(
          customSolverState.lastError!.kind,
          equals(FailureKind.localPollingTimeout),
        );
        expect(customSolverState.jobStatus, equals(JobStatus.failed));
        expect(customSolverState.jobId, equals(testJobId));
        expect(customSolverState.isOptimizing, isFalse);

        final bool isRecoverableByGuard =
            customSolverState.jobId != null &&
            !customSolverState.isOptimizing &&
            customSolverState.lastError?.kind == FailureKind.localPollingTimeout;
        expect(isRecoverableByGuard, isTrue);

        final capturedTimeoutKind = customSolverState.lastError!.kind?.name;

        // 5. Invocazione recovery manuale
        await customSolverState.recoverCurrentJob(
          config: appConfigState,
          dataState: dataState,
        );

        // 6. Asserzioni post-recovery
        expect(postRequests, equals(1));
        expect(pollGets, equals(2));
        expect(recoveryGets, equals(1));

        verify(
          mockApiService.optimizePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
          ),
        ).called(1);

        verifyNever(
          mockApiService.recomputePlanning(
            tasks: anyNamed('tasks'),
            globalSettings: anyNamed('globalSettings'),
            capacityModifiers: anyNamed('capacityModifiers'),
            startDate: anyNamed('startDate'),
            schedule: anyNamed('schedule'),
          ),
        );

        verify(
          mockApiService.getJobStatus(
            testJobId,
            lastResponse: anyNamed('lastResponse'),
          ),
        ).called(3);

        expect(customSolverState.jobId, equals(testJobId));
        expect(customSolverState.lastError, isNull);
        expect(customSolverState.jobStatus, equals(JobStatus.completed));
        expect(customSolverState.isOptimizing, isFalse);
        expect(customSolverState.schedule, isNotNull);
        expect(customSolverState.schedule!.length, equals(1));
        expect(customSolverState.formattedResults, isNotNull);
        expect(customSolverState.formattedResults!.length, equals(1));

        debugPrint(
          '[END_TO_END_LATE_DONE_RECOVERY]\n'
          'job_id=$testJobId\n'
          'poll_gets=$pollGets\n'
          'recovery_gets=$recoveryGets\n'
          'post_requests=$postRequests\n'
          'timeout_kind=$capturedTimeoutKind\n'
          'final_status=${customSolverState.jobStatus.name}',
        );
      },
    );
  });

  group('ErrorCard recovery UI action', () {
    testWidgets('mostra pulsante Verifica risultato quando onRecoverResult e fornito e gestisce tap', (tester) async {
      var recoverCalled = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ErrorCard(
              errorMessage: "Timeout: L'ottimizzazione sta impiegando troppo tempo.",
              onRecoverResult: () {
                recoverCalled++;
              },
            ),
          ),
        ),
      );

      final buttonFinder = find.widgetWithText(OutlinedButton, 'Verifica risultato');
      expect(buttonFinder, findsOneWidget);

      await tester.tap(buttonFinder);
      await tester.pump();

      expect(recoverCalled, equals(1));
    });

    testWidgets('non mostra pulsante Verifica risultato quando onRecoverResult e null', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ErrorCard(
              errorMessage: "Errore di connessione",
              onRecoverResult: null,
            ),
          ),
        ),
      );

      final buttonFinder = find.widgetWithText(OutlinedButton, 'Verifica risultato');
      expect(buttonFinder, findsNothing);
    });

    testWidgets('pulsante di chiusura errore azzera lastError in SolverState', (tester) async {
      final customSolverState = SolverState(apiService: mockApiService);
      customSolverState.setLastError(Failure("Errore di test"));

      expect(customSolverState.lastError, isNotNull);

      await tester.pumpWidget(
        ChangeNotifierProvider<SolverState>.value(
          value: customSolverState,
          child: const MaterialApp(
            home: Scaffold(
              body: ErrorCard(
                errorMessage: "Errore di test",
              ),
            ),
          ),
        ),
      );

      final closeButtonFinder = find.byIcon(Icons.close_rounded);
      expect(closeButtonFinder, findsOneWidget);

      await tester.tap(closeButtonFinder);
      await tester.pump();

      expect(customSolverState.lastError, isNull);
    });

    test('Failure backwards compatibility e kind opzionale', () {
      final fDefault = Failure("Errore senza kind");
      expect(fDefault.message, equals("Errore senza kind"));
      expect(fDefault.originalError, isNull);
      expect(fDefault.kind, isNull);

      final fWithErr = Failure("Errore con causa", originalError: Exception("causa"));
      expect(fWithErr.message, equals("Errore con causa"));
      expect(fWithErr.originalError, isNotNull);
      expect(fWithErr.kind, isNull);

      final fWithKind = Failure(
        "Timeout: L'ottimizzazione sta impiegando troppo tempo.",
        kind: FailureKind.localPollingTimeout,
      );
      expect(fWithKind.message, equals("Timeout: L'ottimizzazione sta impiegando troppo tempo."));
      expect(fWithKind.kind, equals(FailureKind.localPollingTimeout));
    });

    Widget buildErrorSection(SolverState solver) {
      final failureKind = solver.lastError?.kind;
      final bool isRecoverableTimeout =
          solver.jobId != null &&
          !solver.isOptimizing &&
          failureKind == FailureKind.localPollingTimeout;

      debugPrint('[JOB_RECOVERY_UI] classification=${failureKind?.name ?? "null"} visible=$isRecoverableTimeout');

      return ErrorCard(
        errorMessage: solver.lastError!.message,
        onRecoverResult: isRecoverableTimeout ? () {} : null,
      );
    }

    testWidgets('ErrorCard riceve callback e mostra Verifica risultato quando il Failure tipizzato e localPollingTimeout', (tester) async {
      final customSolverState = SolverState(apiService: mockApiService);
      customSolverState.setJobIdForTesting('job-timeout-test');
      customSolverState.setLastError(Failure(
        "Timeout: L'ottimizzazione sta impiegando troppo tempo.",
        kind: FailureKind.localPollingTimeout,
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: buildErrorSection(customSolverState),
          ),
        ),
      );

      expect(find.widgetWithText(OutlinedButton, 'Verifica risultato'), findsOneWidget);
    });

    testWidgets('non mostra il pulsante per Failure con stesso messaggio ma kind null', (tester) async {
      final customSolverState = SolverState(apiService: mockApiService);
      customSolverState.setJobIdForTesting('job-timeout-test');
      customSolverState.setLastError(Failure(
        "Timeout: L'ottimizzazione sta impiegando troppo tempo.",
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: buildErrorSection(customSolverState),
          ),
        ),
      );

      expect(find.widgetWithText(OutlinedButton, 'Verifica risultato'), findsNothing);
    });

    testWidgets('non mostra il pulsante per Failure con kind null anche se contiene la parola Timeout', (tester) async {
      final customSolverState = SolverState(apiService: mockApiService);
      customSolverState.setJobIdForTesting('job-timeout-test');
      customSolverState.setLastError(Failure(
        "Timeout di rete durante la connessione",
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: buildErrorSection(customSolverState),
          ),
        ),
      );

      expect(find.widgetWithText(OutlinedButton, 'Verifica risultato'), findsNothing);
    });

    testWidgets('non mostra il pulsante per un errore rete/backend', (tester) async {
      final customSolverState = SolverState(apiService: mockApiService);
      customSolverState.setJobIdForTesting('job-timeout-test');
      customSolverState.setLastError(Failure(
        "Errore server 500: Fallimento interno del solver",
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: buildErrorSection(customSolverState),
          ),
        ),
      );

      expect(find.widgetWithText(OutlinedButton, 'Verifica risultato'), findsNothing);
    });
  });
}
