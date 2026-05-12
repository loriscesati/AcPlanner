import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../core/app_logger.dart';
import '../services/api_service.dart';
import '../models/planner_models.dart';
import '../core/failure.dart';
import '../services/backend_manager.dart';
import 'app_config_state.dart';
import 'data_state.dart';
import '../services/kpi_engine.dart';

class SolverState extends ChangeNotifier {
  final ApiService _apiService;
  final BackendManager _backendManager;
  
  // States injected via ProxyProvider
  AppConfigState? _config;
  DataState? _data;

  List<ScheduleEntry>? _schedule;
  String? _selectedTaskId;
  bool _isOptimizing = false;
  final ValueNotifier<int> rawProgress = ValueNotifier(0);
  final ValueNotifier<double> displayProgress = ValueNotifier(0.0);
  Timer? _slowFillTimer;
  String? _currentJobId;
  bool _isBackendRunning = false;
  Failure? _lastError;
  List<Map<String, dynamic>>? _formattedResults;
  JobStatus _jobStatus = JobStatus.idle;
  
  bool _isSolverLocked = false;
  
  // KPI Cache (Centralized pipeline)
  double _saturation = 0.0;
  double _completion = 0.0;
  int _completedTasks = 0;
  int _totalProjects = 0;
  double _logisticEfficiency = 1.0;
  double _vansRatio = 1.0;
  double _vansUtilization = 0.0;
  String _vansText = "—";
  bool _hasVansWarning = false;
  bool _isCapacityZero = false;
  bool _isTaskTotalZero = false;

  SolverState({
    required ApiService apiService,
    required BackendManager backendManager,
  })  : _apiService = apiService,
        _backendManager = backendManager;
  
  // Getters
  List<ScheduleEntry>? get schedule => _schedule;
  String? get selectedTaskId => _selectedTaskId;
  bool get isOptimizing => _isOptimizing;
  bool get isBackendRunning => _isBackendRunning;
  Failure? get lastError => _lastError;
  List<Map<String, dynamic>>? get formattedResults => _formattedResults;
  JobStatus get jobStatus => _jobStatus;
  bool get isSolverLocked => _isSolverLocked;

  double getPianificate(String taskId) {
    if (_schedule == null) return 0.0;
    return _schedule!
        .where((e) => e.taskId == taskId)
        .fold(0.0, (sum, e) => sum + e.hours);
  }
  String? get jobId => _currentJobId;

  // New Reactive KPI Getters
  double get saturationPercentage => _saturation;
  double get completionPercentage => _completion;
  int get completedTasksCount => _completedTasks;
  double get logisticEfficiency => _logisticEfficiency;
  double get vansRatio => _vansRatio;
  double get vansUtilization => _vansUtilization;
  String get vansText => _vansText;
  bool get hasVansWarning => _hasVansWarning;
  int get totalProjectsCount => _totalProjects;

  bool get isCapacityZero => _isCapacityZero;
  bool get isTaskTotalZero => _isTaskTotalZero;

  String get saturationText => _isCapacityZero ? "—" : "${(_saturation * 100).toStringAsFixed(1)}%";
  String get completionText => _isTaskTotalZero ? "—" : "${(_completion * 100).toStringAsFixed(1)}%";
  String get logisticEfficiencyText => _schedule == null ? "—" : "${(_logisticEfficiency * 100).toStringAsFixed(1)}%";

  /// Ricalcola tutti i KPI in modo centralizzato.
  /// Chiamato quando cambiano i dati di input o i risultati del solver.
  void _recalculateKpis() {
    if (_config == null || _data == null) {
      _saturation = 0.0;
      _completion = 0.0;
      _completedTasks = 0;
      _logisticEfficiency = 1.0;
      _vansRatio = 1.0;
      _vansText = "0/0";
      return;
    }

    final result = KpiEngine.calculate(
      tasks: _data!.tasks,
      schedule: _schedule,
      config: _config!,
      modifiers: _data!.modifiers,
    );

    _saturation = result.saturationIndex;
    _completion = result.completionRate;
    _completedTasks = result.completedTasks;
    _totalProjects = result.totalProjects;
    _logisticEfficiency = result.logisticEfficiency;
    _vansRatio = result.vansTotal > 0 ? result.vansAvailable / result.vansTotal : 1.0;
    _vansUtilization = result.vansUtilization;
    _vansText = result.vansTotal > 0 ? "${result.vansAvailable}/${result.vansTotal}" : "—";
    _hasVansWarning = result.warningMezzi;
    _isCapacityZero = result.isCapacityZero;
    _isTaskTotalZero = result.isTaskTotalZero;

    AppLogger.trace('SOLVER', """
[KPI DIAGNOSTIC]
- Planned Hours: ${result.plannedHours}
- Theoretical Capacity: ${result.theoreticalCapacity}
- Saturation Index: $_saturation
- Completion: $_completion
- Vans (Avail/Total): $_vansText
- Vans Utilization: $_vansUtilization
- Warning Mezzi: $_hasVansWarning
""");
  }

  /// Metodo per ricalcolo forzato (es. debug o test)
  void forceRecalculate() {
    _recalculateKpis();
    notifyListeners();
  }

  /// Iniezione di uno schedule per test di regressione o simulazione
  void setScheduleForTesting(List<ScheduleEntry> testSchedule) {
    _schedule = testSchedule;
    _recalculateKpis();
    notifyListeners();
  }


  void update(AppConfigState config, DataState data) {
    _config = config;
    _data = data;
    
    // Ricalcoliamo e notifichiamo sempre quando i provider dipendenti cambiano
    _recalculateKpis();
    notifyListeners();
  }

  /// Gestisce lo spostamento o lo scambio (swap) di intere siluette di task.
  Future<void> requestSilhouetteSwap({
    required String draggedTaskId,
    String? targetTaskId,
    required DateTime targetDate,
    required DateTime originalDate,
    required bool isFixed,
    required int maxDeviation,
  }) async {
    if (_data == null) return;

    // Calcolo dell'offset temporale
    final daysOffset = targetDate.difference(originalDate).inDays;

    // 1. Spostamento del task trascinato (lo fissiamo nella nuova posizione)
    final draggedTask = _data!.tasks.firstWhere((t) => t.id == draggedTaskId);
    DateTime currentStart;
    try {
      currentStart = DateTime.parse(
        draggedTask.startDateUserJ ?? targetDate.toIso8601String().split('T')[0],
      );
    } catch (_) {
      currentStart = targetDate;
    }

    final newStartDate = currentStart.add(Duration(days: daysOffset));
    final startDateStr = newStartDate.toIso8601String().split('T')[0];

    _data!.updateTaskProperty(
      draggedTaskId,
      (t) => t.copyWith(
        startDateUserJ: startDateStr,
        isFixed: isFixed,
        maxDeviationJ: maxDeviation,
      ),
    );

    // 2. Se c'è un task target (swap), lo liberiamo
    // Invece di scambiare le date in modo rigido, lo rendiamo ottimizzabile
    // permettendo al solver di trovare la migliore collocazione alternativa.
    if (targetTaskId != null && targetTaskId != draggedTaskId) {
      _data!.updateTaskProperty(
        targetTaskId,
        (t) => t.copyWith(
          isFixed: false,        // Torna ottimizzabile
          startDateUserJ: null,   // Resettiamo la preferenza per forzare ricalcolo
          maxDeviationJ: 0,
        ),
      );
    }

    notifyListeners();

    // 3. Ri-ottimizzazione automatica
    optimize();
  }

  void setOptimizing(bool value) {
    _isOptimizing = value;
    if (!value && _jobStatus != JobStatus.failed && _jobStatus != JobStatus.completed) {
      _jobStatus = JobStatus.idle;
      rawProgress.value = 0;
      displayProgress.value = 0.0; // Scala 0-100
      _stopSlowFill();
    }
    notifyListeners();
  }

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

  void _stopSlowFill() {
    _slowFillTimer?.cancel();
    _slowFillTimer = null;
  }

  /// Mappa il progresso reale (0-100) del backend in un valore UI (0.0-1.0)
  /// applicando una curva piecewise per migliorare la percezione dell'utente:
  /// - 0% -> 80% reale occupa il primo 40% della barra (rallentato)
  /// - 80% -> 100% reale occupa il restante 60% della barra (espanso)
  /// La curva è continua in p = 0.8 (ui = 0.4).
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

  void _updateDisplayedProgress(int newProgress, double elapsedSeconds, double userMaxTime) {
    double remapped = _remapProgress(newProgress);
    
    // Fix 3 — Progress remapping scala 0-100
    if (elapsedSeconds > userMaxTime && remapped < 99.0) {
      AppLogger.trace('SOLVER', '[PROGRESS_CLAMP] raw=$newProgress remapped=${remapped.toStringAsFixed(1)} clamped=99');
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

  void setJobStatus(JobStatus status) {
    _jobStatus = status;
    notifyListeners();
  }

  void setBackendRunning(bool value) {
    if (_isBackendRunning != value) {
      _isBackendRunning = value;
      notifyListeners();
    }
  }

  void setLastError(Failure? failure) {
    _lastError = failure;
    notifyListeners();
  }

  void setSelectedTask(String? taskId) {
    _selectedTaskId = taskId;
    notifyListeners();
  }

  void lockSolver(String taskId) {
    assert(!_isSolverLocked, "Solver must be unlocked before locking");
    _isSolverLocked = true;
    AppLogger.info('SOLVER', '[DND_LOCK] timestamp=${DateTime.now().toIso8601String()} taskId=$taskId');
    notifyListeners();
  }

  void unlockSolver(String reason) {
    _isSolverLocked = false;
    AppLogger.info('SOLVER', '[DND_UNLOCK] timestamp=${DateTime.now().toIso8601String()} reason=$reason');
    notifyListeners();
  }

  /// Valida un'azione di drop secondo le regole di business.
  /// Ritorna null se ok, altrimenti il messaggio di errore.
  String? validateAndProcessDrop({
    required String taskId,
    required DateTime fromDate,
    required DateTime targetDate,
  }) {
    if (_config == null || _data == null) return "Stato non inizializzato";

    final effectiveTimeFence = _config!.timeFence ?? DateTime.now();
    final source = _config!.timeFence != null ? "config" : "fallback";
    final timeFenceStr = effectiveTimeFence.toIso8601String().split('T')[0];
    AppLogger.info('SOLVER', '[DND_TIMEFENCE_SOURCE] value=$timeFenceStr source=$source');
    
    AppLogger.trace('SOLVER', '[DND_VALIDATE] taskId=$taskId fromDate=${fromDate.toIso8601String().split('T')[0]} targetDate=${targetDate.toIso8601String().split('T')[0]} timeFence=$timeFenceStr');

    // Assert: targetDate è dentro l'orizzonte del mese corrente
    assert(targetDate.month == _config!.referenceMonth.month && targetDate.year == _config!.referenceMonth.year, 
        "targetDate must be within the reference month horizon");

    final normalizedTarget = DateTime(targetDate.year, targetDate.month, targetDate.day);
    
    // Regola 1: targetDate <= TimeFence
    final normalizedFence = DateTime(effectiveTimeFence.year, effectiveTimeFence.month, effectiveTimeFence.day);
    if (normalizedTarget.isBefore(normalizedFence) || normalizedTarget.isAtSameMomentAs(normalizedFence)) {
      final msg = "Il giorno è nel passato (TimeFence bloccato)";
      AppLogger.trace('SOLVER', '[DND_REJECT] taskId=$taskId targetDate=${normalizedTarget.toIso8601String().split('T')[0]} reason=past_timefence message="$msg"');
      return msg;
    }

    // Regola 2: targetDate == fromDate
    if (DateUtils.isSameDay(fromDate, targetDate)) {
      AppLogger.trace('SOLVER', '[DND_VALIDATE] taskId=$taskId result=rejected reason=same_day');
      return "IGNORE"; // Silenzioso
    }

    // Regola 3: Giorno non lavorativo (Chiusure, weekend senza straordinario)
    final mod = _data!.modifiers[normalizedTarget];
    final isWeekend = normalizedTarget.weekday >= 6;
    final hasOvertime = mod?.straordinario != null;
    final isClosed = mod?.chiusuraAziendale ?? false;

    if ((isWeekend || isClosed) && !hasOvertime) {
      final msg = "Giorno non lavorativo";
      AppLogger.trace('SOLVER', '[DND_REJECT] taskId=$taskId targetDate=${normalizedTarget.toIso8601String().split('T')[0]} reason=non_workable message="$msg"');
      return msg;
    }

    // Regola 4: techsAvailable == 0
    final nMax = _config!.nMax;
    final techsIndisp = mod?.tecnicoIndisponibile ?? 0;
    final demo = mod?.demo ?? 0;
    final meccanico = mod?.meccanico ?? 0;
    final availBase = (nMax - techsIndisp - demo - meccanico).clamp(0, nMax);
    
    final int effectiveAvail = hasOvertime ? mod!.straordinario!.numTecnici : availBase;
    
    // Assert: techsAvailable >= 0
    assert(effectiveAvail >= 0, "techsAvailable cannot be negative");

    if (effectiveAvail <= 0) {
      final msg = "Nessun tecnico disponibile in questa data";
      AppLogger.trace('SOLVER', '[DND_REJECT] taskId=$taskId targetDate=${normalizedTarget.toIso8601String().split('T')[0]} reason=no_techs message="$msg"');
      return msg;
    }

    // Successo
    AppLogger.trace('SOLVER', '[DND_VALIDATE] taskId=$taskId targetDate=${normalizedTarget.toIso8601String().split('T')[0]} result=ok');
    return null;
  }

  Future<void> checkBackendHealth() async {
    if (_isOptimizing) return; // Sospendi health check durante job attivo
    
    final result = await _apiService.checkHealth();
    result.fold(
      onSuccess: (healthy) => setBackendRunning(healthy),
      onError: (failure) => setBackendRunning(false),
    );
  }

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

  Future<void> killBackend() async {
    await _backendManager.killBackendProcesses();
    setBackendRunning(false);
  }

  void stopBackend() {
    _backendManager.stopBackend();
    setBackendRunning(false);
  }

  @override
  void dispose() {
    _stopSlowFill();
    super.dispose();
  }

  Map<String, dynamic> _getOptimizationSettings() {
    if (_config == null) return {};
    final settings = {
      'allow_multiple_tasks_per_day': _config!.allowMultipleTasksPerDay,
      'H_max': _config!.hMax,
      'N_max': _config!.nMax,
      'N_vans': _config!.vansCount,
      'Buffer_Time': _config!.bufferTime,
      'Travel_Between_Tasks': _config!.travelTimeBetweenTasks,
      'Time_Fence': _config!.timeFence?.toIso8601String().split('T')[0],
      'relative_gap_limit': _config!.relativeGapLimit,
      'max_time_in_seconds': _config!.maxTimeInSeconds,
      
      'weight_completion_bonus': _config!.wCompletion,
      'weight_stuck_penalty': _config!.wStuck,
      'weight_span_penalty': _config!.wSpan,
      'weight_tech_stability_bonus': _config!.wStability,
      'weight_hourly_base': _config!.wHourlyBase,
      'weight_early_finish_factor': _config!.wEarlyFinish,
      'weight_priority_boost_factor': _config!.wPriorityBoost,
      'weight_delay_penalty': _config!.wDelay,
      'weight_parallelism_bonus': _config!.wParallelism,
      'weight_travel_malus': _config!.wTravelMalus,
      'weight_continuity_bonus': _config!.wContinuity,
      'weight_concentration_penalty': _config!.wConcentration,
      'weight_fragmentation_penalty': _config!.wFragmentation,
      'weight_underfill_penalty': _config!.wUnderfill,
      'threshold_small_task_limit': _config!.tSmallTask,
      'threshold_medium_task_limit': _config!.tMediumTask,
      'threshold_completion_threshold': _config!.tCompletion,
      'split_threshold': _config!.splitThreshold,
    };
    AppLogger.trace('SOLVER', "[SOLVER STATE] Generazione settings per payload: $settings");
    return settings;
  }

  Future<bool> optimize({bool repairAfterDrop = false}) async {
    try {
      if (_isSolverLocked || _isOptimizing) return false;
      if (_config == null || _data == null) return false;

      // Impostiamo subito lo stato per bloccare la UI ed evitare doppie chiamate
      setOptimizing(true);
      setLastError(null);

      // 1. Preparazione Payload
      final yy = (_config!.referenceMonth.year % 100).toString().padLeft(2, '0');
      final mm = _config!.referenceMonth.month.toString().padLeft(2, '0');
      final formattedDate = "$yy$mm";
      final settings = _getOptimizationSettings();

      final payloadTasks = _data!.tasks.map((t) {
        final json = t.toJson();
        if (t.isFixed) assert(json['StartDateUserj'] != null, "Fixed task ${t.id} missing StartDateUserj");
        return json;
      }).toList();

      final payloadStr = jsonEncode({
        'settings': settings,
        'tasks': payloadTasks,
        'start_date': formattedDate,
        'repairAfterDrop': repairAfterDrop,
      });
      AppLogger.info('SOLVER', '[OPTIMIZE_POST_START] source=${repairAfterDrop ? "drag_drop" : "manual"} taskCount=${payloadTasks.length} payloadBytes=${payloadStr.length}');

      // 2. Chiamata await POST /optimize (tramite ApiService che gestisce log e parsing)
      final startResult = await _apiService.optimizePlanning(
        tasks: payloadTasks,
        globalSettings: settings,
        capacityModifiers: _data!.modifiers.entries
            .where((e) => !e.value.isEmpty)
            .map((e) => e.value.toMap(e.key))
            .toList(),
        startDate: formattedDate,
        repairAfterDrop: repairAfterDrop,
      );

      // 5. Se job_id mancante o fallimento API
      if (startResult.isError) {
        setLastError(startResult.failure!);
        setJobStatus(JobStatus.failed);
        setOptimizing(false); // Sblocchiamo la UI
        AppLogger.info('SOLVER', '[OPTIMIZE_POST_PARSED] ok=false jobId=null error="${startResult.failure!.message}"');
        return false;
      }

      // 6. Se job_id valido
      final data = startResult.data!;
      final jobId = data['job_id'] as String?;

      setJobStatus(JobStatus.processing);
      _currentJobId = jobId;
      rawProgress.value = 2;
      displayProgress.value = 2.5;

      // 7. Log processing
      AppLogger.info('SOLVER', '[SOLVERSTATE_SET_PROCESSING] jobId=$jobId progress=2.5');

      assert(jobId != null && jobId.isNotEmpty, "jobId != null && jobId.isNotEmpty prima di aprire overlay");
      // 9. Log overlay open
      AppLogger.info('SOLVER', '[OPTIMIZATION_OVERLAY_OPEN] jobId=$jobId');

      assert(jobId != null && jobId.isNotEmpty, "jobId != null && jobId.isNotEmpty prima di startPolling");
      assert(_currentJobId == jobId, "currentJobId dello state == jobId al momento del polling");
      
      // 10. Avvia polling e 11. log [POLL_START]
      AppLogger.info('SOLVER', '[POLL_START] jobId=$jobId');
      return await _pollJobStatus(jobId!);

    } catch (e) {
      setLastError(Failure(e.toString()));
      setJobStatus(JobStatus.failed);
      setOptimizing(false);
      AppLogger.warn('SOLVER', '[OPTIMIZE_EXCEPTION] phase=optimize message="$e"');
      return false;
    }
  }

  Future<bool> _pollJobStatus(String jobId) async {
    final startTime = DateTime.now();
    final userMaxTime = (_config?.maxTimeInSeconds ?? 30).toInt();
    final timeoutSeconds = (userMaxTime * 1.5).toInt();
    
    int consecutiveUnchanged = 0;
    Map<String, dynamic>? lastResponse;
    AppLogger.info('SOLVER', '[SOLVERSTATE_SET_PROCESSING] previousStatus=$_jobStatus newJobId=$jobId');
    setJobStatus(JobStatus.processing);

    AppLogger.info('SOLVER', '[POLL_START] jobId=$jobId intervalMs=500'); // Initial delay is 500
    bool isFirstTick = true;

    while (DateTime.now().difference(startTime).inSeconds < timeoutSeconds) {
      final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
      AppLogger.trace('SOLVER', '[POLL_TIMEOUT_CHECK] elapsed=${elapsedMs}ms maxTime=${timeoutSeconds}s isOvertime=${elapsedMs > userMaxTime * 1000}');

      if (!_isOptimizing) return false;

      final statusResult = await _apiService.getJobStatus(jobId, lastResponse: lastResponse);
      
      if (isFirstTick) {
        final statusStr = statusResult.fold(onSuccess: (d) => d['status'], onError: (_) => 'error');
        final firstElapsed = DateTime.now().difference(startTime).inMilliseconds;
        AppLogger.trace('SOLVER', '[POLL_FIRST_TICK] jobId=$jobId elapsed=$firstElapsed status=$statusStr');
        isFirstTick = false;
      }

      final shouldContinue = statusResult.fold(
        onSuccess: (data) {
          final status = data['status'];
          final progress = data['progress'] as int? ?? 0;
          
          AppLogger.trace('SOLVER', '[POLL_TICK] jobId=$jobId elapsed=${DateTime.now().difference(startTime).inMilliseconds}ms status=$status progress=$progress');

          bool isChanged = lastResponse == null || !_apiService.isSemanticEqual(lastResponse!, data);
          
          if (isChanged) {
            consecutiveUnchanged = 0;
            lastResponse = data;
            
            rawProgress.value = progress;
            final elapsedSeconds = DateTime.now().difference(startTime).inMilliseconds / 1000.0;
            _updateDisplayedProgress(progress, elapsedSeconds, userMaxTime.toDouble());
            notifyListeners();
          } else {
            consecutiveUnchanged++;
          }
          
          if (status == 'completed') {
            final wallTime = DateTime.now().difference(startTime).inSeconds;
            final gap = data['gap'] ?? 'N/A';
            final solutions = data['solutions'] ?? 'N/A';
            AppLogger.info('SOLVER', '[RESULT_RECEIVED] jobId=$jobId wallTime=${wallTime}s gap=$gap% solutions=$solutions');

            final success = _processResults(data, jobId, startTime);
            return !success; // If success, return false to stop loop
          } else if (status == 'done') {
            final wallTime = DateTime.now().difference(startTime).inSeconds;
            AppLogger.info('SOLVER', '[JOB_STATUS_TRANSITION] jobId=$jobId from=processing to=done wall_time=${wallTime}s');
            
            final success = _processResults(data, jobId, startTime);
            return !success;
          } else if (status == 'failed') {
            _stopSlowFill();
            final error = data['error'] ?? 'Errore sconosciuto nel backend';
            AppLogger.info('SOLVER', '[RESULT_PARSE_END] success=false error=$error');
            setLastError(Failure(error));
            setJobStatus(JobStatus.failed);
            setOptimizing(false);
            return false;
          }
          return true;
        },
        onError: (failure) {
          setLastError(failure);
          setJobStatus(JobStatus.failed);
          setOptimizing(false);
          return false;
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
        AppLogger.warn('SOLVER', '[POLL_FORCE_COMPLETE] reason=timeout_exceeded elapsed=${DateTime.now().difference(startTime).inSeconds}s');
        final success = _processResults(lastResponse!, jobId, startTime);
        return success;
      }
    }

    setLastError(Failure("Timeout: L'ottimizzazione sta impiegando troppo tempo."));
    setJobStatus(JobStatus.failed);
    setOptimizing(false);
    return false;
  }

  /// Helper per processare i risultati finali (completati o forzati)
  bool _processResults(Map<String, dynamic> data, String jobId, DateTime startTime) {
    final rawFormatted = data['formatted_results'] as List?;
    final scheduleRaw = data['schedule'] as List?;
    AppLogger.info('SOLVER', '[RESULT_PARSE_START] taskCount=${scheduleRaw?.length ?? 0} slotCount=${rawFormatted?.length ?? 0}');

    if (rawFormatted == null) {
      setLastError(Failure("Errore di comunicazione: formatted_results mancante"));
      setJobStatus(JobStatus.failed);
      setOptimizing(false);
      return false;
    }

    // Validazione strutturale delle chiavi JSON
    for (var dayData in rawFormatted) {
      if (dayData is! Map || !dayData.containsKey('date') || !dayData.containsKey('slots')) {
        setLastError(Failure("Errore di comunicazione: struttura dati Gantt non valida"));
        setJobStatus(JobStatus.failed);
        setOptimizing(false);
        return false;
      }
    }

    _schedule = (data['schedule'] as List? ?? []).map((e) => ScheduleEntry.fromMap(e)).toList();
    _formattedResults = List<Map<String, dynamic>>.from(rawFormatted);
    _recalculateKpis(); // Ricalcolo dopo ricezione risultati
    
    // Fix 3: Completamento forzato
    setJobStatus(JobStatus.completed);
    final lastP = displayProgress.value.toInt();
    AppLogger.info('SOLVER', '[JOB_FINISHED] jobId=$jobId elapsed=${DateTime.now().difference(startTime).inMilliseconds}ms lastProgress=$lastP%');
    displayProgress.value = 100.0; 
    _stopSlowFill();
    
    AppLogger.info('SOLVER', '[RESULT_PARSE_END] success=true error=null');

    // L'animazione finale a 1.0 verrà gestita dal widget tramite TweenAnimationBuilder o simile
    // che osserva il cambiamento di stato a completed.
    Future.delayed(const Duration(milliseconds: 1300)).then((_) => setOptimizing(false));
    return true;
  }

  void clearResults() {
    _schedule = null;
    _formattedResults = null;
    notifyListeners();
  }
}
