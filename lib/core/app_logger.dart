import 'package:flutter/foundation.dart';

enum LogLevel { trace, info, warn, error, summary }

class AppLogger {
  /// Livello minimo visibile in console. `trace` è disabilitato di default.
  static LogLevel minLevel = LogLevel.info;

  static void trace(String module, String message) {
    _log(LogLevel.trace, module, message);
  }

  static void info(String module, String message) {
    _log(LogLevel.info, module, message);
  }

  static void warn(String module, String message) {
    _log(LogLevel.warn, module, message);
  }

  static void error(String module, String message) {
    _log(LogLevel.error, module, message, force: true);
  }

  /// Riepiloghi importanti (es. risultato ottimizzazione) — sempre visibili in debug.
  static void summary(String module, String message) {
    _log(LogLevel.summary, module, message, force: kDebugMode);
  }

  /// Filtra l'output stdout del backend Python: solo eventi rilevanti.
  static void backendLine(String line) {
    if (!kDebugMode || !_shouldShowBackendLine(line)) return;
    debugPrint('[BACKEND] $line');
  }

  static bool _shouldShowBackendLine(String line) {
    if (line.contains('ACPLANNER_PORT:')) return false;

    const keepPatterns = [
      '═══',
      '===',
      '---',
      'OTTIMIZZAZIONE',
      '[SOLVER] solve_complete',
      'WARNING_SUBOPTIMAL',
      'Early stopping',
      '[INFEASIBLE]',
      '[MODEL_INVALID]',
      'CRASH',
      '[ERROR]',
      'Exception Handler',
      '[WEEK-MEAN]',
      '[SECOND-MONTH-MEAN]',
      'Qualita:',
      'Cantieri:',
      'Obiettivo Reale:',
      'Bound Reale:',
      'Gap:',
      'Tempo:',
      'Soluzioni trovate:',
      'Branching:',
      'Conflitti:',
      'Det. Time:',
      'Giornate idle:',
      'Task frammentati:',
      'STATUS          :',
      'GAP_RELATIVE    :',
      'OBJECTIVE_VALUE :',
      'WALL_TIME       :',
      'BRANCHES        :',
      'CONFLICTS       :',
      'METRIC_COMPLETED_TASKS',
      'METRIC_TOTAL_FRAGMENTS',
      'METRIC_EMPTY_DAYS',
      'METRIC_PERFECT_FIT_BONUS',
      'Cantieri Perfect Fit:',
    ];

    for (final pattern in keepPatterns) {
      if (line.contains(pattern)) return true;
    }
    return false;
  }

  static void _log(
    LogLevel level,
    String module,
    String message, {
    bool force = false,
  }) {
    if (!force && !kDebugMode) return;
    if (!force && level.index < minLevel.index) return;

    final prefix = switch (level) {
      LogLevel.trace => 'TRACE',
      LogLevel.info => 'INFO',
      LogLevel.warn => 'WARN',
      LogLevel.error => 'ERROR',
      LogLevel.summary => '★',
    };

    debugPrint('[$prefix][$module] $message');
  }
}
