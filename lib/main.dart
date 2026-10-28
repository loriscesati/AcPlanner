import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'screens/planner_screen.dart';
import 'state/app_config_state.dart';
import 'state/data_state.dart';
import 'state/solver_state.dart';
import 'state/layout_state.dart';
import 'state/drafting_state.dart';
import 'state/scenario_state.dart';
import 'services/api_service.dart';
import 'services/settings_service.dart';
import 'services/backend_manager.dart';
import 'services/scenario_service.dart';
import 'theme.dart';
import 'core/keys.dart';
import 'core/app_event_manager.dart';
import 'widgets/shared/app_error_widget.dart';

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
        return AppErrorWidget(details: details);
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
      final configState = AppConfigState(settingsService: settingsService, apiService: apiService);
      final dataState = DataState();
      final solverState = SolverState(
        apiService: apiService,
      );
      final layoutState = LayoutState();
      final draftingState = DraftingState();

      final eventManager = AppEventManager(
        config: configState,
        data: dataState,
        solver: solverState,
        layout: layoutState,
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
              ChangeNotifierProvider.value(value: draftingState),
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
