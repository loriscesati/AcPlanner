import 'dart:async';
import 'package:flutter/material.dart';
import '../core/app_logger.dart';
import '../services/api_service.dart';
import '../models/planner_models.dart';
import '../core/failure.dart';
import '../services/payload_builder.dart';
import '../services/job_polling_service.dart';
import 'app_config_state.dart';
import 'data_state.dart';
import '../services/kpi_engine.dart';
import '../core/event_bus.dart';

class SolverState extends ChangeNotifier {
  final ApiService _apiService;

  // Configuration and Data dependencies are now passed via methods
  // to avoid stale references and explicit injections.

  List<ScheduleEntry>? _schedule;
  String? _selectedTaskId;
  TaskModel? _swapSource;
  bool _isOptimizing = false;
  final ValueNotifier<int> rawProgress = ValueNotifier(0);
  int solveElapsedSeconds = 0;
  double? _currentGap;
  double? get currentGap => _currentGap;

  Timer? _solveTimer;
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
  bool _resultsStale = false;

  // Centralized KpiResult cache
  KpiResult _kpiResult = KpiResult.empty;
  List<String> _infeasibilityHints = [];

  SolverState({required ApiService apiService}) : _apiService = apiService;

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
  bool get resultsStale => _resultsStale;
  LastRunSummary? get lastRunSummary => _lastRunSummary;
  Map<String, dynamic>? get backendKpis => _backendKpis;
  List<dynamic>? get backendGanttGrid => _backendGanttGrid;
  KpiResult get kpiResult => _kpiResult;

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

  void recalculateKpis(AppConfigState config, DataState data) {
    final newKpi = KpiEngine.calculate(
      tasks: data.tasks,
      schedule: _schedule,
      config: config,
      modifiers: data.modifiers,
      solverDiagnostics: _solverDiagnostics,
      backendKpis: _backendKpis,
    );

    if (newKpi == _kpiResult) {
      return;
    }
    _kpiResult = newKpi;
    notifyListeners();
  }

  void forceRecalculate(AppConfigState config, DataState data) {
    recalculateKpis(config, data);
  }

  void setScheduleForTesting(
    List<ScheduleEntry> testSchedule,
    AppConfigState config,
    DataState data,
  ) {
    _schedule = testSchedule;
    recalculateKpis(config, data);
    notifyListeners();
  }

  void loadResults({
    required List<ScheduleEntry>? schedule,
    required List<Map<String, dynamic>>? formattedResults,
    Map<String, dynamic>? solverDiagnostics,
    Map<String, dynamic>? backendKpis,
    List<dynamic>? backendGanttGrid,
    required AppConfigState config,
    required DataState data,
  }) {
    _resultsStale = false;
    debugPrint('[RESULTS_STALE] loadResults: _resultsStale=false');
    _schedule = schedule;
    _formattedResults = formattedResults;
    _solverDiagnostics = solverDiagnostics;
    _backendKpis = backendKpis;
    _backendGanttGrid = backendGanttGrid;
    recalculateKpis(config, data);
    if (_schedule != null && _schedule!.isNotEmpty) {
      _updateLastRunSummary();
    }
    notifyListeners();
  }

  Future<void> recomputeKPIsFromServer(
    AppConfigState config,
    DataState data,
  ) async {
    if (_schedule == null || _schedule!.isEmpty) {
      return;
    }

    try {
      final tasksMap = data.tasks
          .map((t) => t.toJson(hMax: config.hMax))
          .toList();
      final globalSettings = PayloadBuilder.buildOptimizationSettings(config);
      final capacityModifiers = data.modifiers.entries
          .where((e) => !e.value.isEmpty)
          .map((e) => e.value.toMap(e.key))
          .toList();
      final yy = (config.referenceMonth.year % 100).toString().padLeft(2, '0');
      final mm = config.referenceMonth.month.toString().padLeft(2, '0');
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
        onSuccess: (backendData) {
          _apiService.validateIncomingPayload(backendData);

          final Map<String, dynamic> kpis =
              backendData['kpis'] as Map<String, dynamic>;
          final List<dynamic> ganttGrid =
              backendData['gantt_grid'] as List<dynamic>;

          final rawFormatted =
              backendData['formatted_results'] as List<dynamic>?;
          final formatted = rawFormatted != null
              ? List<Map<String, dynamic>>.from(
                  rawFormatted.map((e) => Map<String, dynamic>.from(e as Map)),
                )
              : _formattedResults;

          if (formatted != _formattedResults) {
            final prevLen = _formattedResults?.length ?? 0;
            final newLen = formatted?.length ?? 0;
            if (prevLen != newLen) {
              debugPrint(
                '[RECOMPUTE] formatted_results aggiornato: righe_precedenti=$prevLen, righe_nuove=$newLen',
              );
            }
          }

          loadResults(
            schedule: _schedule,
            formattedResults: formatted,
            solverDiagnostics: _solverDiagnostics,
            backendKpis: kpis,
            backendGanttGrid: ganttGrid,
            config: config,
            data: data,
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

  void setOptimizing(bool value) {
    _isOptimizing = value;
    if (value) {
      _startSolveTimer();
    } else {
      _stopSolveTimer();
      if (_jobStatus != JobStatus.failed && _jobStatus != JobStatus.completed) {
        _jobStatus = JobStatus.idle;
        rawProgress.value = 0;
      }
    }
    notifyListeners();
  }

  void _startSolveTimer() {
    _stopSolveTimer();
    solveElapsedSeconds = 0;
    _currentGap = null;
    _solveTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      solveElapsedSeconds++;
      notifyListeners();
    });
  }

  void _stopSolveTimer() {
    _solveTimer?.cancel();
    _solveTimer = null;
  }

  Future<void> stopOptimization() async {
    final jobId = _currentJobId;
    if (jobId == null) {
      AppLogger.warn(
        'SOLVER',
        '[STOP_SOLVE] Nessun cantiere in calcolo attivo da fermare.',
      );
      return;
    }
    AppLogger.info(
      'SOLVER',
      '[STOP_SOLVE] Invio interruzione per jobId=$jobId',
    );
    final result = await _apiService.stopOptimization(jobId);
    result.fold(
      onSuccess: (_) {
        AppLogger.info(
          'SOLVER',
          '[STOP_SOLVE] Segnale di stop inviato con successo al motore.',
        );
      },
      onError: (failure) {
        AppLogger.error(
          'SOLVER',
          '[STOP_SOLVE] Impossibile inviare segnale di stop: ${failure.message}',
        );
      },
    );
  }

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

  void setLastError(Failure? failure) {
    _lastError = failure;
    notifyListeners();
  }

  void setSelectedTask(String? taskId) {
    _selectedTaskId = taskId;
    notifyListeners();
  }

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

  bool executeSwap(TaskModel target, AppConfigState config, DataState data) {
    if (_resultsStale) {
      debugPrint('[SWAP_REJECTED] _resultsStale=true: swap refused');
      setLastError(
        Failure(
          "I risultati mostrati non corrispondono ai dati attuali (ultimo calcolo fallito). Rieseguire l'ottimizzazione prima di modificare manualmente il piano.",
        ),
      );
      return false;
    }
    if (_swapSource == null) return false;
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
    data.updateTaskProperty(
      source.id,
      (t) => t.copyWith(startDateUserJ: targetDate, isManualModification: true),
    );

    data.updateTaskProperty(
      target.id,
      (t) => t.copyWith(startDateUserJ: sourceDate, isManualModification: true),
    );

    // Inoltre scambiamo anche lo schedule locale (visualizzato nel Gantt prima di una nuova ottimizzazione)
    executeScheduleSwap(source, target);

    _swapSource = null;
    recalculateKpis(config, data);
    notifyListeners();

    // Sincronizza i KPI e la GanttGrid reali richiamando l'endpoint di recompute sul backend
    recomputeKPIsFromServer(config, data);
    return true;
  }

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

  void lockSolver(String taskId) {
    assert(!_isSolverLocked, "Solver must be unlocked before locking");
    _isSolverLocked = true;
    AppLogger.info(
      'SOLVER',
      '[DND_LOCK] timestamp=${DateTime.now().toIso8601String()} taskId=$taskId',
    );
    notifyListeners();
  }

  void unlockSolver(String reason) {
    _isSolverLocked = false;
    AppLogger.info(
      'SOLVER',
      '[DND_UNLOCK] timestamp=${DateTime.now().toIso8601String()} reason=$reason',
    );
    notifyListeners();
  }

  Future<void> checkBackendHealth() async {
    if (_isOptimizing) return; // Sospendi health check durante job attivo

    final result = await _apiService.checkHealth();
    result.fold(
      onSuccess: (healthy) => setBackendRunning(healthy),
      onError: (failure) => setBackendRunning(false),
    );
  }

  Future<bool> optimize({
    required AppConfigState config,
    required DataState dataState,
  }) async {
    try {
      if (_isSolverLocked || _isOptimizing) {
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
        OptimizationStartedEvent(config: config, data: dataState),
      );

      // 1. Preparazione Payload
      final yy = (config.referenceMonth.year % 100).toString().padLeft(2, '0');
      final mm = config.referenceMonth.month.toString().padLeft(2, '0');
      final formattedDate = "$yy$mm";
      final settings = PayloadBuilder.buildOptimizationSettings(config);

      final payloadTasks = dataState.tasks.map((t) {
        final json = t.toJson(hMax: config.hMax);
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
        'Pesi: MultiBlockPenalty=${config.wMultiBlockPenalty} WeekHomogeneity=${config.wWeekHomogeneity}',
      );
      AppLogger.trace(
        'SOLVER',
        'Avvio ottimizzazione: ${payloadTasks.length} cantieri',
      );

      // 2. Chiamata await POST /optimize (tramite ApiService che gestisce log e parsing)
      final startResult = await _apiService.optimizePlanning(
        tasks: payloadTasks,
        globalSettings: settings,
        capacityModifiers: dataState.modifiers.entries
            .where((e) => !e.value.isEmpty)
            .map((e) => e.value.toMap(e.key))
            .toList(),
        startDate: formattedDate,
      );

      // 5. Se job_id mancante o fallimento API
      if (startResult.isError) {
        _resultsStale = true;
        debugPrint('[RESULTS_STALE] startResult error: _resultsStale=true');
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
      final data = startResult.value!;
      _currentJobId = data['job_id'];

      // Avviamo il polling tramite il JobPollingService
      _pollJobStatus(_currentJobId!, config, dataState);
      return true;
    } catch (e) {
      _resultsStale = true;
      debugPrint('[RESULTS_STALE] optimize exception: _resultsStale=true');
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

  Future<void> _pollJobStatus(
    String jobId,
    AppConfigState config,
    DataState dataState,
  ) async {
    final pollingService = JobPollingService(_apiService);

    await for (final event in pollingService.startPolling(
      jobId,
      isOptimizing: () => _isOptimizing && _currentJobId == jobId,
    )) {
      switch (event.type) {
        case JobPollEventType.progress:
          rawProgress.value = event.progress;
          _currentGap = event.gap;
          notifyListeners();
          break;
        case JobPollEventType.completed:
          _processResults(event.data!, jobId, event.elapsed, config, dataState);
          break;
        case JobPollEventType.failed:
          _resultsStale = true;
          debugPrint('[RESULTS_STALE] job failed: _resultsStale=true');
          setLastError(Failure(event.errorMessage ?? "Errore sconosciuto."));
          setJobStatus(JobStatus.failed);
          setOptimizing(false);
          break;
        case JobPollEventType.infeasible:
          _resultsStale = true;
          debugPrint('[RESULTS_STALE] job infeasible: _resultsStale=true');
          _isSolverLocked = false;
          _currentJobId = null;
          notifyListeners();

          final taskIds = dataState.tasks.map((t) => t.id).toList();
          AppEventBus().fire(
            InfeasibilityDetectedEvent(
              hints: event.infeasibilityHints ?? [],
              availableTaskIds: taskIds,
            ),
          );
          setOptimizing(false);
          break;
        case JobPollEventType.error:
          _resultsStale = true;
          debugPrint('[RESULTS_STALE] job error: _resultsStale=true');
          setLastError(
            event.failure ?? Failure("Errore di comunicazione col backend."),
          );
          setJobStatus(JobStatus.failed);
          setOptimizing(false);
          break;
      }
    }
  }

  bool _processResults(
    Map<String, dynamic> data,
    String jobId,
    Duration elapsed,
    AppConfigState config,
    DataState dataState,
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

    if (data['tasks'] != null) {
      dataState.updateTasksKpis(data['tasks'] as List);
    }
    recalculateKpis(config, dataState); // Ricalcolo dopo ricezione risultati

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
    _resultsStale = false;
    debugPrint('[RESULTS_STALE] _processResults: _resultsStale=false');
    rawProgress.value = 100;
    _logOptimizationSummary(data, elapsed);
    setOptimizing(false);
    return true;
  }

  void clearResults({AppConfigState? config, DataState? data}) {
    _resultsStale = false;
    _schedule = null;
    _formattedResults = null;
    _solverDiagnostics = null;
    _lastRunSummary = null;
    _backendKpis = null;
    _backendGanttGrid = null;
    if (config != null && data != null) {
      recalculateKpis(config, data);
    } else {
      _kpiResult = KpiResult.empty;
      notifyListeners();
    }
  }

  void clearAll() {
    _schedule = null;
    _formattedResults = null;
    _selectedTaskId = null;
    setOptimizing(false);
    rawProgress.value = 0;
    _currentJobId = null;
    _lastError = null;
    _jobStatus = JobStatus.idle;
    _isSolverLocked = false;
    _backendKpis = null;
    _backendGanttGrid = null;
    _kpiResult = KpiResult.empty;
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
    _lastRunSummary = LastRunSummary(
      runTimestamp: DateTime.now(),
      completedTasks: _kpiResult.completedTasks,
      startedTasks: _kpiResult.startedTasks,
      tasksWithMultiBlock: _kpiResult.tasksWithMultiBlock ?? 0,
      avgBlocksPerStartedTask: _kpiResult.avgBlocksPerStartedTask ?? 1.0,
      targetAlignmentRate: _kpiResult.alignmentToTargetTeamNonTerminal,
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
