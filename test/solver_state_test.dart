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
  late MockBackendManager mockBackendManager;
  late MockSettingsService mockSettingsService;
  late AppConfigState appConfigState;
  late DataState dataState;

  setUp(() {
    mockApiService = MockApiService();
    mockBackendManager = MockBackendManager();
    mockSettingsService = MockSettingsService();
    
    // Stub SettingsService per evitare crash in AppConfigState
    when(mockSettingsService.getAllowMultipleTasks()).thenReturn(true);
    when(mockSettingsService.getHMax()).thenReturn(6.0);
    when(mockSettingsService.getNMax()).thenReturn(4);
    when(mockSettingsService.getVansCount()).thenReturn(4);
    when(mockSettingsService.getBufferTime()).thenReturn(1.0);
    when(mockSettingsService.getTravelTimeBetweenTasks()).thenReturn(0.5);
    when(mockSettingsService.getWeightsConfig()).thenReturn(null);

    solverState = SolverState(
      apiService: mockApiService,
      backendManager: mockBackendManager,
    );
    appConfigState = AppConfigState(settingsService: mockSettingsService);
    dataState = DataState();
    
    // Inizializza SolverState con config e data
    solverState.update(appConfigState, dataState);
  });

  ScheduleEntry _makeEntry(String taskId, double ore) => ScheduleEntry(
        date: DateTime(2024, 5, 12),
        technicianId: 'T1',
        taskId: taskId,
        hours: ore,
      );

  group('KPI text getters', () {
    test('saturationText restituisce "—" quando isCapacityZero', () {
      // Scenario: capacità zero (nMax = 0)
      appConfigState.setNMax(0);
      solverState.update(appConfigState, dataState);
      
      solverState.forceRecalculate();
      
      expect(solverState.isCapacityZero, true);
      expect(solverState.saturationText, "—");
    });

    test('completionText restituisce "—" quando isTaskTotalZero', () {
      // Scenario: zero task
      expect(dataState.tasks.isEmpty, true);
      solverState.update(appConfigState, dataState);
      
      solverState.forceRecalculate();
      
      expect(solverState.isTaskTotalZero, true);
      expect(solverState.completionText, "—");
    });

    test('logisticEfficiencyText restituisce "—" quando schedule è null', () {
      expect(solverState.schedule, null);
      expect(solverState.logisticEfficiencyText, "—");
    });

    test('saturationText ha formato "XX.X%" con schedule valido', () {
      // Configurazione valida
      appConfigState.setNMax(1);
      
      // Schedule con ore > 0
      final entries = [_makeEntry('T1', 4.0)];
      solverState.setScheduleForTesting(entries);
      
      solverState.forceRecalculate();
      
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

  group('_remapProgress logica (indiretta)', () {
    test('setOptimizing(false) azzera displayProgress', () {
      solverState.setOptimizing(true);
      solverState.displayProgress.value = 50.0;
      solverState.setOptimizing(false);
      expect(solverState.displayProgress.value, 0.0);
    });

    test('optimize() aggiorna displayProgress tramite polling', () async {
      // Setup mock per optimizePlanning
      when(mockApiService.optimizePlanning(
        tasks: anyNamed('tasks'),
        globalSettings: anyNamed('globalSettings'),
        capacityModifiers: anyNamed('capacityModifiers'),
        startDate: anyNamed('startDate'),
        repairAfterDrop: anyNamed('repairAfterDrop'),
      )).thenAnswer((_) async => Result.success({'job_id': 'job-123'}));

      // Setup mock per getJobStatus con risposte multiple
      final responses = [
        Result.success({
          'status': 'processing',
          'progress': 50,
        }),
        Result.success({
          'status': 'completed',
          'progress': 100,
          'schedule': [],
          'formatted_results': [],
        }),
      ];
      
      when(mockApiService.getJobStatus(any, lastResponse: anyNamed('lastResponse')))
          .thenAnswer((_) async => responses.removeAt(0));
      
      // Mock isSemanticEqual
      when(mockApiService.isSemanticEqual(any, any)).thenReturn(false);

      // Esegui optimize
      final future = solverState.optimize();
      
      // Aspettiamo un po' per permettere al polling di girare
      await Future.delayed(const Duration(milliseconds: 600));
      
      // Verifica che displayProgress sia cambiato
      expect(solverState.displayProgress.value, greaterThan(0.0));
      
      await future;
      expect(solverState.jobStatus, JobStatus.completed);
      expect(solverState.displayProgress.value, 100.0);
    });

    test('setOptimizing(true) imposta isOptimizing = true', () {
      solverState.setOptimizing(true);
      expect(solverState.isOptimizing, true);
    });
  });

  group('getPianificate', () {
    test('getPianificate restituisce 0.0 per task senza schedule', () {
      expect(solverState.getPianificate('task-inesistente'), 0.0);
    });

    test('getPianificate somma le ore di un task dal schedule', () {
      final entries = [
        _makeEntry('T1', 4.0),
        _makeEntry('T1', 3.5),
        _makeEntry('T2', 2.0),
      ];
      solverState.setScheduleForTesting(entries);
      
      expect(solverState.getPianificate('T1'), 7.5);
      expect(solverState.getPianificate('T2'), 2.0);
    });
  });

  group('clearResults', () {
    test('clearResults azzera formattedResults e schedule', () {
      solverState.setScheduleForTesting([_makeEntry('T1', 4.0)]);
      expect(solverState.schedule, isNotNull);
      
      solverState.clearResults();
      
      expect(solverState.schedule, null);
      expect(solverState.formattedResults, null);
    });
  });
}
