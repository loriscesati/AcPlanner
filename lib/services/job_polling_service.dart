import 'dart:async';
import 'package:flutter/foundation.dart';
import '../core/failure.dart';
import '../core/app_logger.dart';
import 'api_service.dart';

enum JobPollEventType {
  progress,
  completed,
  failed,
  infeasible,
  error,
}

class JobPollEvent {
  final JobPollEventType type;
  final Map<String, dynamic>? data;
  final Failure? failure;
  final List<String>? infeasibilityHints;
  final String? errorMessage;
  final double? gap;
  final int progress;
  final Duration elapsed;

  JobPollEvent({
    required this.type,
    this.data,
    this.failure,
    this.infeasibilityHints,
    this.errorMessage,
    this.gap,
    this.progress = 0,
    required this.elapsed,
  });
}

class JobPollingService {
  final ApiService _apiService;
  final Duration Function()? _elapsedProvider;

  JobPollingService(this._apiService, {Duration Function()? elapsedProvider})
      : _elapsedProvider = elapsedProvider;

  Stream<JobPollEvent> startPolling(
    String jobId, {
    required bool Function() isOptimizing,
    Duration timeout = const Duration(seconds: 300),
    Duration Function()? elapsedProvider,
  }) async* {
    final effectiveElapsedProvider = elapsedProvider ?? _elapsedProvider;
    Map<String, dynamic>? lastResponse;
    int consecutiveUnchanged = 0;
    bool isFirstTick = true;
    final stopwatch = Stopwatch()..start();
    Duration getElapsed() => effectiveElapsedProvider != null ? effectiveElapsedProvider() : stopwatch.elapsed;
    int retryCount = 0;

    AppLogger.trace(
      'SOLVER',
      '[POLL_CLOCK] source=${effectiveElapsedProvider != null ? "injected" : "real"}',
    );
    AppLogger.trace(
      'SOLVER',
      '[POLL_BUDGET] seconds=${timeout.inSeconds}',
    );

    while (isOptimizing()) {
      final elapsed = getElapsed();
      if (elapsed.inSeconds > timeout.inSeconds) {
        final finalStatusResult = await _apiService.getJobStatus(
          jobId,
          lastResponse: lastResponse,
        );

        if (finalStatusResult.isError) {
          AppLogger.trace('SOLVER', '[POLL_FINAL_STATUS] outcome=network_error');
          if (lastResponse != null && lastResponse['formatted_results'] != null) {
            AppLogger.warn(
              'SOLVER',
              '[POLL_FORCE_COMPLETE] reason=timeout_exceeded elapsed=${elapsed.inSeconds}s',
            );
            try {
              _apiService.validateIncomingPayload(lastResponse);
              yield JobPollEvent(
                type: JobPollEventType.completed,
                data: lastResponse,
                elapsed: elapsed,
              );
            } on PayloadInconsistencyException catch (e) {
              AppLogger.error('SOLVER', '🚨 [PAYLOAD INCONSISTENCY FORCE COMPLETE] - $e');
              yield JobPollEvent(
                type: JobPollEventType.error,
                failure: Failure("Inconsistenza dati ricevuti dal motore di calcolo."),
                elapsed: elapsed,
              );
            }
          } else {
            debugPrint('[POLL_TIMEOUT_CLASSIFICATION] kind=localPollingTimeout message=Timeout: L\'ottimizzazione sta impiegando troppo tempo.');
            yield JobPollEvent(
              type: JobPollEventType.error,
              failure: Failure(
                "Timeout: L'ottimizzazione sta impiegando troppo tempo.",
                kind: FailureKind.localPollingTimeout,
              ),
              elapsed: elapsed,
            );
          }
          return;
        }

        final finalData = finalStatusResult.value!;
        final finalStatus = finalData['status']?.toString();

        if (finalStatus == 'completed' ||
            finalStatus == 'done' ||
            finalStatus == 'OPTIMAL' ||
            finalStatus == 'FEASIBLE' ||
            finalStatus == 'success') {
          AppLogger.trace('SOLVER', '[POLL_FINAL_STATUS] outcome=completed');
          try {
            _apiService.validateIncomingPayload(finalData);
            yield JobPollEvent(
              type: JobPollEventType.completed,
              data: finalData,
              elapsed: elapsed,
            );
          } on PayloadInconsistencyException catch (e) {
            AppLogger.error('SOLVER', '🚨 [PAYLOAD INCONSISTENCY FINAL READ] - $e');
            yield JobPollEvent(
              type: JobPollEventType.error,
              failure: Failure("Inconsistenza dati ricevuti dal motore di calcolo."),
              elapsed: elapsed,
            );
          }
          return;
        } else if (finalStatus == 'failed' ||
            finalStatus == 'INFEASIBLE' ||
            finalStatus == 'MODEL_INVALID' ||
            finalStatus == 'TIMEOUT' ||
            finalStatus == 'UNKNOWN') {
          AppLogger.trace('SOLVER', '[POLL_FINAL_STATUS] outcome=terminal_error');
          final debugPhase = finalData['debug_phase'];
          final debugTraceback = finalData['debug_traceback'];
          if (debugPhase != null || debugTraceback != null) {
            AppLogger.error('SOLVER', '==================================================');
            AppLogger.error('SOLVER', '[FLUTTER-BACKEND-DEBUG] status=$finalStatus debug_phase=$debugPhase');
            AppLogger.error('SOLVER', '[FLUTTER-BACKEND-TRACEBACK]\n$debugTraceback');
            AppLogger.error('SOLVER', '==================================================');
          }
          final error = finalData['error'] ?? finalData['message'] ?? 'Errore sconosciuto nel backend';
          final hints = List<String>.from(finalData['infeasibility_hints'] ?? []);

          AppLogger.trace('SOLVER', '$finalStatus — ${hints.length} hint disponibili');

          if (finalStatus == 'INFEASIBLE' || finalStatus == 'MODEL_INVALID' || finalStatus == 'TIMEOUT' || finalStatus == 'UNKNOWN') {
            yield JobPollEvent(
              type: JobPollEventType.infeasible,
              infeasibilityHints: hints,
              elapsed: elapsed,
            );
          } else {
            AppLogger.warn('SOLVER', 'Ottimizzazione fallita: $error');
            yield JobPollEvent(
              type: JobPollEventType.failed,
              errorMessage: error,
              elapsed: elapsed,
            );
          }
          return;
        } else {
          AppLogger.trace('SOLVER', '[POLL_FINAL_STATUS] outcome=still_active');
          if (lastResponse != null && lastResponse['formatted_results'] != null) {
            AppLogger.warn(
              'SOLVER',
              '[POLL_FORCE_COMPLETE] reason=timeout_exceeded elapsed=${elapsed.inSeconds}s',
            );
            try {
              _apiService.validateIncomingPayload(lastResponse);
              yield JobPollEvent(
                type: JobPollEventType.completed,
                data: lastResponse,
                elapsed: elapsed,
              );
            } on PayloadInconsistencyException catch (e) {
              AppLogger.error('SOLVER', '🚨 [PAYLOAD INCONSISTENCY FORCE COMPLETE] - $e');
              yield JobPollEvent(
                type: JobPollEventType.error,
                failure: Failure("Inconsistenza dati ricevuti dal motore di calcolo."),
                elapsed: elapsed,
              );
            }
          } else {
            debugPrint('[POLL_TIMEOUT_CLASSIFICATION] kind=localPollingTimeout message=Timeout: L\'ottimizzazione sta impiegando troppo tempo.');
            yield JobPollEvent(
              type: JobPollEventType.error,
              failure: Failure(
                "Timeout: L'ottimizzazione sta impiegando troppo tempo.",
                kind: FailureKind.localPollingTimeout,
              ),
              elapsed: elapsed,
            );
          }
          return;
        }
      }

      final statusResult = await _apiService.getJobStatus(jobId, lastResponse: lastResponse);

      if (isFirstTick) {
        final statusStr = statusResult.fold(
          onSuccess: (d) => d['status'],
          onError: (_) => 'error',
        );
        AppLogger.trace('SOLVER', '[POLL_FIRST_TICK] jobId=$jobId elapsed=${elapsed.inMilliseconds} status=$statusStr');
        isFirstTick = false;
      }

      if (statusResult.isError) {
        retryCount++;
        if (retryCount < 3) {
          debugPrint('[POLL_RETRY] jobId=$jobId retryCount=$retryCount delay=500ms');
          await Future.delayed(const Duration(milliseconds: 500));
          continue;
        }
        AppLogger.warn('SOLVER', '[POLL_FAULT] Errore di connessione backend durante il polling: ${statusResult.failure!.message}');
        yield JobPollEvent(
          type: JobPollEventType.error,
          failure: Failure("Impossibile raggiungere il server backend. Il calcolo è stato interrotto."),
          elapsed: elapsed,
        );
        return;
      }
      retryCount = 0;

      final data = statusResult.value!;
      final status = data['status'];
      final progress = data['progress'] as int? ?? 0;

      AppLogger.trace('SOLVER', '==================================================');
      AppLogger.trace('SOLVER', '[FLUTTER-RECEIVED-PAYLOAD] status=$status progress=$progress data=$data');
      AppLogger.trace('SOLVER', '==================================================');

      AppLogger.trace(
        'SOLVER',
        '[POLL_TICK] jobId=$jobId elapsed=${elapsed.inMilliseconds}ms status=$status progress=$progress',
      );

      bool isChanged = lastResponse == null || !_apiService.isSemanticEqual(lastResponse, data);

      if (isChanged) {
        consecutiveUnchanged = 0;
        lastResponse = data;
        double? gap = data['gap'] != null ? (data['gap'] as num).toDouble() : null;
        yield JobPollEvent(
          type: JobPollEventType.progress,
          gap: gap,
          progress: progress,
          elapsed: elapsed,
        );
      } else {
        consecutiveUnchanged++;
      }

      if (status == 'completed' || status == 'done' || status == 'OPTIMAL' || status == 'FEASIBLE' || status == 'success') {
        try {
          _apiService.validateIncomingPayload(data);
          yield JobPollEvent(
            type: JobPollEventType.completed,
            data: data,
            elapsed: elapsed,
          );
        } on PayloadInconsistencyException catch (e) {
          AppLogger.error('SOLVER', '🚨 [PAYLOAD INCONSISTENCY] - $e');
          yield JobPollEvent(
            type: JobPollEventType.error,
            failure: Failure("Inconsistenza dati ricevuti dal motore di calcolo."),
            elapsed: elapsed,
          );
        }
        return;
      } else if (status == 'failed' || status == 'INFEASIBLE' || status == 'MODEL_INVALID' || status == 'TIMEOUT' || status == 'UNKNOWN') {
        final debugPhase = data['debug_phase'];
        final debugTraceback = data['debug_traceback'];
        if (debugPhase != null || debugTraceback != null) {
          AppLogger.error('SOLVER', '==================================================');
          AppLogger.error('SOLVER', '[FLUTTER-BACKEND-DEBUG] status=$status debug_phase=$debugPhase');
          AppLogger.error('SOLVER', '[FLUTTER-BACKEND-TRACEBACK]\n$debugTraceback');
          AppLogger.error('SOLVER', '==================================================');
        }
        final error = data['error'] ?? data['message'] ?? 'Errore sconosciuto nel backend';
        final hints = List<String>.from(data['infeasibility_hints'] ?? []);
        
        AppLogger.trace('SOLVER', '$status — ${hints.length} hint disponibili');

        if (status == 'INFEASIBLE' || status == 'MODEL_INVALID' || status == 'TIMEOUT' || status == 'UNKNOWN') {
          yield JobPollEvent(
            type: JobPollEventType.infeasible,
            infeasibilityHints: hints,
            elapsed: elapsed,
          );
        } else {
          AppLogger.warn('SOLVER', 'Ottimizzazione fallita: $error');
          yield JobPollEvent(
            type: JobPollEventType.failed,
            errorMessage: error,
            elapsed: elapsed,
          );
        }
        return;
      }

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
  }
}
