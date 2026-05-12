import 'dart:async';
import 'package:flutter/material.dart';
import '../core/app_logger.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../state/data_state.dart';
import '../state/solver_state.dart';
import '../core/constants.dart';
import '../widgets/status_widgets.dart';
import '../widgets/sidebar/left_sidebar.dart';
import '../widgets/gantt/gantt_chart.dart';
import '../widgets/panels/details_panel.dart';
import '../state/layout_state.dart';
import '../models/planner_models.dart';
import '../widgets/projects_panel.dart';
import '../widgets/optimization_overlay.dart';
import '../widgets/panels/header_stats_row.dart';
import '../widgets/empty_state_view.dart';
import '../widgets/app_header.dart';
import '../core/date_utils.dart';

enum DrawerType { projects }

class PlannerScreen extends StatefulWidget {
  const PlannerScreen({super.key});

  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends State<PlannerScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  Timer? _healthTimer;
  DrawerType? _activeDrawer;

  @override
  void initState() {
    super.initState();
    _initBackend();
    _startHealthCheck();
  }

  Future<void> _initBackend() async {
    try {
      await context.read<SolverState>().initBackend();
    } catch (e) {
      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.error_outline, color: Colors.red),
                SizedBox(width: 12),
                Text("Errore Critico Backend"),
              ],
            ),
            content: SingleChildScrollView(
              child: Text(e.toString().replaceFirst("Exception: ", "")),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("HO CAPITO"),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  _initBackend();
                },
                child: const Text("RIPROVA"),
              ),
            ],
          ),
        );
      }
    }
  }

  void _startHealthCheck() {
    _healthTimer?.cancel();
    _healthTimer = Timer.periodic(AppConstants.healthCheckInterval, (_) {
      if (mounted) context.read<SolverState>().checkBackendHealth();
    });
  }

  @override
  void dispose() {
    _healthTimer?.cancel();
    if (mounted) {
      context.read<SolverState>().stopBackend();
    }
    super.dispose();
  }

  Future<void> _pickFile() async {
    final data = context.read<DataState>();
    try {
      FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls'],
      );

      if (result != null && result.files.single.path != null) {
        final path = result.files.single.path!;
        final success = await data.loadFile(path, (rawDate) {
          if (rawDate == null) return null;
          return formatDueDate(rawDate);
        });

        if (success && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Dati caricati correttamente")));
        } else if (mounted && data.lastError != null) {
          _showErrorSnackBar(data.lastError!.message);
        }
      }
    } catch (e) {
      if (mounted) _showErrorSnackBar("Errore durante l'apertura del file: $e");
    }
  }

  Future<void> _generatePlanning() async {
    try {
      AppLogger.info('PLANNER', "Avvio ottimizzazione agenda...");
      final solver = context.read<SolverState>();
      final success = await solver.optimize();
      if (success && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Agenda ottimizzata con successo!")));
      } else if (mounted && solver.lastError != null) {
        final errorMsg = solver.lastError!.message;
        
        // Determiniamo suggerimenti extra in base al contenuto dell'errore
        String tips = "";
        if (errorMsg.contains("tempo limite")) {
          tips = "\n\nSuggerimenti:\n• Aumenta il tempo limite nei Settings\n• Riduci i task con 'Preemption Lock'\n• Riduci il numero di task con data fissa\n• Aumenta la capacità (tecnici/straordinari)";
        } else if (errorMsg.contains("infeasible")) {
          tips = "\n\nSuggerimenti:\n• Verifica conflitti tra task fissi e assenze\n• Controlla se le chiusure aziendali bloccano task urgenti\n• Assicurati che ci siano abbastanza furgoni disponibili";
        }

        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.red),
                SizedBox(width: 12),
                Text("Esito Ottimizzazione"),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(errorMsg),
                  if (tips.isNotEmpty)
                    Text(
                      tips,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("CHIUDI"),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  _generatePlanning();
                },
                child: const Text("RIPROVA"),
              ),
            ],
          ),
        );
      }
    } catch (e, stack) {
      AppLogger.error('PLANNER', "CRITICAL ERROR durante ottimizzazione: $e");
      AppLogger.error('PLANNER', stack.toString());
      if (mounted) _showErrorSnackBar("Errore interno durante il calcolo: $e");
    }
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Theme.of(context).colorScheme.error)
    );
  }

  @override
  Widget build(BuildContext context) {
    final solver = context.watch<SolverState>();
    final data = context.watch<DataState>();
    
    return Scaffold(
      key: _scaffoldKey,
      endDrawer: _activeDrawer == DrawerType.projects ? const ProjectsPanel() : const DetailsPanel(),
      onEndDrawerChanged: (isOpen) { 
        if (!isOpen) {
          context.read<SolverState>().setSelectedTask(null);
          _activeDrawer = null;
        }
      },
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      ResponsiveAppHeader(
                        onPickFile: _pickFile,
                        onOptimize: _generatePlanning,
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: HeaderStatsRow(
                            onShowProjects: () {
                              setState(() { _activeDrawer = DrawerType.projects; });
                              _scaffoldKey.currentState?.openEndDrawer();
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (solver.lastError != null) 
                  Padding(padding: const EdgeInsets.all(16.0), child: ErrorCard(errorMessage: solver.lastError!.message)),
                Expanded(
                  child: Row(
                    children: [
                      const LeftSidebar(),
                      Expanded(
                        child: Container(
                          color: Theme.of(context).colorScheme.surface,
                          child: Consumer<LayoutState>(
                            builder: (context, layoutState, child) {
                              if (!data.isDataLoaded) {
                                return EmptyStateView(onPickFile: _pickFile);
                              }
                              
                              final layout = layoutState.ganttLayout;
                              if (layout == null) {
                                return Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.calendar_month_outlined, size: 80, color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.2)),
                                      const SizedBox(height: 16),
                                      const Text(
                                        "Nessun piano calcolato",
                                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                      ),
                                      const SizedBox(height: 8),
                                      const Text("Avvia l'ottimizzazione per visualizzare il piano di lavoro."),
                                    ],
                                  ),
                                );
                              }
                              
                              return GanttChart(layout: layout);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (solver.isOptimizing || solver.jobStatus == JobStatus.processing)
              OptimizationOverlay(solver: solver),
          ],
        ),
      ),
    );
  }
}
