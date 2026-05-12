import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'screens/planner_screen.dart';
import 'state/app_config_state.dart';
import 'state/data_state.dart';
import 'state/solver_state.dart';
import 'state/layout_state.dart';
import 'services/api_service.dart';
import 'services/settings_service.dart';
import 'services/backend_manager.dart';
import 'theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Gestione Errori Globale per evitare crash improvvisi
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

  // Inizializzazione Servizi
  final settingsService = await SettingsService.init();
  final apiService = ApiService();
  final backendManager = BackendManager();

  runApp(
    ExcludeSemantics(
      child: MultiProvider(
        providers: [
          Provider.value(value: apiService),
          Provider.value(value: settingsService),
          Provider.value(value: backendManager),
          ChangeNotifierProvider(
            create: (context) =>
                AppConfigState(settingsService: settingsService),
          ),
          ChangeNotifierProvider(create: (context) => DataState()),
          ChangeNotifierProxyProvider2<AppConfigState, DataState, SolverState>(
            create: (context) => SolverState(
              apiService: apiService,
              backendManager: backendManager,
            ),
            update: (context, config, data, solver) =>
                solver!..update(config, data),
          ),
          ChangeNotifierProxyProvider3<
            SolverState,
            DataState,
            AppConfigState,
            LayoutState
          >(
            create: (context) => LayoutState(),
            update: (context, solver, data, config, layout) =>
                layout!..update(solver, data, config),
          ),
        ],
        child: const AcPlannerApp(),
      ),
    ),
  );
}

class AcPlannerApp extends StatelessWidget {
  const AcPlannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AcPlanner',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const PlannerScreen(),
    );
  }
}
