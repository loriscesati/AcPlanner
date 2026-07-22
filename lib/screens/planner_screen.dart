// ignore_for_file: use_build_context_synchronously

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
import '../widgets/optimization_overlay.dart';
import '../widgets/panels/header_stats_row.dart'; // DashboardStrip (rinominato)
import '../widgets/dialogs/task_management_dialog.dart';
import '../widgets/shared/dialog_frame.dart';
import '../widgets/shared/hover_button.dart';
import '../widgets/dialogs/column_mapping_dialog.dart';
import '../widgets/empty_state_view.dart';
import '../widgets/app_header.dart';
import '../core/date_utils.dart';
import '../core/keys.dart';
import '../state/scenario_state.dart';
import '../state/app_config_state.dart';

class PlannerScreen extends StatefulWidget {
  const PlannerScreen({super.key});

  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends State<PlannerScreen> {
  Timer? _healthTimer;
  Timer? _autoSaveDebounce;

  @override
  void initState() {
    super.initState();
    _initBackend();
    _startHealthCheck();

    // Sanity check/assert: listener registrati una sola volta e auto-save/restore attivi
    assert(mounted, 'Sanity check: PlannerScreen must be mounted during init');

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final providers = [
          context.read<AppConfigState>(),
          context.read<DataState>(),
        ];
        for (var p in providers) {
          p.addListener(_triggerAutoSave);
        }
        _autoRestoreScenario();
      }
    });
  }

  void _triggerAutoSave() {
    _autoSaveDebounce?.cancel();
    _autoSaveDebounce = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        context.read<ScenarioState>().autoSave(
          data: context.read<DataState>(),
          solver: context.read<SolverState>(),
          config: context.read<AppConfigState>(),
        );
      }
    });
  }

  // Helper locale riusabile per caricare gli scenari nel workspace
  Future<bool> _loadScenarioHelper(String scenarioId) async {
    return await context.read<ScenarioState>().loadScenario(
      scenarioId: scenarioId,
      data: context.read<DataState>(),
      solver: context.read<SolverState>(),
      config: context.read<AppConfigState>(),
    );
  }

  // Helper locale riusabile per la visualizzazione uniforme di feedback a schermo.
  void _showSnackBar({
    required String message,
    IconData? icon,
    Color? backgroundColor,
    Duration duration = const Duration(seconds: 4),
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, color: Colors.white),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        backgroundColor:
            backgroundColor ?? Theme.of(context).colorScheme.primary,
        behavior: SnackBarBehavior.floating,
        duration: duration,
      ),
    );
  }

  Future<void> _autoRestoreScenario() async {
    try {
      final scenarioState = context.read<ScenarioState>();
      final exists = await scenarioState.hasAutoSaveDraft();
      if (exists && mounted) {
        AppLogger.info(
          'PLANNER_SCREEN',
          "Rilevata bozza di autosave, richiesta di conferma...",
        );

        final confirm = await AppDialog.show<bool>(
          context: context,
          child: BaseDialogFrame(
            width: 540,
            onClose: null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.restore_rounded, color: Colors.blue, size: 28),
                    SizedBox(width: 12),
                    Text(
                      "Ripristina Bozza",
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  "È stata rilevata una programmazione salvata in precedenza.\n\n"
                  "Desideri ripristinare il calendario precedente o iniziare con un programma da zero?",
                  style: TextStyle(height: 1.4),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    HoverButton(
                      onTap: () => Navigator.pop(context, false), // Rifiuta bozza
                      backgroundColor: Colors.red.withValues(alpha: 0.1),
                      hoverColorOverride: Colors.red.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                      enableShadow: false,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Text(
                          "INIZIA DA ZERO",
                          style: TextStyle(
                            color: Colors.red,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    HoverButton(
                      onTap: () => Navigator.pop(context, true), // Ripristina bozza
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      hoverColorOverride: Color.lerp(Theme.of(context).colorScheme.primary, Colors.white, 0.15),
                      borderRadius: BorderRadius.circular(10),
                      enableShadow: true,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        child: Text(
                          "RIPRISTINA CALENDARIO",
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );

        if (confirm == true && mounted) {
          final draftDetails = await _loadScenarioHelper('autosave_draft');
          if (draftDetails && mounted) {
            final refMonth = context.read<AppConfigState>().referenceMonth;
            final monthName = kItalianMonths[refMonth.month - 1];

            _showSnackBar(
              message:
                  "Ripristinato il programma di $monthName ${refMonth.year}",
              icon: Icons.restore_rounded,
              backgroundColor: Theme.of(context).colorScheme.secondary,
              duration: const Duration(seconds: 5),
            );
          }
          scenarioState.clearActiveScenario();
        } else if (confirm == false && mounted) {
          await scenarioState.resetWorkspace(
            data: context.read<DataState>(),
            solver: context.read<SolverState>(),
            config: context.read<AppConfigState>(),
          );
          _showSnackBar(
            message: "Nuovo programma avviato",
            icon: Icons.add_rounded,
            backgroundColor: Theme.of(context).colorScheme.primary,
            duration: const Duration(seconds: 3),
          );
        }
      }
    } catch (e) {
      AppLogger.error(
        'PLANNER_SCREEN',
        "Errore durante il ripristino automatico: $e",
      );
    }
  }

  Future<void> _initBackend() async {
    try {
      await context.read<SolverState>().initBackend();
    } catch (e) {
      if (mounted) {
        AppDialog.show(
          context: context,
          child: BaseDialogFrame(
            width: 520,
            onClose: () => Navigator.pop(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.error_outline, color: Colors.red, size: 28),
                    SizedBox(width: 12),
                    Text("Errore Critico Backend", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                  ],
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 250),
                  child: SingleChildScrollView(
                    child: Text(e.toString().replaceFirst("Exception: ", "")),
                  ),
                ),
              ],
            ),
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
    _autoSaveDebounce?.cancel();
    try {
      final providers = [
        context.read<AppConfigState>(),
        context.read<DataState>(),
      ];
      for (var p in providers) {
        p.removeListener(_triggerAutoSave);
      }
    } catch (_) {}
    if (mounted) {
      context.read<SolverState>().stopBackend();
    }
    super.dispose();
  }

  Future<void> _pickFile() async {
    final data = context.read<DataState>();
    if (data.isParsing) return;
    try {
      FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls', 'csv', 'ods'],
      );

      if (result != null && result.files.single.path != null) {
        final path = result.files.single.path!;

        final solver = context.read<SolverState>();
        final hasPreviousSchedule =
            solver.schedule != null && solver.schedule!.isNotEmpty;

        bool keepPreviousSchedule = true;
        if (hasPreviousSchedule && mounted) {
          final confirm = await AppDialog.show<bool>(
            context: context,
            child: BaseDialogFrame(
              width: 540,
              onClose: () => Navigator.pop(context, false),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.calendar_month_rounded,
                        color: Colors.blue,
                        size: 28,
                      ),
                      SizedBox(width: 12),
                      Text(
                        "Mantieni Calendario",
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "È stata rilevata una programmazione (Gantt) esistente.\n\n"
                    "Vuoi mantenere e caricare la vecchia programmazione con i nuovi dati, oppure resettare il calendario e partire da zero?",
                    style: TextStyle(height: 1.4),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false), // Resetta
                        child: const Text(
                          "RESETTA CALENDARIO",
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(context, true), // Mantieni
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text("MANTIENI PROGRAMMAZIONE"),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
          keepPreviousSchedule = confirm ?? true;
        }

        final success = await data.loadFile(
          path,
          (rawDate) => rawDate == null ? null : formatDueDate(rawDate),
        );

        if (success && mounted) {
          if (!keepPreviousSchedule) {
            context.read<SolverState>().loadResults(
              schedule: null,
              formattedResults: null,
              solverDiagnostics: null,
            );
            context.read<DataState>().clearModifiers();
          }

          _showSnackBar(message: "Dati caricati correttamente");
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              AppDialog.show(
                context: context,
                child: const TaskManagementDialog(),
              );
            }
          });
        } else if (mounted && data.needsColumnMapping) {
          AppDialog.show(
            context: context,
            child: ColumnMappingDialog(
              headers: data.fileHeaders,
              onCancel: () {
                Navigator.pop(context);
                data.resetMappingState();
              },
              onConfirm: (customMapping) async {
                Navigator.pop(context);
                final successWithMapping = await data.loadFileWithMapping(
                  customMapping,
                );
                if (successWithMapping && mounted) {
                  if (!keepPreviousSchedule) {
                    context.read<SolverState>().loadResults(
                      schedule: null,
                      formattedResults: null,
                      solverDiagnostics: null,
                    );
                    context.read<DataState>().clearModifiers();
                  }
                  _showSnackBar(
                    message: "Dati caricati con mappatura personalizzata",
                  );
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      AppDialog.show(
                        context: context,
                        child: const TaskManagementDialog(),
                      );
                    }
                  });
                } else if (mounted && data.lastError != null) {
                  _showErrorSnackBar(data.lastError!.message);
                }
              },
            ),
          );
        } else if (mounted && data.lastError != null) {
          _showErrorSnackBar(data.lastError!.message);
        }
      }
    } catch (e) {
      if (mounted) _showErrorSnackBar("Errore durante l'apertura del file: $e");
    }
  }

  Future<void> _generatePlanning() async {
    final data = context.read<DataState>();
    final config = context.read<AppConfigState>();

    if (data.hasValidationErrors(config)) {
      if (mounted) {
        AppDialog.show(
          context: context,
          child: BaseDialogFrame(
            width: 540,
            onClose: () => Navigator.pop(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.orange,
                      size: 28,
                    ),
                    SizedBox(width: 12),
                    Text(
                      "Vincoli Incompatibili",
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  "Impossibile avviare l'ottimizzazione perché sono presenti errori nei vincoli dei cantieri.\n\n"
                  "Correggi le anomalie evidenziate in rosso per consentire la generazione di un piano coerente.",
                  style: TextStyle(height: 1.4),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text("ANNULLA"),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        AppDialog.show(
                          context: context,
                          child: const TaskManagementDialog(),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text("APRI VINCOLI"),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }
      return;
    }

    try {
      AppLogger.info('PLANNER', "Avvio ottimizzazione agenda...");
      final solver = context.read<SolverState>();
      final success = await solver.optimize(
        config: context.read<AppConfigState>(),
        dataState: context.read<DataState>(),
      );
      if (success && mounted) {
        _showSnackBar(message: "Agenda ottimizzata con successo!");
        _triggerAutoSave();
      }
    } catch (e, stack) {
      AppLogger.error('PLANNER', "CRITICAL ERROR durante ottimizzazione: $e");
      AppLogger.error('PLANNER', stack.toString());
      if (mounted) _showErrorSnackBar("Errore interno durante il calcolo: $e");
    }
  }

  // REVIEW_DUPLICATE_CANDIDATE: simplified wrapper for error feedback.
  void _showErrorSnackBar(String message) {
    _showSnackBar(
      message: message,
      backgroundColor: Theme.of(context).colorScheme.error,
    );
  }

  Future<void> _createTuningVariant() async {
    final scenarioState = context.read<ScenarioState>();
    final active = scenarioState.activeScenario;
    if (active == null) return;

    final theme = Theme.of(context);
    final String newName =
        "${active.name} - tuning ${DateTime.now().hour}:${DateTime.now().minute}";

    final success = await scenarioState.duplicateScenario(
      sourceScenarioId: active.id,
      newName: newName,
    );

    if (success && mounted) {
      final newScenario = scenarioState.scenarios.firstWhere(
        (s) => s.name == newName,
        orElse: () => active,
      );

      if (newScenario != active) {
        await _loadScenarioHelper(newScenario.id);
      }

      _showSnackBar(
        message: "Variante creata. Ora modifica 1-2 pesi e rilancia il solver.",
        icon: Icons.tune_rounded,
        backgroundColor: theme.colorScheme.secondary,
        duration: const Duration(seconds: 5),
      );

      AppLogger.info(
        'PLANNER',
        'PLANNER_TUNING_VARIANT_CREATED source=${active.id} targetName="$newName"',
      );
    } else if (mounted) {
      _showErrorSnackBar(
        "Errore durante la creazione della variante: ${scenarioState.lastScenarioError?.message ?? 'errore sconosciuto'}",
      );
    }
  }

  void _confirmNewCalculation() {
    final data = context.read<DataState>();
    final solver = context.read<SolverState>();
    final config = context.read<AppConfigState>();
    final scenario = context.read<ScenarioState>();

    AppDialog.show(
      context: context,
      child: BaseDialogFrame(
        width: 540,
        onClose: () => Navigator.pop(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
                SizedBox(width: 10),
                Text(
                  "Nuovo Calcolo",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              "Vuoi davvero ripulire l'area di lavoro corrente? Qualsiasi dato non salvato andrà perso e l'autosave verrà eliminata.",
              style: TextStyle(height: 1.4),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Annulla"),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    await scenario.resetWorkspace(
                      data: data,
                      solver: solver,
                      config: config,
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            "Area di lavoro ripulita ed autosave rimossa.",
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text("Inizia Nuovo"),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final solver = context.watch<SolverState>();
    final data = context.watch<DataState>();

    return Scaffold(
      key: scaffoldKey,
      endDrawer: const DetailsPanel(),
      onEndDrawerChanged: (isOpen) {
        if (!isOpen) {
          context.read<SolverState>().setSelectedTask(null);
        }
      },
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                // Riga 1: Command Bar (Logo + Menu Azioni + OTTIMIZZA)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border(
                      bottom: BorderSide(
                        color: Theme.of(
                          context,
                        ).colorScheme.outlineVariant.withValues(alpha: 0.3),
                      ),
                    ),
                  ),
                  child: ResponsiveAppHeader(
                    onPickFile: _pickFile,
                    onOptimize: _generatePlanning,
                    onTuning:
                        context.watch<ScenarioState>().activeScenario != null
                        ? _createTuningVariant
                        : null,
                    onNewCalculation: data.isDataLoaded
                        ? _confirmNewCalculation
                        : null,
                  ),
                ),
                // Riga 2: Dashboard Strip (KPI Cards)
                if (context.watch<LayoutState>().showKpis && data.isDataLoaded)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      border: Border(
                        bottom: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                    child: const DashboardStrip(),
                  ),
                if (solver.lastError != null)
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: ErrorCard(errorMessage: solver.lastError!.message),
                  ),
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
                                      Icon(
                                        Icons.calendar_month_outlined,
                                        size: 80,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.2),
                                      ),
                                      const SizedBox(height: 16),
                                      const Text(
                                        "Nessun piano calcolato",
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      const Text(
                                        "Avvia l'ottimizzazione per visualizzare il piano di lavoro.",
                                      ),
                                    ],
                                  ),
                                );
                              }

                              if (context.watch<AppConfigState>().isSidebarAnimating) {
                                return Container(
                                  color: Theme.of(context).colorScheme.surface,
                                );
                              }

                              return RepaintBoundary(
                                child: GanttChart(layout: layout),
                              );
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
            if (data.isParsing)
              Container(
                color: Colors.black.withValues(alpha: 0.4),
                child: Center(
                  child: Card(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    margin: const EdgeInsets.all(32),
                    elevation: 12,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 40,
                        vertical: 32,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 20),
                          Text(
                            "Elaborazione file Excel...",
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            "Lettura e parsing dei dati in corso in background.",
                            style: TextStyle(color: Colors.grey, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
