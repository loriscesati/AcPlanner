import 'package:flutter_test/flutter_test.dart';
import 'package:ac_planner/state/solver_state.dart';
import 'package:ac_planner/state/app_config_state.dart';
import 'package:ac_planner/state/data_state.dart';
import 'package:ac_planner/models/planner_models.dart';
import 'package:ac_planner/services/api_service.dart';
import 'package:ac_planner/services/backend_manager.dart';
import 'package:ac_planner/services/settings_service.dart';

// Usiamo Fake invece di Mock per evitare errori di implementazione incompleta 
// senza dover usare build_runner.
class MockApiService extends Fake implements ApiService {}
class MockBackendManager extends Fake implements BackendManager {}
class MockSettingsService extends Fake implements SettingsService {
  @override
  int? getNMax() => null;
  @override
  double? getHMax() => null;
  @override
  int? getVansCount() => null;
  @override
  double? getBufferTime() => null;
  @override
  double? getTravelTimeBetweenTasks() => null;
  @override
  double? getRelativeGapLimit() => null;
  @override
  int? getMaxTimeInSeconds() => null;
  @override
  bool? getAllowMultipleTasks() => null;
  @override
  String? getWeightsConfig() => null;

  @override
  Future<void> setHMax(double value) async {}
  @override
  Future<void> setNMax(int value) async {}
  @override
  Future<void> setBufferTime(double value) async {}
  @override
  Future<void> setTravelTimeBetweenTasks(double value) async {}
  @override
  Future<void> setRelativeGapLimit(double value) async {}
  @override
  Future<void> setMaxTimeInSeconds(int value) async {}
  @override
  Future<void> setAllowMultipleTasks(bool value) async {}
  @override
  Future<void> setWeightsConfig(String json) async {}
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
      backendManager: MockBackendManager()
    );
    configState = AppConfigState(settingsService: MockSettingsService());
    dataState = DataState();
  });

  group('KPI Logic Regression Tests', () {
    test('Scenario 1: Capacity with Saturday Overtime', () {
      configState.setNMax(10);
      configState.setHMax(8);
      configState.setReferenceMonth(DateTime(2024, 5, 1)); // Maggio 2024
      
      // Impostiamo straordinario (10 tecnici, mezza giornata) su tutti i sabati di Maggio
      final sabati = [4, 11, 18, 25];
      for (var d in sabati) {
        dataState.updateOvertime(DateTime(2024, 5, d), OvertimeConfig(numTecnici: 10, mezzaGiornata: true));
      }
      
      // Maggio 2024: 31 giorni
      // Domeniche: 5, 12, 19, 26 (4) -> Escluse
      // Sabati: 4, 11, 18, 25 (4) -> 4 ore ciascuno (straordinario mezza giornata)
      // Feriali: 31 - 4 - 4 = 23 -> 8 ore ciascuno
      // Capacità = (23 * 10 * 8) + (4 * 10 * 4) = 1840 + 160 = 2000 ore.
      
      solverState.update(configState, dataState);
      
      // Simuliamo 1000 ore pianificate
      final today = DateTime.now();
      solverState.setScheduleForTesting([
        ScheduleEntry(date: today, technicianId: "1", taskId: "T1", hours: 1000.0),
      ]);
      
      expect(solverState.saturationPercentage, 0.5); // 1000 / 2000
    });

    test('Scenario 2: Unavailabilities reduce capacity', () {
      configState.setNMax(1);
      configState.setHMax(8);
      configState.setReferenceMonth(DateTime(2024, 5, 1));
      
      // Sabato è disabilitato di default nel nuovo sistema.
      
      // Solo feriali: 23 giorni * 8 ore = 184 ore capacity.
      // Aggiungiamo 10 giorni di indisponibilità (che riducono i tecnici)
      for(int i=1; i<=10; i++) {
        dataState.updateModifier(DateTime(2024, 5, i), CalendarTag.tecnicoIndisponibile, true);
      }
      
      // Nuova capacità: (23 - giorni_ferie_feriali) * 8
      // Dal 1 al 10 Maggio 2024 ci sono 2 sabati (4, 11) e 2 domeniche (5, 12).
      // Ferie feriali: 1, 2, 3, 6, 7, 8, 9, 10 (8 giorni).
      // Capacità = (23 - 8) * 8 = 15 * 8 = 120 ore.
      
      solverState.update(configState, dataState);
      
      solverState.setScheduleForTesting([
        ScheduleEntry(date: DateTime.now(), technicianId: "1", taskId: "T1", hours: 60.0),
      ]);
      
      expect(solverState.saturationPercentage, 0.5); // 60 / 120
    });

    test('Scenario 3: Vans Utilization and Warning', () {
      configState.setVansCount(2);
      configState.setNMax(5); // Warning: 5 > 2 * 2 = 4 -> True
      
      // SolverState usa DateTime.now() per i KPI "oggi", quindi dobbiamo allinearci
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      
      // Impostiamo il mese di riferimento coerente
      configState.setReferenceMonth(today);
      
      dataState.updateModifier(today, CalendarTag.demo, true);
      
      // Disponibili: 2 - 1 = 1 furgone.
      solverState.update(configState, dataState);
      
      expect(solverState.vansText, "1/2");
      expect(solverState.hasVansWarning, true);
      
      // Simuliamo 1 task oggi
      solverState.setScheduleForTesting([
        ScheduleEntry(date: today, technicianId: "1", taskId: "T1", hours: 8.0),
      ]);
      
      expect(solverState.vansUtilization, 0.5); // Disponibilità: 1/2 furgoni disponibili
    });
  });
}
