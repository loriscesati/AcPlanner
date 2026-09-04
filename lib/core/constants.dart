class AppConstants {
  static const String backendHost = '127.0.0.1';
  static const int backendPort = 8000; // Default/Fallback
  
  static const Duration apiTimeout = Duration(seconds: 30);
  static const Duration healthCheckInterval = Duration(seconds: 5);
  
  // Polling Strategy
  static const int initialPollingDelayMs = 500;
  static const int maxPollingDelayMs = 5000;
  static const double pollingBackoffMultiplier = 1.5;
  
  // Percorsi (da adattare in base al deployment)
  static const String pythonCommand = 'python';
  static const String backendScriptPath = 'backend/main.py';
}

// ── Gantt Layout ──────────────────────────────────────
const double kGanttDateColWidth = 100.0;
const double kGanttHeaderHeight = 40.0;
const double kGanttWeekendHeightFactor = 0.8;
const double kGanttSelectionBorderWidth = 2.5;
const double kGanttCompletionBarHeight = 3.0;

// ── KPI & Business Logic ──────────────────────────────
const double kKpiFleetWarningMultiplier = 2.0;

// ── Timing ────────────────────────────────────────────
const int kBackendBindDelayMs = 800;
const int kPollingIntervalFastMs = 500;
const int kPollingIntervalMediumMs = 1000;
const int kPollingIntervalSlowMs = 2000;
const int kPollingIntervalIdleMs = 4000;


