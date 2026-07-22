import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'screens/planner_screen.dart';
import 'state/app_config_state.dart';
import 'state/data_state.dart';
import 'state/solver_state.dart';
import 'state/layout_state.dart';
import 'state/scenario_state.dart';
import 'services/api_service.dart';
import 'services/settings_service.dart';
import 'services/backend_manager.dart';
import 'services/scenario_service.dart';
import 'theme.dart';
import 'core/keys.dart';
import 'core/app_event_manager.dart';

import 'dart:async';
import 'dart:developer' as dev;

void main() {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      // 1. Intercettazione errori del Framework (Rendering, Layout, etc.)
      FlutterError.onError = (FlutterErrorDetails details) {
        // Mantiene la visualizzazione dell'ErrorWidget.builder se configurato
        FlutterError.presentError(details);

        final String message = details.exception.toString();
        debugPrint('⚠️ [ERRORE FRAMEWORK FLUTTER] - $message');
        dev.log(
          '⚠️ [ERRORE FRAMEWORK FLUTTER]',
          name: 'FLUTTER_ERROR',
          error: details.exception,
          stackTrace: details.stack,
        );
      };

      // Gestione Errori Globale per evitare crash improvvisi (UI)
      ErrorWidget.builder = (FlutterErrorDetails details) {
        return Material(
          child: Container(
            color: const Color(0xFFEE0036),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, color: Colors.white, size: 48),
                const SizedBox(height: 16),
                const Text(
                  "ERRORE DI RENDERING",
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  details.exception.toString(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        );
      };

      // Inizializzazione Servizi.
      final settingsService = await SettingsService.init();
      final apiService = ApiService();
      final backendManager = BackendManager();
      final scenarioService = ScenarioService();

      // Simulazione crash di test (Decommentare per verificare)
      // throw Exception('Test Crash AcPlanner');

      // Inizializzazione degli State e dell'Event Manager (Mediator)
      final scenarioState = ScenarioState(service: scenarioService);
      final configState = AppConfigState(settingsService: settingsService);
      final dataState = DataState();
      final solverState = SolverState(
        apiService: apiService,
        backendManager: backendManager,
      );
      final layoutState = LayoutState();

      final eventManager = AppEventManager(
        config: configState,
        data: dataState,
        solver: solverState,
        layout: layoutState,
        scenario: scenarioState,
      );
      eventManager.initialize();

      runApp(
        ExcludeSemantics(
          child: MultiProvider(
            providers: [
              Provider.value(value: apiService),
              Provider.value(value: settingsService),
              Provider.value(value: backendManager),
              Provider.value(value: scenarioService),
              ChangeNotifierProvider.value(value: scenarioState),
              ChangeNotifierProvider.value(value: configState),
              ChangeNotifierProvider.value(value: dataState),
              ChangeNotifierProvider.value(value: solverState),
              ChangeNotifierProvider.value(value: layoutState),
              Provider.value(value: eventManager),
            ],
            child: const AcPlannerApp(),
          ),
        ),
      );
    },
    (error, stack) {
      // 2. Intercettazione crash asincroni o fuori dal framework
      debugPrint('❌ [CRASH FLUTTER FATALE] - Dettagli: $error');
      dev.log(
        '❌ [CRASH FLUTTER FATALE]',
        name: 'FATAL_CRASH',
        error: error,
        stackTrace: stack,
      );
    },
  );
}

class AcPlannerApp extends StatelessWidget {
  const AcPlannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'AcPlanner',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('it', 'IT')],
      locale: const Locale('it', 'IT'),
      home: const PlannerScreen(),
    );
  }
}
