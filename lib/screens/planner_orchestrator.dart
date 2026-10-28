// ignore_for_file: use_build_context_synchronously

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';

import '../core/app_logger.dart';
import '../core/constants.dart';
import '../core/event_bus.dart';
import '../core/keys.dart';
import '../core/date_utils.dart';

import '../state/data_state.dart';
import '../state/solver_state.dart';
import '../state/scenario_state.dart';
import '../state/app_config_state.dart';

import '../services/api_service.dart';
import '../services/backend_manager.dart';

import '../widgets/dialogs/index.dart';
import '../widgets/dialogs/column_mapping_dialog.dart';
import '../widgets/dialogs/import_diff_dialog.dart';
import '../widgets/shared/dialog_frame.dart';
import '../widgets/shared/dialog_buttons.dart';
import '../widgets/shared/app_notification.dart';
import '../widgets/shared/hover_button.dart';

mixin PlannerOrchestratorMixin<T extends StatefulWidget> on State<T> {
  Timer? _healthTimer;
  Timer? _autoSaveDebounce;
  StreamSubscription? _infeasibilitySub;

  void initOrchestrator() {
    initBackend();
    startHealthCheck();

    _infeasibilitySub = AppEventBus().on<InfeasibilityDetectedEvent>().listen((
      event,
    ) {
      if (mounted) {
        AppDialog.show(
          context: context,
          child: InfeasibleDialog(
            hints: event.hints,
            availableTaskIds: event.availableTaskIds,
            onSelectTask: (taskId) {
              Navigator.pop(context);
              context.read<SolverState>().setSelectedTask(taskId);
              scaffoldKey.currentState?.openEndDrawer();
            },
            onRelaxConstraints: () {
              Navigator.pop(context);
              scaffoldKey.currentState?.openEndDrawer();
            },
            onDismiss: () => Navigator.pop(context),
          ),
        );
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final providers = [
          context.read<AppConfigState>(),
          context.read<DataState>(),
        ];
        for (var p in providers) {
          p.addListener(triggerAutoSave);
        }
        autoRestoreScenario();
      }
    });
  }

  void disposeOrchestrator() {
    _infeasibilitySub?.cancel();
    _healthTimer?.cancel();
    _autoSaveDebounce?.cancel();
    try {
      final providers = [
        context.read<AppConfigState>(),
        context.read<DataState>(),
      ];
      for (var p in providers) {
        p.removeListener(triggerAutoSave);
      }
    } catch (_) {}
    if (mounted) {
      context.read<BackendManager>().stopBackend();
      context.read<SolverState>().checkBackendHealth();
    }
  }

  void triggerAutoSave() {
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

  Future<bool> loadScenarioHelper(String scenarioId) async {
    return await context.read<ScenarioState>().loadScenario(
      scenarioId: scenarioId,
      data: context.read<DataState>(),
      solver: context.read<SolverState>(),
      config: context.read<AppConfigState>(),
    );
  }

  Future<void> autoRestoreScenario() async {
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
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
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
                      onTap: () =>
                          Navigator.pop(context, false), // Rifiuta bozza
                      backgroundColor: Colors.red.withValues(alpha: 0.1),
                      hoverColorOverride: Colors.red.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                      enableShadow: false,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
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
                      onTap: () =>
                          Navigator.pop(context, true), // Ripristina bozza
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      hoverColorOverride: Color.lerp(
                        Theme.of(context).colorScheme.primary,
                        Colors.white,
                        0.15,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      enableShadow: true,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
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
          final draftDetails = await loadScenarioHelper('autosave_draft');
          if (draftDetails && mounted) {
            final refMonth = context.read<AppConfigState>().referenceMonth;
            final monthName = kItalianMonths[refMonth.month - 1];

            AppNotification.showInfo(
              context,
              "Ripristinato il programma di $monthName ${refMonth.year}",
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
          AppNotification.showSuccess(
            context,
            "Nuovo programma avviato",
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

  Future<void> initBackend() async {
    try {
      final backendManager = context.read<BackendManager>();
      final apiService = context.read<ApiService>();
      await backendManager.initBackend(apiService);

      if (mounted) {
        await context.read<SolverState>().checkBackendHealth();
        await context.read<AppConfigState>().fetchSolverSettingsRegistry();
        await context.read<AppConfigState>().fetchSolverSettingsMetadata();
      }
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
                    Text(
                      "Errore Critico Backend",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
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

  void startHealthCheck() {
    _healthTimer?.cancel();
    _healthTimer = Timer.periodic(AppConstants.healthCheckInterval, (_) {
      if (mounted) context.read<SolverState>().checkBackendHealth();
    });
  }

  Future<void> pickFile() async {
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
              width: 580,
              onClose: () => Navigator.pop(context, false),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const DialogHeader(
                    icon: Icons.calendar_month_rounded,
                    title: "Mantieni Calendario",
                    subtitle:
                        "È stata rilevata una programmazione (Gantt) esistente.\n"
                        "Vuoi mantenere e caricare la vecchia programmazione con i nuovi dati, oppure resettare il calendario e partire da zero?",
                  ),
                  const SizedBox(height: 24),
                  DialogConfirmFooter(
                    cancelLabel: "Resetta Calendario",
                    confirmLabel: "Mantieni Programmazione",
                    confirmIcon: Icons.event_available_rounded,
                    onCancel: () => Navigator.pop(context, false),
                    onConfirm: () => Navigator.pop(context, true),
                  ),
                ],
              ),
            ),
          );
          keepPreviousSchedule = confirm ?? true;
        }

        final parsedTasks = await data.parseFileTasks(
          path,
          (rawDate) => rawDate == null ? null : formatDueDate(rawDate),
        );

        if (parsedTasks != null && mounted) {
          final bool hasActiveTasks = data.tasks.isNotEmpty;

          if (hasActiveTasks) {
            final diffResult = data.computeDiffForTasks(parsedTasks);
            final confirmImport = await AppDialog.show<bool>(
              context: context,
              child: ImportDiffDialog(
                diff: diffResult,
                fileName: path.split(RegExp(r'[/\\]')).last,
                onConfirm: () => Navigator.pop(context, true),
                onCancel: () => Navigator.pop(context, false),
              ),
            );

            if (confirmImport != true) {
              AppNotification.showInfo(context, "Importazione annullata");
              return;
            }
          }

          if (!keepPreviousSchedule) {
            context.read<SolverState>().loadResults(
              schedule: null,
              formattedResults: null,
              solverDiagnostics: null,
              config: context.read<AppConfigState>(),
              data: context.read<DataState>(),
            );
            context.read<DataState>().clearModifiers();
          }

          data.applyImportedTasks(parsedTasks);
          AppNotification.showSuccess(
            context,
            "Dati caricati correttamente (${parsedTasks.length} cantieri)",
          );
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
                      config: context.read<AppConfigState>(),
                      data: context.read<DataState>(),
                    );
                    context.read<DataState>().clearModifiers();
                  }
                  AppNotification.showSuccess(
                    context,
                    "Dati caricati con mappatura personalizzata",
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
                  AppNotification.showError(context, data.lastError!.message);
                }
              },
            ),
          );
        } else if (mounted && data.lastError != null) {
          AppNotification.showError(context, data.lastError!.message);
        }
      }
    } catch (e) {
      if (mounted) {
        AppNotification.showError(
          context,
          "Errore durante l'apertura del file: $e",
        );
      }
    }
  }

  Future<void> generatePlanning() async {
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
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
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
        AppNotification.showSuccess(
          context,
          "Agenda ottimizzata con successo!",
        );
        triggerAutoSave();
      }
    } catch (e, stack) {
      AppLogger.error('PLANNER', "CRITICAL ERROR durante ottimizzazione: $e");
      AppLogger.error('PLANNER', stack.toString());
      if (mounted) {
        AppNotification.showError(
          context,
          "Errore interno durante il calcolo: $e",
        );
      }
    }
  }

  Future<void> createTuningVariant() async {
    final scenarioState = context.read<ScenarioState>();
    final active = scenarioState.activeScenario;
    if (active == null) return;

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
        await loadScenarioHelper(newScenario.id);
      }

      AppNotification.showInfo(
        context,
        "Variante creata. Ora modifica 1-2 pesi e rilancia il solver.",
        duration: const Duration(seconds: 5),
      );

      AppLogger.info(
        'PLANNER',
        'PLANNER_TUNING_VARIANT_CREATED source=${active.id} targetName="$newName"',
      );
    } else if (mounted) {
      AppNotification.showError(
        context,
        "Errore durante la creazione della variante: ${scenarioState.lastScenarioError?.message ?? 'errore sconosciuto'}",
      );
    }
  }

  void confirmNewCalculation() {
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
            const DialogHeader(
              title: "Nuovo Calcolo",
              icon: Icons.warning_amber_rounded,
              headerColor: Colors.orange,
            ),
            const SizedBox(height: 16),
            const Text(
              "Vuoi davvero ripulire l'area di lavoro corrente? Qualsiasi dato non salvato andrà perso e l'autosave verrà eliminata.",
              style: TextStyle(height: 1.4),
            ),
            const SizedBox(height: 24),
            DialogConfirmFooter(
              confirmLabel: "Ripulisci Area Lavoro",
              isDanger: true,
              confirmIcon: Icons.delete_outline_rounded,
              onCancel: () => Navigator.pop(context),
              onConfirm: () async {
                Navigator.pop(context);
                await scenario.resetWorkspace(
                  data: data,
                  solver: solver,
                  config: config,
                );
                if (context.mounted) {
                  AppNotification.showInfo(
                    context,
                    "Area di lavoro ripulita con successo.",
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
