import 'dart:async';
import 'package:flutter/material.dart';
import '../core/app_logger.dart';
import '../services/api_service.dart';
import '../models/planner_models.dart';
import '../core/failure.dart';
import '../services/backend_manager.dart';
import 'app_config_state.dart';
import 'data_state.dart';
import '../services/kpi_engine.dart';
import '../core/keys.dart';
import '../widgets/dialogs/index.dart';
import '../widgets/shared/dialog_frame.dart';
import '../core/event_bus.dart';

class SolverState extends ChangeNotifier {
  final ApiService _apiService;
  final BackendManager _backendManager;

  // States injected via ProxyProvider
  AppConfigState? _config;
  DataState? _data;

  List<ScheduleEntry>? _schedule;
  String? _selectedTaskId;
  TaskModel? _swapSource;
  bool _isOptimizing = false;
  final ValueNotifier<int> rawProgress = ValueNotifier(0);
  final ValueNotifier<double> displayProgress = ValueNotifier(0.0);
  Timer? _slowFillTimer;
  String? _currentJobId;
  bool _isBackendRunning = false;
  Failure? _lastError;
  List<Map<String, dynamic>>? _formattedResults;
  Map<String, dynamic>? _solverDiagnostics;
  JobStatus _jobStatus = JobStatus.idle;
  LastRunSummary? _lastRunSummary;
  Map<String, dynamic>? _backendKpis;
  List<dynamic>? _backendGanttGrid;

  bool _isSolverLocked = false;

  // Centralized KpiResult cache
  KpiResult _kpiResult = const KpiResult(
    plannedHours: 0.0,
    theoreticalCapacity: 0.0,
    saturationIndex: 0.0,
    completionRate: 0.0,
    completedTasks: 0,
    totalProjects: 0,
    vansAvailable: 0.0,
    vansTotal: 0,
    vansUtilization: 1.0,
    warningMezzi: false,
    isCapacityZero: false,
    isTaskTotalZero: false,
    totalNeededDays: 0,
    totalPlannedDays: 0,
  );
  List<String> _infeasibilityHints = [];

  SolverState({
    required ApiService apiService,
    required BackendManager backendManager,
  }) : _apiService = apiService,
       _backendManager = backendManager;

  // Getters
  List<ScheduleEntry>? get schedule => _schedule;
  String? get selectedTaskId => _selectedTaskId;
  TaskModel? get swapSource => _swapSource;
  bool get isOptimizing => _isOptimizing;
  bool get isBackendRunning => _isBackendRunning;
  Failure? get lastError => _lastError;
  List<Map<String, dynamic>>? get formattedResults => _formattedResults;
  Map<String, dynamic>? get solverDiagnostics => _solverDiagnostics;
  JobStatus get jobStatus => _jobStatus;
  bool get isSolverLocked => _isSolverLocked;
  LastRunSummary? get lastRunSummary => _lastRunSummary;
  Map<String, dynamic>? get backendKpis => _backendKpis;
  List<dynamic>? get backendGanttGrid => _backendGanttGrid;
  KpiResult get kpiResult => _kpiResult;

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: PURE
  // POSSIBLE_DUPLICATE_WITH: none
  double getPianificate(String taskId) {
    if (_schedule == null) return 0.0;
    return _schedule!
        .where((e) => e.taskId == taskId)
        .fold(0.0, (sum, e) => sum + e.hours);
  }

  String? get jobId => _currentJobId;

  // New Reactive KPI Getters
  double get currentSaturation => _kpiResult.saturationIndex;
  double get currentCompletionRate => _kpiResult.completionRate;
  int get completedTasksCount => _kpiResult.completedTasks;
  int get totalProjectsCount => _kpiResult.totalProjects;

  double get saturationPercentage => _kpiResult.saturationIndex / 100.0;
  double get completionPercentage => _kpiResult.completionRate;
  double get vansRatio => _kpiResult.vansTotal > 0
      ? _kpiResult.vansAvailable / _kpiResult.vansTotal
      : 1.0;
  double get vansUtilization => _kpiResult.vansUtilization;
  String get vansText {
    final int pct = (_kpiResult.vansUtilization * 100).toInt();
    final double vansUsed = _kpiResult.vansTotal - _kpiResult.vansAvailable;
    return _kpiResult.vansTotal > 0
        ? "${vansUsed.toStringAsFixed(1)} su ${_kpiResult.vansTotal} ($pct%)"
        : "—";
  }

  bool get hasVansWarning => _kpiResult.warningMezzi;
  int get totalNeededDays => _kpiResult.totalNeededDays;
  int get totalPlannedDays => _kpiResult.totalPlannedDays;

  bool get isCapacityZero => _kpiResult.isCapacityZero;
  bool get isTaskTotalZero => _kpiResult.isTaskTotalZero;
  List<String> get infeasibilityHints => _infeasibilityHints;

  String get saturationText => _kpiResult.isCapacityZero
      ? "—"
      : "${_kpiResult.saturationIndex.toStringAsFixed(1)}%";
  String get completionText => _kpiResult.isTaskTotalZero
      ? "—"
      : "${(_kpiResult.completionRate * 100).toStringAsFixed(1)}%";

  // OWNER_CANDIDATE: KpiEngine (calculation), SolverState (reactive UI exposure)
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (mutates KPI caches and notifies listeners)
  // POSSIBLE_DUPLICATE_WITH: LayoutState._calculateKpis() (calculates overlapping metrics from graphical results)
  // SUSPICIOUS AREA: Calcolo KPI duplicato di KpiEngine / Trasformazione dati che dovrebbe stare in service/engine.
  // SolverState stores raw cached KPI values like _saturation, _completion, etc., and reformats them for UI representation.
  void _recalculateKpis() {
    if (_config == null || _data == null) {
      const defaultKpi = KpiResult(
        plannedHours: 0.0,
        theoreticalCapacity: 0.0,
        saturationIndex: 0.0,
        completionRate: 0.0,
        completedTasks: 0,
        totalProjects: 0,
        vansAvailable: 0.0,
        vansTotal: 0,
        vansUtilization: 1.0,
        warningMezzi: false,
        isCapacityZero: false,
        isTaskTotalZero: false,
        totalNeededDays: 0,
        totalPlannedDays: 0,
      );
      if (_kpiResult != defaultKpi) {
        _kpiResult = defaultKpi;
        notifyListeners();
      }
      return;
    }

    final newKpi = KpiEngine.calculate(
      tasks: _data!.tasks,
      schedule: _schedule,
      config: _config!,
      modifiers: _data!.modifiers,
      solverDiagnostics: _solverDiagnostics,
      backendKpis: _backendKpis,
    );

    if (newKpi == _kpiResult) {
      return;
    }
    _kpiResult = newKpi;
    notifyListeners();
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (triggers recalculation)
  // POSSIBLE_DUPLICATE_WITH: none
  void forceRecalculate() {
    _recalculateKpis();
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (mutates schedule, triggers recalculation and notifyListeners)
  // POSSIBLE_DUPLICATE_WITH: none
  void setScheduleForTesting(List<ScheduleEntry> testSchedule) {
    _schedule = testSchedule;
    _recalculateKpis();
    notifyListeners();
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (mutates schedule and results, recalculates and notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void loadResults({
    required List<ScheduleEntry>? schedule,
    required List<Map<String, dynamic>>? formattedResults,
    Map<String, dynamic>? solverDiagnostics,
    Map<String, dynamic>? backendKpis,
    List<dynamic>? backendGanttGrid,
  }) {
    _schedule = schedule;
    _formattedResults = formattedResults;
    _solverDiagnostics = solverDiagnostics;
    _backendKpis = backendKpis;
    _backendGanttGrid = backendGanttGrid;
    _recalculateKpis();
    if (_schedule != null && _schedule!.isNotEmpty) {
      _updateLastRunSummary();
    }
    notifyListeners();
  }

  Future<void> recomputeKPIsFromServer() async {
    if (_config == null ||
        _data == null ||
        _schedule == null ||
        _schedule!.isEmpty) {
      return;
    }

    try {
      final tasksMap = _data!.tasks
          .map((t) => t.toJson(hMax: _config!.hMax))
          .toList();
      final globalSettings = _getOptimizationSettings();
      final capacityModifiers = _data!.modifiers.entries
          .where((e) => !e.value.isEmpty)
          .map((e) => e.value.toMap(e.key))
          .toList();
      final yy = (_config!.referenceMonth.year % 100).toString().padLeft(
        2,
        '0',
      );
      final mm = _config!.referenceMonth.month.toString().padLeft(2, '0');
      final startDate = "$yy$mm";
      final scheduleMap = _schedule!.map((e) => e.toMap()).toList();

      final result = await _apiService.recomputePlanning(
        tasks: tasksMap,
        globalSettings: globalSettings,
        capacityModifiers: capacityModifiers,
        startDate: startDate,
        schedule: scheduleMap,
      );

      result.fold(
        onSuccess: (data) {
          _apiService.validateIncomingPayload(data);

          final Map<String, dynamic> kpis =
              data['kpis'] as Map<String, dynamic>;
          final List<dynamic> ganttGrid = data['gantt_grid'] as List<dynamic>;

          loadResults(
            schedule: _schedule,
            formattedResults: _formattedResults,
            solverDiagnostics: _solverDiagnostics,
            backendKpis: kpis,
            backendGanttGrid: ganttGrid,
          );
        },
        onError: (failure) {
          AppLogger.error(
            'SOLVER_STATE',
            "Errore nel ricalcolo dei KPI dal server: ${failure.message}",
          );
        },
      );
    } catch (e) {
      AppLogger.error(
        'SOLVER_STATE',
        "Eccezione durante il ricalcolo dei KPI dal server: $e",
      );
    }
  }

  void setDependencies(AppConfigState config, DataState data) {
    _config = config;
    _data = data;
  }

  void handleConfigUpdated(AppConfigState config) {
    _config = config;
    _recalculateKpis();
  }

  void handleDataUpdated(DataState data) {
    _data = data;
    _recalculateKpis();
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (mutates optimizing state, cancels slow fill, notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void setOptimizing(bool value) {
    _isOptimizing = value;
    if (!value &&
        _jobStatus != JobStatus.failed &&
        _jobStatus != JobStatus.completed) {
      _jobStatus = JobStatus.idle;
      rawProgress.value = 0;
      displayProgress.value = 0.0; // Scala 0-100
      _stopSlowFill();
    }
    notifyListeners();
  }

  // OWNER_CANDIDATE: Progress Tracker (UI/Presentation helper)
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (initializes slow progress timer)
  // POSSIBLE_DUPLICATE_WITH: none
  // SUSPICIOUS AREA: Logica UI che non dovrebbe stare nello state.
  // Controls a periodic timer to animate progress when backend updates are slow, which is presentation logic.
  void _startSlowFill() {
    _slowFillTimer?.cancel();
    _slowFillTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (_jobStatus == JobStatus.processing && displayProgress.value < 99.0) {
        displayProgress.value = (displayProgress.value + 0.1).clamp(0.0, 99.0);
      } else {
        timer.cancel();
      }
    });
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (cancels active timer)
  // POSSIBLE_DUPLICATE_WITH: none
  // SUSPICIOUS AREA: Logica UI che non dovrebbe stare nello state.
  // Manage helper timer for progress presentation.
  void _stopSlowFill() {
    _slowFillTimer?.cancel();
    _slowFillTimer = null;
  }

  // OWNER_CANDIDATE: Progress Tracker (UI/Presentation helper)
  // PURE_OR_SIDE_EFFECT: PURE
  // POSSIBLE_DUPLICATE_WITH: none
  // SUSPICIOUS AREA: Logica UI che non dovrebbe stare nello state.
  // Progress remapping and display scaling is visual-only mapping logic that should ideally reside in a UI widget or ViewModel rather than state.
  double _remapProgress(int progressInt) {
    double real = progressInt / 100.0;
    double uiProgress;

    if (real <= 0.80) {
      uiProgress = real * 50.0; // 0.80 -> 40.0
    } else {
      uiProgress = 40.0 + (real - 0.80) * 300.0; // 1.0 -> 40 + 60 = 100
    }

    return uiProgress.clamp(0.0, 100.0);
  }

  // OWNER_CANDIDATE: Progress Tracker (UI/Presentation helper)
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (updates remapped progress, starts timer if needed)
  // POSSIBLE_DUPLICATE_WITH: none
  // SUSPICIOUS AREA: Logica UI che non dovrebbe stare nello state.
  // Handles timing threshold checks and visual clamping for progress indicator, mixing UI presentation with state.
  void _updateDisplayedProgress(
    int newProgress,
    double elapsedSeconds,
    double userMaxTime,
  ) {
    double remapped = _remapProgress(newProgress);

    // Fix 3 — Progress remapping scala 0-100
    if (elapsedSeconds > userMaxTime && remapped < 99.0) {
      AppLogger.trace(
        'SOLVER',
        '[PROGRESS_CLAMP] raw=$newProgress remapped=${remapped.toStringAsFixed(1)} clamped=99',
      );
      remapped = 99.0;
    }

    if (remapped > displayProgress.value) {
      displayProgress.value = remapped;
    }

    // Auto-completamento se siamo vicini al tempo limite e non arrivano update
    if (displayProgress.value >= 90.0 && _jobStatus == JobStatus.processing) {
      if (elapsedSeconds > userMaxTime * 0.95) {
        displayProgress.value = (displayProgress.value + 0.1).clamp(90.0, 99.0);
      }
      if (_slowFillTimer == null) {
        _startSlowFill();
      }
    }
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (mutates job status, notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void setJobStatus(JobStatus status) {
    _jobStatus = status;
    notifyListeners();
  }

  void setBackendRunning(bool value) {
    if (_isBackendRunning != value) {
      _isBackendRunning = value;
      notifyListeners();
      if (!value) {
        AppLogger.warn(
          'BACKEND',
          'Backend offline — ottimizzazione non disponibile',
        );
      }
      if (value) {
        _fetchAndApplySettingsSchema();
      }
    }
  }

  Future<void> _fetchAndApplySettingsSchema() async {
    final result = await _apiService.getSettingsSchema();
    result.fold(
      onSuccess: (schema) {
        SolverMetadataRegistry.updateFromSchema(schema);
        // Notifichiamo i listeners nel caso in cui i default caricati nel dialog debbano aggiornarsi
        notifyListeners();
      },
      onError: (failure) {
        AppLogger.warn(
          'SOLVER',
          'Impossibile caricare lo schema dei settings dal backend: ${failure.message}',
        );
      },
    );
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (mutates last error state, notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void setLastError(Failure? failure) {
    _lastError = failure;
    notifyListeners();
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (mutates selected task ID, notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void setSelectedTask(String? taskId) {
    _selectedTaskId = taskId;
    notifyListeners();
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (sets/clears swap source task, notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void setSwapSource(TaskModel? task) {
    _swapSource = task;
    AppLogger.info(
      'SOLVER',
      task != null
          ? '[SWAP_MODE] Source set: ${task.id} customVector=${task.customVector}'
          : '[SWAP_MODE] Source cleared',
    );
    notifyListeners();
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (swaps StartDate_User_j between two TaskModels in the data state, triggers recomputations and notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  bool executeSwap(TaskModel target) {
    if (_swapSource == null || _data == null) return false;
    final source = _swapSource!;
    if (source.id == target.id) {
      setSwapSource(null);
      return false;
    }

    AppLogger.info(
      'SOLVER',
      '[SWAP_EXECUTE_DATA] swapping StartDate_User_j between source=${source.id} (${source.startDateUserJ}) and target=${target.id} (${target.startDateUserJ})',
    );

    final sourceDate = source.startDateUserJ;
    final targetDate = target.startDateUserJ;

    // Mutiamo lo stato dei task nel SSOT (DataState)
    _data!.updateTaskProperty(source.id, (t) => t.copyWith(
      startDateUserJ: targetDate,
      isManualModification: true,
    ));

    _data!.updateTaskProperty(target.id, (t) => t.copyWith(
      startDateUserJ: sourceDate,
      isManualModification: true,
    ));

    // Inoltre scambiamo anche lo schedule locale (visualizzato nel Gantt prima di una nuova ottimizzazione)
    executeScheduleSwap(source, target);

    _swapSource = null;
    _recalculateKpis();
    notifyListeners();

    // Sincronizza i KPI e la GanttGrid reali richiamando l'endpoint di recompute sul backend
    recomputeKPIsFromServer();
    return true;
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (swaps ScheduleEntry taskIds between source and target, notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  bool executeScheduleSwap(TaskModel source, TaskModel target) {
    if (_schedule == null) return false;

    AppLogger.info(
      'SOLVER',
      '[SWAP_SCHEDULE_EXECUTE] source=${source.id} target=${target.id}',
    );

    // Swap taskId nei ScheduleEntry dei due task
    final updated = _schedule!.map((entry) {
      if (entry.taskId == source.id) {
        return ScheduleEntry(
          date: entry.date,
          technicianId: entry.technicianId,
          taskId: target.id,
          hours: entry.hours,
          workingDaysNeeded: entry.workingDaysNeeded,
          workingDaysPlanned: entry.workingDaysPlanned,
          isCompletedReal: entry.isCompletedReal,
          isCompletedSolver: entry.isCompletedSolver,
          progressReal: entry.progressReal,
        );
      } else if (entry.taskId == target.id) {
        return ScheduleEntry(
          date: entry.date,
          technicianId: entry.technicianId,
          taskId: source.id,
          hours: entry.hours,
          workingDaysNeeded: entry.workingDaysNeeded,
          workingDaysPlanned: entry.workingDaysPlanned,
          isCompletedReal: entry.isCompletedReal,
          isCompletedSolver: entry.isCompletedSolver,
          progressReal: entry.progressReal,
        );
      }
      return entry;
    }).toList();

    _schedule = updated;
    return true;
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (sets lock state, logs and notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void lockSolver(String taskId) {
    assert(!_isSolverLocked, "Solver must be unlocked before locking");
    _isSolverLocked = true;
    AppLogger.info(
      'SOLVER',
      '[DND_LOCK] timestamp=${DateTime.now().toIso8601String()} taskId=$taskId',
    );
    notifyListeners();
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (clears lock state, logs and notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void unlockSolver(String reason) {
    _isSolverLocked = false;
    AppLogger.info(
      'SOLVER',
      '[DND_UNLOCK] timestamp=${DateTime.now().toIso8601String()} reason=$reason',
    );
    notifyListeners();
  }

  // OWNER_CANDIDATE: ApiService / SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (network get health request, sets backend running status)
  // POSSIBLE_DUPLICATE_WITH: none
  Future<void> checkBackendHealth() async {
    if (_isOptimizing) return; // Sospendi health check durante job attivo

    final result = await _apiService.checkHealth();
    result.fold(
      onSuccess: (healthy) => setBackendRunning(healthy),
      onError: (failure) => setBackendRunning(false),
    );
  }

  // OWNER_CANDIDATE: BackendManager / SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (launches backend process, updates API port, sets running health)
  // POSSIBLE_DUPLICATE_WITH: none
  Future<void> initBackend() async {
    try {
      final port = await _backendManager.startBackend();
      if (port != null) {
        _apiService.updatePort(port);
        // Piccolo delay per permettere a uvicorn di completare il bind del socket
        await Future.delayed(const Duration(milliseconds: 800));
        await checkBackendHealth();
      }
    } catch (e) {
      AppLogger.error('SOLVER', "Errore inizializzazione backend: $e");
      setBackendRunning(false);
      rethrow;
    }
  }

  // OWNER_CANDIDATE: BackendManager
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (terminates processes, sets running status)
  // POSSIBLE_DUPLICATE_WITH: none
  Future<void> killBackend() async {
    await _backendManager.killBackendProcesses();
    setBackendRunning(false);
  }

  // OWNER_CANDIDATE: BackendManager
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (stops backend, sets running status)
  // POSSIBLE_DUPLICATE_WITH: none
  void stopBackend() {
    _backendManager.stopBackend();
    setBackendRunning(false);
  }

  // OWNER_CANDIDATE: AppConfigState / Serialization helper
  // PURE_OR_SIDE_EFFECT: PURE
  // POSSIBLE_DUPLICATE_WITH: AppConfigState.weightsConfig.toJson() (overlaps with configuration settings mapping)
  // SUSPICIOUS AREA: Trasformazione dati che dovrebbe stare in service/engine.
  // Extracts config values into a specific JSON settings map for the solver endpoint. This serialization belongs in a separate service or model.
  Map<String, dynamic> _getOptimizationSettings() {
    if (_config == null) return {};
    final settings = {
      'H_max': _config!.hMax,
      'N_max': _config!.nMax,
      'N_vans': _config!.vansCount,
      'Time_Fence': _config!.timeFence?.toIso8601String().split('T')[0],
      'relative_gap_limit': _config!.relativeGapLimit,
      'max_time_in_seconds': _config!.maxTimeInSeconds,

      'weight_multi_block_penalty': _config!.wMultiBlock,
      'weight_week_homogeneity_penalty': _config!.wWeekHomogeneity,
      'weightperfectfitbonus': _config!.wPerfectFit,
    };
    AppLogger.trace(
      'SOLVER',
      "[SOLVER STATE] Generazione settings per payload: $settings",
    );
    return settings;
  }

  // OWNER_CANDIDATE: SolverState (orchestration)
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (initiates optimize job, POST requests, opens UI overlay, starts status polling loop)
  // POSSIBLE_DUPLICATE_WITH: none
  Future<bool> optimize({AppConfigState? config, DataState? dataState}) async {
    try {
      if (config != null) _config = config;
      if (dataState != null) _data = dataState;

      if (_isSolverLocked || _isOptimizing) {
        return false;
      }
      if (_config == null || _data == null) {
        return false;
      }
      if (!_isBackendRunning) {
        setLastError(
          Failure("Il backend di calcolo non è attivo. Attendere l'avvio."),
        );
        return false;
      }

      // Impostiamo subito lo stato per bloccare la UI ed evitare doppie chiamate
      setOptimizing(true);
      setLastError(null);
      _infeasibilityHints = [];
      AppEventBus().fire(
        OptimizationStartedEvent(config: _config!, data: _data!),
      );

      // 1. Preparazione Payload
      final yy = (_config!.referenceMonth.year % 100).toString().padLeft(
        2,
        '0',
      );
      final mm = _config!.referenceMonth.month.toString().padLeft(2, '0');
      final formattedDate = "$yy$mm";
      final settings = _getOptimizationSettings();

      final payloadTasks = _data!.tasks.map((t) {
        final json = t.toJson(hMax: _config!.hMax);
        if (json['IsFixed'] == true && json['StartDateUserj'] == null) {
          AppLogger.warn(
            'SOLVER',
            'Task ${t.id} has IsFixed=true but missing StartDateUserj. Forcing IsFixed=false.',
          );
          json['IsFixed'] = false;
        }
        return json;
      }).toList();

      // [DEBUG] Log dei pesi richiesti dall'utente
      AppLogger.trace(
        'SOLVER',
        'Pesi: MultiBlock=${_config!.wMultiBlock} WeekHomogeneity=${_config!.wWeekHomogeneity}',
      );
      AppLogger.trace(
        'SOLVER',
        'Avvio ottimizzazione: ${payloadTasks.length} cantieri',
      );

      // 2. Chiamata await POST /optimize (tramite ApiService che gestisce log e parsing)
      final startResult = await _apiService.optimizePlanning(
        tasks: payloadTasks,
        globalSettings: settings,
        capacityModifiers: _data!.modifiers.entries
            .where((e) => !e.value.isEmpty)
            .map((e) => e.value.toMap(e.key))
            .toList(),
        startDate: formattedDate,
      );

      // 5. Se job_id mancante o fallimento API
      if (startResult.isError) {
        setLastError(startResult.failure!);
        setJobStatus(JobStatus.failed);
        setOptimizing(false); // Sblocchiamo la UI
        AppLogger.warn(
          'SOLVER',
          'Avvio ottimizzazione fallito: ${startResult.failure!.message}',
        );
        return false;
      }

      // 6. Se job_id valido
      final data = startResult.data!;
      final jobId = data['job_id'] as String?;

      setJobStatus(JobStatus.processing);
      _currentJobId = jobId;
      rawProgress.value = 2;
      displayProgress.value = 2.5;

      final success = await _pollJobStatus(jobId!);
      return success;
    } catch (e) {
      setLastError(Failure(e.toString()));
      setJobStatus(JobStatus.failed);
      setOptimizing(false);
      AppLogger.warn(
        'SOLVER',
        '[OPTIMIZE_EXCEPTION] phase=optimize message="$e"',
      );
      return false;
    }
  }

  // OWNER_CANDIDATE: Polling Service / SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (runs infinite loop fetching job status, shows dialogs on UI, mutates progress and results)
  // POSSIBLE_DUPLICATE_WITH: none, but mixes network polling, state mutations, and UI dialog presentation (violates single responsibility)
  // SUSPICIOUS AREA: Logica UI che non dovrebbe stare nello state.
  // Directly triggers `showDialog` for `InfeasibleDialog` using `navigatorKey.currentContext`. State should communicate events or status and let UI handle dialog presentation.
  Future<bool> _pollJobStatus(String jobId) async {
    final stopwatch = Stopwatch()..start();
    final userMaxTime = (_config?.maxTimeInSeconds ?? 30).toInt();
    final timeoutSeconds = (userMaxTime * 1.5).toInt();

    int consecutiveUnchanged = 0;
    int consecutiveErrors = 0;
    const int maxAllowedErrors = 3;
    Map<String, dynamic>? lastResponse;
    setJobStatus(JobStatus.processing);

    AppLogger.trace('SOLVER', 'Polling job $jobId');
    bool isFirstTick = true;

    while (stopwatch.elapsed.inSeconds < timeoutSeconds) {
      final elapsedMs = stopwatch.elapsed.inMilliseconds;
      AppLogger.trace(
        'SOLVER',
        '[POLL_TIMEOUT_CHECK] elapsed=${elapsedMs}ms maxTime=${timeoutSeconds}s isOvertime=${elapsedMs > userMaxTime * 1000}',
      );

      if (!_isOptimizing || _currentJobId != jobId) {
        AppLogger.warn(
          'SOLVER',
          '[POLL_ABORT] Job ID disallineato o ottimizzazione disattivata. Richiesto: $jobId, Attivo: $_currentJobId. Loop terminato.',
        );
        return false;
      }

      final statusResult = await _apiService.getJobStatus(
        jobId,
        lastResponse: lastResponse,
      );

      if (isFirstTick) {
        final statusStr = statusResult.fold(
          onSuccess: (d) => d['status'],
          onError: (_) => 'error',
        );
        final firstElapsed = stopwatch.elapsed.inMilliseconds;
        AppLogger.trace(
          'SOLVER',
          '[POLL_FIRST_TICK] jobId=$jobId elapsed=$firstElapsed status=$statusStr',
        );
        isFirstTick = false;
      }

      final bool shouldContinue = statusResult.fold<bool>(
        onSuccess: (data) {
          consecutiveErrors = 0; // Reset contatore errori al primo successo
          final status = data['status'];
          final progress = data['progress'] as int? ?? 0;

          AppLogger.trace(
            'SOLVER',
            '[POLL_TICK] jobId=$jobId elapsed=${stopwatch.elapsed.inMilliseconds}ms status=$status progress=$progress',
          );

          bool isChanged =
              lastResponse == null ||
              !_apiService.isSemanticEqual(lastResponse!, data);

          if (isChanged) {
            consecutiveUnchanged = 0;
            lastResponse = data;

            rawProgress.value = progress;
            final elapsedSeconds = stopwatch.elapsed.inMilliseconds / 1000.0;
            _updateDisplayedProgress(
              progress,
              elapsedSeconds,
              userMaxTime.toDouble(),
            );
            notifyListeners();
          } else {
            consecutiveUnchanged++;
          }

          if (status == 'completed' || status == 'done') {
            try {
              _apiService.validateIncomingPayload(data);
            } on PayloadInconsistencyException catch (e) {
              AppLogger.error('SOLVER', '🚨 [PAYLOAD INCONSISTENCY] - $e');
              setLastError(
                Failure("Inconsistenza dati ricevuti dal motore di calcolo."),
              );
              setJobStatus(JobStatus.failed);
              setOptimizing(false);
              _stopSlowFill();
              return false;
            }
            final success = _processResults(data, jobId, stopwatch.elapsed);
            return !success; // If success, return false to stop loop
          } else if (status == 'failed' ||
              status == 'INFEASIBLE' ||
              status == 'MODEL_INVALID') {
            _stopSlowFill();
            final error =
                data['error'] ??
                data['message'] ??
                'Errore sconosciuto nel backend';
            _infeasibilityHints = List<String>.from(
              data['infeasibility_hints'] ?? [],
            );

            debugPrint(
              '[SOLVER] $status — ${_infeasibilityHints.length} hint disponibili',
            );

            if (status == 'INFEASIBLE' || status == 'MODEL_INVALID') {
              _isSolverLocked = false;
              _currentJobId = null;
              notifyListeners();

              if (navigatorKey.currentContext != null) {
                AppDialog.show(
                  context: navigatorKey.currentContext!,
                  child: InfeasibleDialog(
                    hints: _infeasibilityHints,
                    onRelaxConstraints: () {
                      Navigator.pop(navigatorKey.currentContext!);
                      // Apre il pannello dettagli (meccanismo esistente: scaffoldKey)
                      scaffoldKey.currentState?.openEndDrawer();
                    },
                    onDismiss: () =>
                        Navigator.pop(navigatorKey.currentContext!),
                  ),
                );
              }
              setOptimizing(false);
              return false; // Stop loop, don't process results
            }

            AppLogger.warn('SOLVER', 'Ottimizzazione fallita: $error');
            setLastError(Failure(error));
            setJobStatus(JobStatus.failed);
            setOptimizing(false);
            return false;
          }
          return true;
        },
        onError: (failure) {
          consecutiveErrors++;
          AppLogger.warn(
            'SOLVER',
            '[POLL_FAULT] Errore di rete temporaneo ($consecutiveErrors/$maxAllowedErrors): ${failure.message}',
          );

          if (consecutiveErrors >= maxAllowedErrors) {
            setLastError(
              Failure(
                "Connessione persa con il server dopo diversi tentativi. Riconnessione fallita.",
              ),
            );
            setJobStatus(JobStatus.failed);
            setOptimizing(false);
            return false; // Esci dal ciclo di polling
          }

          // Entra in modalità degradata temporaneamente (senza bloccare il polling)
          setJobStatus(JobStatus.processing);
          return true;
        },
      );

      if (!shouldContinue) return !_isOptimizing || _lastError == null;

      // Adaptive Delay Calculation
      int nextDelay = 500;
      if (consecutiveUnchanged == 1) {
        nextDelay = 1000;
      } else if (consecutiveUnchanged == 2) {
        nextDelay = 2000;
      } else if (consecutiveUnchanged >= 3) {
        nextDelay = 4000;
      }

      await Future.delayed(Duration(milliseconds: nextDelay));
    }

    // Fix 1 — Rispetta max_time come ceiling assoluto (Force Complete)
    if (_isOptimizing && _jobStatus == JobStatus.processing) {
      if (lastResponse != null && lastResponse!['formatted_results'] != null) {
        AppLogger.warn(
          'SOLVER',
          '[POLL_FORCE_COMPLETE] reason=timeout_exceeded elapsed=${stopwatch.elapsed.inSeconds}s',
        );
        try {
          _apiService.validateIncomingPayload(lastResponse!);
        } on PayloadInconsistencyException catch (e) {
          AppLogger.error(
            'SOLVER',
            '🚨 [PAYLOAD INCONSISTENCY FORCE COMPLETE] - $e',
          );
          setLastError(
            Failure("Inconsistenza dati ricevuti dal motore di calcolo."),
          );
          setJobStatus(JobStatus.failed);
          setOptimizing(false);
          return false;
        }
        final success = _processResults(
          lastResponse!,
          jobId,
          stopwatch.elapsed,
        );
        return success;
      }
    }

    setLastError(
      Failure("Timeout: L'ottimizzazione sta impiegando troppo tempo."),
    );
    setJobStatus(JobStatus.failed);
    setOptimizing(false);
    return false;
  }

  // OWNER_CANDIDATE: SolverState (finalization), LastRunSummary (deserialization)
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (validates and parses results, builds LastRunSummary, triggers Recalculation, updates job status, triggers delayed state resets)
  // POSSIBLE_DUPLICATE_WITH: KpiEngine (calculating alignment rate and reduced terminal day closures duplicate KpiEngine parsing)
  // SUSPICIOUS AREA: Calcolo KPI duplicato di KpiEngine / Trasformazione dati che dovrebbe stare in service/engine.
  // Performs complex parsing of raw solverDiagnostics to calculate 'alignRate' and 'reducedTerminal', which is KPI logic that duplicates KpiEngine capabilities.
  bool _processResults(
    Map<String, dynamic> data,
    String jobId,
    Duration elapsed,
  ) {
    if (_currentJobId != jobId) {
      AppLogger.warn(
        'SOLVER',
        '[RESULT_IGNORE] Ricevuti risultati per un job non attivo: $jobId (attivo: $_currentJobId). Risultati scartati.',
      );
      return false;
    }
    final rawFormatted = data['formatted_results'] as List?;

    if (rawFormatted == null) {
      setLastError(
        Failure("Errore di comunicazione: formatted_results mancante"),
      );
      setJobStatus(JobStatus.failed);
      setOptimizing(false);
      return false;
    }

    // Validazione strutturale delle chiavi JSON
    for (var dayData in rawFormatted) {
      if (dayData is! Map ||
          !dayData.containsKey('date') ||
          !dayData.containsKey('slots')) {
        setLastError(
          Failure("Errore di comunicazione: struttura dati Gantt non valida"),
        );
        setJobStatus(JobStatus.failed);
        setOptimizing(false);
        return false;
      }
    }

    _schedule = (data['schedule'] as List? ?? [])
        .map((e) => ScheduleEntry.fromMap(e))
        .toList();
    _formattedResults = List<Map<String, dynamic>>.from(rawFormatted);
    _backendKpis = data['kpis'] != null
        ? Map<String, dynamic>.from(data['kpis'])
        : null;
    _backendGanttGrid = data['gantt_grid'] as List?;

    if (data.containsKey('solverDiagnostics') &&
        data['solverDiagnostics'] != null) {
      _solverDiagnostics = data['solverDiagnostics'] as Map<String, dynamic>;
    } else {
      _solverDiagnostics = null;
    }

    // Sanity assert: nessun parsing deve dipendere da campi UI/layout
    if (_solverDiagnostics != null) {
      assert(
        !_solverDiagnostics!.containsKey('colIndex'),
        'Sanity check: solverDiagnostics non deve contenere colIndex',
      );
      assert(
        !_solverDiagnostics!.containsKey('technicianIndex'),
        'Sanity check: solverDiagnostics non deve contenere technicianIndex',
      );
    }

    if (data['tasks'] != null && _data != null) {
      _data!.updateTasksKpis(data['tasks'] as List);
    }
    _recalculateKpis(); // Ricalcolo dopo ricezione risultati

    // Popola LastRunSummary
    _updateLastRunSummary();

    // Sanity assert: LastRunSummary deve essere popolato a dovere e non dipendere da UI/layout
    assert(_lastRunSummary != null);
    assert(_lastRunSummary!.completedTasks >= 0);
    assert(_lastRunSummary!.startedTasks >= 0);

    // Sanity assert: kpis e schedule non devono rompersi se la diagnostica manca
    assert(_schedule != null, 'Sanity check: schedule non nullo');
    assert(
      _kpiResult.saturationIndex >= 0.0,
      'Sanity check: kpi saturazione valido',
    );

    setJobStatus(JobStatus.completed);
    displayProgress.value = 100.0;
    _stopSlowFill();
    _logOptimizationSummary(data, elapsed);
    // L'animazione finale a 1.0 verrà gestita dal widget tramite TweenAnimationBuilder o simile
    // che osserva il cambiamento di stato a completed.
    Future.delayed(
      const Duration(milliseconds: 1300),
    ).then((_) => setOptimizing(false));
    return true;
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (clears partial results, notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void clearResults() {
    _schedule = null;
    _formattedResults = null;
    _solverDiagnostics = null;
    _lastRunSummary = null;
    _backendKpis = null;
    _backendGanttGrid = null;
    _recalculateKpis();
  }

  // OWNER_CANDIDATE: SolverState
  // PURE_OR_SIDE_EFFECT: SIDE_EFFECT (clears all solver fields and timer, notifies)
  // POSSIBLE_DUPLICATE_WITH: none
  void clearAll() {
    _schedule = null;
    _formattedResults = null;
    _selectedTaskId = null;
    _isOptimizing = false;
    rawProgress.value = 0;
    displayProgress.value = 0.0;
    _stopSlowFill();
    _currentJobId = null;
    _lastError = null;
    _jobStatus = JobStatus.idle;
    _isSolverLocked = false;
    _backendKpis = null;
    _backendGanttGrid = null;
    _kpiResult = const KpiResult(
      plannedHours: 0.0,
      theoreticalCapacity: 0.0,
      saturationIndex: 0.0,
      completionRate: 0.0,
      completedTasks: 0,
      totalProjects: 0,
      vansAvailable: 0.0,
      vansTotal: 0,
      vansUtilization: 1.0,
      warningMezzi: false,
      isCapacityZero: false,
      isTaskTotalZero: false,
      totalNeededDays: 0,
      totalPlannedDays: 0,
    );
    _infeasibilityHints = [];
    _solverDiagnostics = null;
    _lastRunSummary = null;
    notifyListeners();
  }

  void _logOptimizationSummary(Map<String, dynamic> data, Duration elapsed) {
    final solverResult = data['solver_result'] as Map<String, dynamic>?;
    final metrics = data['metrics'] as Map<String, dynamic>?;
    final source = solverResult ?? metrics;

    if (source != null) {
      final quality = source['quality'] ?? source['status'] ?? 'N/A';
      final wallTime =
          (source['wall_time_s'] as num?) ?? (elapsed.inMilliseconds / 1000.0);
      final gapPct = source['relative_gap_pct'];
      final gapStr = gapPct != null
          ? '${(gapPct as num).toStringAsFixed(2)}%'
          : 'N/A';

      AppLogger.summary(
        'SOLVER',
        'Summary: Quality=$quality, WallTime=${wallTime.toStringAsFixed(1)}s, RelativeGap=$gapStr',
      );
      return;
    }

    AppLogger.summary(
      'SOLVER',
      'Summary: WallTime=${(elapsed.inMilliseconds / 1000).toStringAsFixed(1)}s',
    );
  }

  void _updateLastRunSummary() {
    int completedT = _kpiResult.completedTasks;
    int startedT = 0;
    int multiBlockT = _kpiResult.tasksWithMultiBlock ?? 0;
    double avgB = _kpiResult.avgBlocksPerStartedTask ?? 1.0;
    double? alignRate = _kpiResult.alignmentToTargetTeamNonTerminal;

    if (_solverDiagnostics != null) {
      final global = _solverDiagnostics!['global'] as Map<String, dynamic>?;
      if (global != null) {
        startedT = global['startedTasks'] as int? ?? startedT;
      }
    } else {
      if (_schedule != null) {
        final Set<String> activeTaskIds = _schedule!
            .map((e) => e.taskId)
            .toSet();
        startedT = activeTaskIds.length;
      }
    }

    _lastRunSummary = LastRunSummary(
      runTimestamp: DateTime.now(),
      completedTasks: completedT,
      startedTasks: startedT,
      tasksWithMultiBlock: multiBlockT,
      avgBlocksPerStartedTask: avgB,
      targetAlignmentRate: alignRate,
    );
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    AppEventBus().fire(SolverResultsUpdatedEvent(this));
  }
}

class LastRunSummary {
  final DateTime runTimestamp;
  final int completedTasks;
  final int startedTasks;
  final int tasksWithMultiBlock;
  final double avgBlocksPerStartedTask;
  final double? targetAlignmentRate;

  const LastRunSummary({
    required this.runTimestamp,
    required this.completedTasks,
    required this.startedTasks,
    required this.tasksWithMultiBlock,
    required this.avgBlocksPerStartedTask,
    this.targetAlignmentRate,
  });
}
