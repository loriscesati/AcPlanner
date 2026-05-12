import 'dart:async';
import 'package:flutter/material.dart';
import '../state/solver_state.dart';
import '../core/app_logger.dart';
import '../models/planner_models.dart';
import 'loading_text_bar.dart';

class OptimizationOverlay extends StatefulWidget {
  final SolverState solver;
  const OptimizationOverlay({super.key, required this.solver});

  @override
  State<OptimizationOverlay> createState() => _OptimizationOverlayState();
}

class _OptimizationOverlayState extends State<OptimizationOverlay> {
  Timer? _timer;
  int _textIndex = 0;
  final List<String> _processingTexts = [
    "Analizzando i cantieri...",
    "Applicando i vincoli...",
    "Ottimizzando le assegnazioni...",
    "Finalizzando il piano...",
  ];

  @override
  void initState() {
    super.initState();
    AppLogger.trace('PLANNER', '[OPTIMIZATION_OVERLAY_OPEN] jobId=${widget.solver.jobId ?? "null"} progress=${widget.solver.displayProgress.value}');
    if (widget.solver.jobStatus == JobStatus.processing) {
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _textIndex = 0;
    _timer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (mounted && widget.solver.jobStatus == JobStatus.processing) {
        setState(() {
          _textIndex = (_textIndex + 1) % _processingTexts.length;
        });
      }
    });
  }

  @override
  void didUpdateWidget(OptimizationOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.solver.jobStatus != oldWidget.solver.jobStatus) {
      if (widget.solver.jobStatus == JobStatus.processing) {
        _startTimer();
      } else {
        _timer?.cancel();
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _getStatusLabel() {
    switch (widget.solver.jobStatus) {
      case JobStatus.queued:
        return "In attesa di avvio...";
      case JobStatus.processing:
        return _processingTexts[_textIndex];
      case JobStatus.completed:
        return "Piano calcolato!";
      case JobStatus.failed:
        return "Errore durante il calcolo";
      default:
        return "Ottimizzazione in corso...";
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final status = widget.solver.jobStatus;
    
    return Container(
      color: colorScheme.surface.withValues(alpha: 0.96),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Messaggio di stato testuale ciclico o fisso
            Text(
              _getStatusLabel(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.5,
                color: status == JobStatus.failed 
                    ? Colors.red[900] 
                    : colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
            const SizedBox(height: 48),
            // La nuova loading bar con effetto clip sul testo
            ValueListenableBuilder<double>(
              valueListenable: widget.solver.displayProgress,
              builder: (context, progress, child) {
                return LoadingTextBar(
                  progress: progress,
                  status: status,
                  error: status == JobStatus.failed ? widget.solver.lastError?.message : null,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
