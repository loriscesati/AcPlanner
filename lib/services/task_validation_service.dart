import '../models/planner_models.dart';
import '../models/task_validation_model.dart';
import '../state/app_config_state.dart';

class TaskValidationService {
  static Map<String, TaskValidationStatus> evaluateAllTaskConstraints({
    required List<TaskModel> tasks,
    required AppConfigState config,
    required Map<DateTime, DayCapacityModifiers> modifiers,
  }) {
    final Map<String, TaskValidationStatus> results = {};

    // 1. Proiezione giornaliera risorse per cantieri con data forzata
    final Map<DateTime, int> dailyTechUsage = {};
    final Map<DateTime, int> dailyTechStartingUsage = {};
    final Map<DateTime, int> dailyVanUsage = {};
    final Map<DateTime, int> dailyVanStartingUsage = {};
    final Map<DateTime, List<String>> dailyTasksOnDate = {};
    final Map<String, List<DateTime>> taskScheduledDates = {};

    for (final t in tasks) {
      if (t.isStandby) continue;
      if (t.startDateUserJ == null || t.startDateUserJ!.isEmpty) continue;

      final startDt = DateTime.tryParse(t.startDateUserJ!.split('T')[0]);
      if (startDt == null) continue;

      // Check per date non valide (inizio dopo scadenza)
      if (t.dueDate != null && t.dueDate!.isNotEmpty) {
        final dueDt = DateTime.tryParse(t.dueDate!.split('T')[0]);
        if (dueDt != null && startDt.isAfter(dueDt)) {
          results[t.id] = TaskValidationStatus(
            type: TaskValidationErrorType.hardInvalidDates,
            message: "La data di inizio forzata (${_formatDate(startDt)}) è successiva alla data di scadenza (${_formatDate(dueDt)}).",
            dateString: _formatDate(startDt),
            conflictingTaskIds: [t.id],
          );
          continue;
        }
      }

      final vector = t.calculateRequiredWorkforceVector(
        hMax: config.hMax,
        overtimeLimit: config.overtimeLimit,
      );
      if (vector.isEmpty) continue;

      final isTrasferta = t.isTrasferta ?? false;
      DateTime curr = DateTime(startDt.year, startDt.month, startDt.day);
      final List<DateTime> datesForTask = [];

      for (int i = 0; i < vector.length; i++) {
        while (!isTrasferta && (curr.weekday >= 6 || (modifiers[curr]?.chiusuraAziendale ?? false))) {
          curr = curr.add(const Duration(days: 1));
        }

        final normalized = DateTime(curr.year, curr.month, curr.day);
        datesForTask.add(normalized);

        final techs = vector[i];
        final vans = (techs + 2) ~/ 3;

        dailyTechUsage[normalized] = (dailyTechUsage[normalized] ?? 0) + techs;
        dailyVanUsage[normalized] = (dailyVanUsage[normalized] ?? 0) + vans;
        if (i == 0) {
          dailyTechStartingUsage[normalized] = (dailyTechStartingUsage[normalized] ?? 0) + techs;
          dailyVanStartingUsage[normalized] = (dailyVanStartingUsage[normalized] ?? 0) + vans;
        }
        dailyTasksOnDate.putIfAbsent(normalized, () => []).add(t.id);

        curr = curr.add(const Duration(days: 1));
      }
      taskScheduledDates[t.id] = datesForTask;
    }

    // 2. Valutazione errori hard e avvisi soft per ciascun cantiere
    for (final t in tasks) {
      if (results.containsKey(t.id)) continue;
      if (t.isStandby) {
        results[t.id] = TaskValidationStatus.ok;
        continue;
      }

      final dates = taskScheduledDates[t.id];
      if (dates == null || dates.isEmpty) {
        results[t.id] = TaskValidationStatus.ok;
        continue;
      }

      TaskValidationStatus? taskStatus;

      for (int dayIdx = 0; dayIdx < dates.length; dayIdx++) {
        final d = dates[dayIdx];
        final techReq = dailyTechUsage[d] ?? 0;
        final techStartingReq = dailyTechStartingUsage[d] ?? 0;
        final techAvail = getDailyNMax(d, config, modifiers);

        // Check Tecnici Esauriti (Hard Error SOLO SE i cantieri in PARTENZA quel giorno superano la capienza)
        if (techStartingReq > techAvail) {
          taskStatus = TaskValidationStatus(
            type: TaskValidationErrorType.hardTechniciansExceeded,
            message: "Superamento capienza tecnici il ${_formatDate(d)} per cantieri in partenza: richiesti $techStartingReq, disponibili $techAvail.",
            dateString: _formatDate(d),
            requiredResource: techStartingReq,
            availableResource: techAvail,
            conflictingTaskIds: dailyTasksOnDate[d] ?? [],
          );
          break;
        }

        // Check Furgoni Esauriti (Hard Error SOLO SE i cantieri in PARTENZA quel giorno superano i furgoni)
        final vanStartingReq = dailyVanStartingUsage[d] ?? 0;
        final vanAvail = config.vansCount;
        if (vanAvail > 0 && vanStartingReq > vanAvail) {
          final cantieriCount = dailyTasksOnDate[d]?.length ?? 0;
          taskStatus = TaskValidationStatus(
            type: TaskValidationErrorType.hardVansExceeded,
            message: "Superamento flotta furgoni il ${_formatDate(d)} per cantieri in partenza: servono $vanStartingReq furgoni per i $cantieriCount cantieri contemporanei (disponibili $vanAvail furgoni).",
            dateString: _formatDate(d),
            requiredResource: vanStartingReq,
            availableResource: vanAvail,
            conflictingTaskIds: dailyTasksOnDate[d] ?? [],
          );
          break;
        }

        // Check Frammentazione Forzata (Soft Warning): la capienza del giorno d è superata dalla prosecuzione di cantieri plurigiornalieri
        if (taskStatus == null && techReq > techAvail) {
          taskStatus = TaskValidationStatus(
            type: TaskValidationErrorType.softFragmentation,
            message: "Il cantiere verrà frammentato: il giorno ${_formatDate(d)} la capacità è satura ($techReq/$techAvail tecnici richiesti), la prosecuzione o lavorazione verrà distribuita dal solver.",
            dateString: _formatDate(d),
            requiredResource: techReq,
            availableResource: techAvail,
            conflictingTaskIds: dailyTasksOnDate[d] ?? [],
          );
        }
      }

      results[t.id] = taskStatus ?? TaskValidationStatus.ok;
    }

    return results;
  }

  static int getDailyNMax(DateTime date, AppConfigState config, Map<DateTime, DayCapacityModifiers> modifiers) {
    return getDailyCapacity(date, config.nMax, modifiers);
  }

  static int getDailyCapacity(DateTime date, int nMax, Map<DateTime, DayCapacityModifiers> modifiers) {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final modifier = modifiers[normalizedDate];

    if (modifier != null && modifier.straordinario != null) {
      return modifier.straordinario!.numTecnici;
    }
    if (date.weekday >= 6) return 0;
    if (modifier != null && modifier.chiusuraAziendale) return 0;

    final techsUnavailable = modifier != null
        ? (modifier.tecnicoIndisponibile + modifier.demo)
        : 0;
    return (nMax - techsUnavailable).clamp(0, nMax).toInt();
  }

  static String _formatDate(DateTime dt) {
    return "${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}";
  }
}
