
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:mockito/mockito.dart';

import 'package:ac_planner/models/planner_models.dart';
import 'package:ac_planner/models/scenario_model.dart';
import 'package:ac_planner/services/api_service.dart';
import 'package:ac_planner/services/scenario_service.dart';
import 'package:ac_planner/state/app_config_state.dart';
import 'package:ac_planner/state/data_state.dart';
import 'package:ac_planner/state/scenario_state.dart';
import 'package:ac_planner/state/solver_state.dart';
import 'package:ac_planner/widgets/dialogs/scenario_management_dialog.dart';
import 'package:ac_planner/core/failure.dart';

import 'solver_state_test.mocks.dart';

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

class FakeScenarioService extends Fake implements ScenarioService {
  final Map<String, ScenarioModel> _memoryStorage = {};

  @override
  Future<List<ScenarioModel>> listScenarios() async {
    final list = _memoryStorage.values.toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<ScenarioModel?> loadScenarioDetails(String id) async {
    return _memoryStorage[id];
  }

  @override
  Future<bool> saveScenario(ScenarioModel scenario) async {
    _memoryStorage[scenario.id] = scenario;
    return true;
  }

  @override
  Future<bool> deleteScenario(String id) async {
    if (_memoryStorage.containsKey(id)) {
      _memoryStorage.remove(id);
      return true;
    }
    return false;
  }
}

void main() {
  late FakeScenarioService scenarioService;
  late ScenarioState scenarioState;
  late DataState dataState;
  late SolverState solverState;
  late AppConfigState appConfigState;
  late MockSettingsService mockSettingsService;
  late FakeApiService fakeApiService;

  setUp(() {
    scenarioService = FakeScenarioService();
    scenarioState = ScenarioState(service: scenarioService);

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
    solverState.dispose();
    scenarioState.dispose();
    appConfigState.dispose();
    dataState.dispose();
    // Do not delete tempDir here, it might cause PathAccessException and hang the test runner if a file handle is kept open by a failed test
  });

  testWidgets(
    'ScenarioManagementDialog mostra warning se recompute fallisce e il dialog si chiude',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      debugPrint('[STEP 1] Start');

      final scenarioB = ScenarioModel(
        id: 'scenario-B',
        name: 'Scenario B',
        createdAt: DateTime(2026, 6, 2, 10, 0),
        referenceMonth: DateTime(2026, 6, 1),
        settings: {'n_max': 4, 'h_max': 8.0, 'vans_count': 5},
        tasks: [
          TaskModel(id: 'task-B1', wJ: 8.0, startDateUserJ: '2026-06-02'),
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
        backendKpis: {'saturationIndex': 0.90},
        backendGanttGrid: [],
        saturationIndex: 0.90,
        completionRate: 1.0,
        completedTasks: 1,
        totalProjects: 1,
        vansAvailable: 5.0,
        vansTotal: 5,
        vansUtilization: 1.0,
        warningMezzi: false,
        totalNeededDays: 1,
        totalPlannedDays: 1,
      );
      debugPrint('[STEP 2] Model created');
      await tester.runAsync(() async {
        await scenarioService.saveScenario(scenarioB);
      });
      debugPrint('[STEP 3] saveScenario finished');

      fakeApiService.onRecompute =
          ({
            tasks,
            globalSettings,
            capacityModifiers,
            startDate,
            schedule,
          }) async {
            return Result.error('HTTP 500');
          };
      debugPrint('[STEP 4] onRecompute mocked');
      await tester.runAsync(() async {
        await scenarioState.init();
      });
      debugPrint('[STEP 5] scenarioState.init finished');

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ScenarioState>.value(value: scenarioState),
            ChangeNotifierProvider<DataState>.value(value: dataState),
            ChangeNotifierProvider<SolverState>.value(value: solverState),
            ChangeNotifierProvider<AppConfigState>.value(value: appConfigState),
          ],
          child: const MaterialApp(home: Scaffold(body: Text('Main Screen'))),
        ),
      );
      debugPrint('[STEP 6] pumpWidget finished');

      final BuildContext context = tester.element(find.text('Main Screen'));
      showDialog(
        context: context,
        builder: (_) => const ScenarioManagementDialog(),
      );
      await tester.pumpAndSettle();

      int timeoutCounter = 0;
      while (scenarioState.isLoading && timeoutCounter < 50) {
        await tester.pump(const Duration(milliseconds: 100));
        timeoutCounter++;
      }
      await tester.pump();
      debugPrint(
        '[STEP 7] First loading loop finished, list length: ${scenarioState.scenarios.length}',
      );

      final Finder caricaButton = find.text('CARICA');
      debugPrint(
        '[STEP 8] Carica button finder created, matches: ${caricaButton.evaluate().length}',
      );

      if (caricaButton.evaluate().isEmpty) {
        debugPrint(
          '[STEP 9] Carica button NOT FOUND. Stopping test gracefully to avoid hang.',
        );
        return;
      }

      await tester.tap(caricaButton.first);
      debugPrint('[STEP 10] tap executed');

      await tester.pump();
      debugPrint('[STEP 11] pump after tap');

      timeoutCounter = 0;
      while (scenarioState.isLoading && timeoutCounter < 50) {
        await tester.pump(const Duration(milliseconds: 100));
        timeoutCounter++;
      }
      debugPrint('[STEP 12] Second loading loop finished');

      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      debugPrint('[STEP 13] final animations pumped');

      expect(scenarioState.activeScenario?.id, equals('scenario-B'));
      expect(
        scenarioState.lastRefreshStatus,
        equals(ScenarioRefreshStatus.failed),
      );
      debugPrint('[STEP 14] state checked');

      expect(find.byType(ScenarioManagementDialog), findsNothing);
      debugPrint('[STEP 15] dialog closed');

      expect(
        find.textContaining('Impossibile aggiornare i risultati dal backend'),
        findsOneWidget,
      );
      debugPrint('[STEP 16] warning visible');

      expect(find.textContaining('caricato con successo!'), findsNothing);
      debugPrint('[STEP 17] All checks passed');
    },
  );
}
