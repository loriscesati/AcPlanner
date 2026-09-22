import 'package:flutter_test/flutter_test.dart';
import 'package:ac_planner/state/solver_state.dart';
import 'package:ac_planner/state/app_config_state.dart';
import 'package:ac_planner/state/data_state.dart';
import 'package:ac_planner/services/kpi_engine.dart';
import 'package:ac_planner/services/api_service.dart';
import 'package:ac_planner/services/backend_manager.dart';
import 'package:ac_planner/services/settings_service.dart';

import 'package:ac_planner/core/failure.dart';

// Usiamo Fake invece di Mock per evitare errori di implementazione incompleta
// senza dover usare build_runner.
class MockApiService extends Fake implements ApiService {
  @override
  Future<Result<List<Map<String, dynamic>>>> getSolverSettingsMetadata() async {
    return Result.success([]);
  }

  @override
  Future<Result<Map<String, dynamic>>> getSolverSettingsRegistry() async {
    return Result.success({});
  }

  @override
  Future<Result<Map<String, dynamic>>> getSettingsSchema() async {
    return Result.success({'properties': {}});
  }
}

class MockBackendManager extends Fake implements BackendManager {}

class MockSettingsService extends Fake implements SettingsService {
  @override
  int? getNMax() => null;
  @override
  double? getHMax() => null;
  @override
  int? getVansCount() => null;
  @override
  double? getRelativeGapLimit() => null;
  @override
  int? getMaxTimeInSeconds() => null;
  @override
  String? getWeightsConfig() => null;
  @override
  double? getOvertimeLimit() => null;

  @override
  Future<void> setHMax(double value) async {}
  @override
  Future<void> setNMax(int value) async {}
  @override
  Future<void> setRelativeGapLimit(double value) async {}
  @override
  Future<void> setMaxTimeInSeconds(int value) async {}
  @override
  Future<void> setWeightsConfig(String json) async {}
  @override
  Future<void> setOvertimeLimit(double value) async {}
  @override
  Future<void> setVansCount(int value) async {}
  @override
  Future<void> save(String key, dynamic value) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  late SolverState solverState;
  late AppConfigState configState;
  late DataState dataState;

  setUp(() {
    solverState = SolverState(
      apiService: MockApiService(),
    );
    configState = AppConfigState(
      settingsService: MockSettingsService(),
      apiService: MockApiService(),
    );
    dataState = DataState();
  });

  group('KPI Logic Regression Tests (Backend Delegated)', () {
    test('Scenario 1: Capacity with Saturday Overtime Parsing', () {
      configState.setNMax(10);
      configState.setHMax(8);
      configState.setReferenceMonth(DateTime(2024, 5, 1)); // Maggio 2024

      // Simuliamo la risposta del backend contenente il calcolo corretto
      solverState.loadResults(
        schedule: [],
        formattedResults: [],
        config: configState,
        data: dataState,
        backendKpis: {
          "plannedHours": 1080.0,
          "theoreticalCapacity": 270.0,
          "saturationIndex": 50.0,
          "completionRate": 1.0,
          "completedTasks": 1,
          "totalProjects": 1,
          "vansAvailable": 2.0,
          "vansTotal": 2,
          "vansUtilization": 0.5,
          "warningMezzi": false,
          "isCapacityZero": false,
          "isTaskTotalZero": false,
          "totalNeededDays": 10,
          "totalPlannedDays": 10,
        },
      );

      expect(solverState.saturationPercentage, 0.5); // 50% = 0.5
    });

    test('Scenario 2: Unavailabilities reduce capacity Parsing', () {
      configState.setNMax(1);
      configState.setHMax(8);
      configState.setReferenceMonth(DateTime(2024, 5, 1));

      // Simuliamo la risposta del backend per scenario 2
      solverState.loadResults(
        schedule: [],
        formattedResults: [],
        config: configState,
        data: dataState,
        backendKpis: {
          "plannedHours": 56.0,
          "theoreticalCapacity": 15.0,
          "saturationIndex": (7.0 / 15.0) * 100,
          "completionRate": 1.0,
          "completedTasks": 1,
          "totalProjects": 1,
          "vansAvailable": 2.0,
          "vansTotal": 2,
          "vansUtilization": 0.5,
          "warningMezzi": false,
          "isCapacityZero": false,
          "isTaskTotalZero": false,
          "totalNeededDays": 10,
          "totalPlannedDays": 10,
        },
      );

      expect(solverState.saturationPercentage, closeTo(7 / 15, 0.001));
    });

    test('Scenario 3: Vans Utilization and Warning Parsing', () {
      configState.setVansCount(2);
      configState.setNMax(5);

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      configState.setReferenceMonth(today);

      solverState.loadResults(
        schedule: [],
        formattedResults: [],
        config: configState,
        data: dataState,
        backendKpis: {
          "plannedHours": 8.0,
          "theoreticalCapacity": 15.0,
          "saturationIndex": 10.0,
          "completionRate": 1.0,
          "completedTasks": 1,
          "totalProjects": 1,
          "vansAvailable": 1.0,
          "vansTotal": 2,
          "vansUtilization": 0.5,
          "warningMezzi": true,
          "isCapacityZero": false,
          "isTaskTotalZero": false,
          "totalNeededDays": 10,
          "totalPlannedDays": 10,
        },
      );

      expect(solverState.vansText, "1.0 su 2 (50%)");
      expect(solverState.hasVansWarning, true);
      expect(solverState.vansUtilization, 0.5);
    });

    test('Scenario 4: KpiResult parsing from map', () {
      final kpi = KpiResult.fromMap(const {
        "plannedHours": 100.0,
        "theoreticalCapacity": 200.0,
        "saturationIndex": 50.0,
        "completionRate": 0.8,
        "completedTasks": 8,
        "totalProjects": 10,
        "vansAvailable": 1.5,
        "vansTotal": 5,
        "vansUtilization": 0.7,
        "warningMezzi": true,
        "isCapacityZero": false,
        "isTaskTotalZero": false,
        "totalNeededDays": 12,
        "totalPlannedDays": 10,
      });

      expect(kpi.plannedHours, 100.0);
      expect(kpi.theoreticalCapacity, 200.0);
      expect(kpi.saturationIndex, 50.0);
      expect(kpi.completionRate, 0.8);
      expect(kpi.completedTasks, 8);
      expect(kpi.totalProjects, 10);
      expect(kpi.vansAvailable, 1.5);
      expect(kpi.vansTotal, 5);
      expect(kpi.vansUtilization, 0.7);
      expect(kpi.warningMezzi, true);
    });
  });
}
