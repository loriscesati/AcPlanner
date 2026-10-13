// ignore_for_file: avoid_print

import '../core/app_logger.dart';

/// Rappresenta un cantiere/task caricato dall'utente.
/// Contiene i campi per la data inizio forzata (isFixed, startDateUserJ, maxDeviationJ).

/// Represents a selected cell in the Gantt chart.
class GanttCellSelected {
  final String taskId;
  final DateTime date;
  final int colIndex;

  const GanttCellSelected({
    required this.taskId,
    required this.date,
    required this.colIndex,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GanttCellSelected &&
          taskId == other.taskId &&
          date == other.date &&
          colIndex == other.colIndex;

  @override
  int get hashCode => Object.hash(taskId, date, colIndex);
}

class ProjectDetail {
  final String id;
  final double plannedHours;
  final double totalHours;
  final bool isStarted;
  final bool isCompletedReal;
  final bool isCompletedSolver;
  final double progressReal;
  final String? dueDate;
  final int workingDaysNeeded;
  final int workingDaysPlanned;

  double get progress => progressReal.clamp(0.0, 1.0);
  
  bool get isEomOverride => isCompletedSolver && !isCompletedReal;

  ProjectDetail({
    required this.id,
    required this.plannedHours,
    required this.totalHours,
    required this.isStarted,
    required this.isCompletedReal,
    required this.isCompletedSolver,
    required this.progressReal,
    this.dueDate,
    this.workingDaysNeeded = 0,
    this.workingDaysPlanned = 0,
  });
}

class TaskModel {
  final String id;
  final double wJ; // Ore totali (dal file Excel)
  final String? dueDate;
  final int priorita;
  final bool isFixed;
  final int? nMaxLocalJ;
  final String? startDateUserJ;
  final String? deadlineJ;
  final String? idCommessa;
  final String? idLavorazione;
  final int nTecnici;
  final bool preemptionLock;
  final int? maxDeviationJ;
  final bool isManualModification;
  final double? penaltyDelay;
  final double? penaltySplit;
  final List<int>? customVector;
  final bool? isTrasferta;
  final bool isStandby;

  // New KPI fields from backend response
  final int workingDaysNeeded;
  final int workingDaysPlanned;
  final bool isStarted;
  final bool isCompletedReal;
  final bool isCompletedSolver;
  final double progressReal;
  final String? venditore;

  TaskModel({
    required this.id,
    required this.wJ,
    this.dueDate,
    this.priorita = 5,
    this.isFixed = false,
    this.nMaxLocalJ,
    this.startDateUserJ,
    this.deadlineJ,
    this.idCommessa,
    this.idLavorazione,
    this.nTecnici = 1,
    this.preemptionLock = false,
    this.maxDeviationJ,
    this.isManualModification = false,
    this.penaltyDelay,
    this.penaltySplit,
    this.customVector,
    this.isTrasferta = false,
    this.isStandby = false,
    this.workingDaysNeeded = 0,
    this.workingDaysPlanned = 0,
    this.isStarted = false,
    this.isCompletedReal = false,
    this.isCompletedSolver = false,
    this.progressReal = 0.0,
    this.venditore,
  });

  factory TaskModel.fromMap(Map<String, dynamic> map) {
    List<int>? customVec;
    if (map['custom_vector'] != null) {
      if (map['custom_vector'] is List) {
        customVec = (map['custom_vector'] as List)
            .map((x) => parseAsInt(x))
            .toList();
      }
    }
    return TaskModel(
      id: map['ID_Task']?.toString() ?? 'Unknown',
      wJ: parseAsDouble(map['W_j']),
      dueDate: map['Due_Date']?.toString(),
      priorita: parseAsInt(map['Priorita'] ?? map['Local_Priority_Boost'], 5),
      isFixed: parseAsBool(map['IsFixed']),
      nMaxLocalJ: parseAsIntNullable(map['N_max_local_j']),
      startDateUserJ: map['StartDate_User_j']?.toString(),
      deadlineJ: map['Deadline_j']?.toString(),
      idCommessa: map['ID_Commessa']?.toString(),
      idLavorazione: map['ID_Lavorazione']?.toString(),
      nTecnici: parseAsInt(map['N_Tecnici'], 1),
      preemptionLock: parseAsBool(map['Preemption_Lock']),
      maxDeviationJ: parseAsIntNullable(map['Max_Deviation_j']),
      penaltyDelay: parseAsDouble(map['Penalty_Delay'], 2.0),
      penaltySplit: parseAsDouble(map['Penalty_Split'], 5.0),
      customVector: customVec,
      isTrasferta: parseAsBool(map['IsTrasferta']),
      isStandby: parseAsBool(map['IsStandby'] ?? map['is_standby']),
      workingDaysNeeded: parseAsInt(map['working_days_needed']),
      workingDaysPlanned: parseAsInt(map['working_days_planned']),
      isStarted: parseAsBool(map['is_started']),
      isCompletedReal: parseAsBool(map['is_completed_real']),
      isCompletedSolver: parseAsBool(map['is_completed_solver']),
      progressReal: parseAsDouble(map['progress_real']),
      venditore: map['venditore']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'ID_Task': id,
      'W_j': hours, // IMPORTANTE: Inviamo le ORE al backend
      'Due_Date': dueDate,
      'Priorita': priorita,
      'IsFixed': isFixed,
      'N_max_local_j': nMaxLocalJ,
      'StartDate_User_j': startDateUserJ,
      'Deadline_j': deadlineJ,
      'ID_Commessa': idCommessa,
      'ID_Lavorazione': idLavorazione,
      'N_Tecnici': nTecnici,
      'Preemption_Lock': preemptionLock,
      'Max_Deviation_j': maxDeviationJ,
      'Penalty_Delay': penaltyDelay,
      'Penalty_Split': penaltySplit,
      'custom_vector': customVector,
      'IsTrasferta': isTrasferta ?? false,
      'IsStandby': isStandby,
      'working_days_needed': workingDaysNeeded,
      'working_days_planned': workingDaysPlanned,
      'is_started': isStarted,
      'is_completed_real': isCompletedReal,
      'is_completed_solver': isCompletedSolver,
      'progress_real': progressReal,
      'venditore': venditore,
    };
  }

  Map<String, dynamic> toJson({double? hMax}) {
    final defaultLimit = (hMax != null && hours < hMax) ? 1 : 2;
    return {
      'ID_Task': id,
      'W_j': hours,
      'Due_Date': dueDate,
      'Priorita': priorita,
      'IsFixed': isFixed,
      'N_max_local_j': nMaxLocalJ ?? defaultLimit,
      'StartDateUserj': startDateUserJ,
      'Deadline_j': deadlineJ,
      'ID_Commessa': idCommessa,
      'ID_Lavorazione': idLavorazione,
      'N_Tecnici': nTecnici,
      'Preemption_Lock': preemptionLock,
      'Max_Deviation_j': maxDeviationJ,
      'Penalty_Delay': penaltyDelay,
      'Penalty_Split': penaltySplit,
      'custom_vector': customVector,
      'IsTrasferta': isTrasferta ?? false,
      'IsStandby': isStandby,
      'working_days_needed': workingDaysNeeded,
      'working_days_planned': workingDaysPlanned,
      'is_started': isStarted,
      'is_completed_real': isCompletedReal,
      'is_completed_solver': isCompletedSolver,
      'progress_real': progressReal,
      'venditore': venditore,
    };
  }

  /// wJ è espresso in ore all'interno dell'applicazione
  double get hours => wJ;
  double get oreTot => hours;

  bool get isSplit => id.endsWith('_A') || id.endsWith('_B');
  bool get isSplitPartA => id.endsWith('_A');
  bool get isSplitPartB => id.endsWith('_B');

  /// Ritorna il numero massimo di tecnici per questo cantiere, usando nMaxLocalJ se presente oppure il valore teorico (1 se hours < hMax, altrimenti 2).
  int effectiveNMaxLocal(double hMax) => nMaxLocalJ ?? (hours < hMax ? 1 : 2);

  List<int> calculateRequiredWorkforceVector({
    required double hMax,
    double overtimeLimit = 0.0,
    bool ignoreCustom = false,
    bool rawTheoretical = false,
  }) {
    if (!rawTheoretical && !ignoreCustom && customVector != null && customVector!.isNotEmpty) {
      return customVector!;
    }
    final int capTecnici = effectiveNMaxLocal(hMax);
    final double capacityPerDay = capTecnici * hMax;

    if (capacityPerDay <= 0) return [];

    final int daysPieni = (hours / capacityPerDay).floor();
    final double oreResiduo = hours - (daysPieni * capacityPerDay);

    List<int> vector = [];
    if (oreResiduo > 1e-5) {
      final int calculatedTecniciResiduo = (oreResiduo / hMax).ceil();
      if (!rawTheoretical && calculatedTecniciResiduo == 1 && daysPieni > 0 && overtimeLimit > 0.0 && (oreResiduo <= capTecnici * overtimeLimit + 1e-5)) {
        vector = List<int>.filled(daysPieni, capTecnici);
      } else {
        int tecniciResiduo = calculatedTecniciResiduo;
        if (!rawTheoretical) {
          if (capTecnici >= 4) {
            if (tecniciResiduo < 3) {
              tecniciResiduo = 3;
            }
          } else {
            tecniciResiduo = capTecnici;
          }
        }
        vector = [...List<int>.filled(daysPieni, capTecnici), tecniciResiduo];
      }
    } else {
      vector = List<int>.filled(daysPieni, capTecnici);
    }
    return vector;
  }

  TaskModel copyWith({
    String? id,
    double? wJ,
    String? dueDate,
    bool clearDueDate = false,
    int? priorita,
    bool? isFixed,
    int? nMaxLocalJ,
    bool clearNMaxLocalJ = false,
    String? startDateUserJ,
    bool clearStartDateUserJ = false,
    String? deadlineJ,
    bool clearDeadlineJ = false,
    String? idCommessa,
    String? idLavorazione,
    int? nTecnici,
    bool? preemptionLock,
    int? maxDeviationJ,
    bool? isManualModification,
    double? penaltyDelay,
    double? penaltySplit,
    List<int>? customVector,
    bool clearCustomVector = false,
    bool? isTrasferta,
    bool? isStandby,
    int? workingDaysNeeded,
    int? workingDaysPlanned,
    bool? isStarted,
    bool? isCompletedReal,
    bool? isCompletedSolver,
    double? progressReal,
    String? venditore,
  }) {
    return TaskModel(
      id: id ?? this.id,
      wJ: wJ ?? this.wJ,
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      priorita: priorita ?? this.priorita,
      isFixed: isFixed ?? this.isFixed,
      nMaxLocalJ: clearNMaxLocalJ ? null : (nMaxLocalJ ?? this.nMaxLocalJ),
      startDateUserJ: clearStartDateUserJ ? null : (startDateUserJ ?? this.startDateUserJ),
      deadlineJ: clearDeadlineJ ? null : (deadlineJ ?? this.deadlineJ),
      idCommessa: idCommessa ?? this.idCommessa,
      idLavorazione: idLavorazione ?? this.idLavorazione,
      nTecnici: nTecnici ?? this.nTecnici,
      preemptionLock: preemptionLock ?? this.preemptionLock,
      maxDeviationJ: maxDeviationJ ?? this.maxDeviationJ,
      isManualModification: isManualModification ?? this.isManualModification,
      penaltyDelay: penaltyDelay ?? this.penaltyDelay,
      penaltySplit: penaltySplit ?? this.penaltySplit,
      customVector: clearCustomVector
          ? null
          : (customVector ?? this.customVector),
      isTrasferta: isTrasferta ?? this.isTrasferta,
      isStandby: isStandby ?? this.isStandby,
      workingDaysNeeded: workingDaysNeeded ?? this.workingDaysNeeded,
      workingDaysPlanned: workingDaysPlanned ?? this.workingDaysPlanned,
      isStarted: isStarted ?? this.isStarted,
      isCompletedReal: isCompletedReal ?? this.isCompletedReal,
      isCompletedSolver: isCompletedSolver ?? this.isCompletedSolver,
      progressReal: progressReal ?? this.progressReal,
      venditore: venditore ?? this.venditore,
    );
  }

  static double parseAsDouble(dynamic value, [double defaultValue = 0.0]) {
    if (value == null) return defaultValue;
    if (value is num) return value.toDouble();

    final str = value.toString().trim();
    if (str.isEmpty) return defaultValue;

    // Gestione formato europeo/italiano (es. "1.250,50" -> 1250.5)
    if (str.contains('.') && str.contains(',')) {
      final dotIdx = str.indexOf('.');
      final commaIdx = str.indexOf(',');
      if (commaIdx > dotIdx) {
        // Il punto è separatore delle migliaia, la virgola è decimale
        final cleaned = str.replaceAll('.', '').replaceAll(',', '.');
        return double.tryParse(cleaned) ?? defaultValue;
      } else {
        // Viceversa (formato anglosassone con virgola migliaia e punto decimale)
        final cleaned = str.replaceAll(',', '');
        return double.tryParse(cleaned) ?? defaultValue;
      }
    }

    // Se c'è solo la virgola, la trasformiamo in punto
    if (str.contains(',')) {
      return double.tryParse(str.replaceAll(',', '.')) ?? defaultValue;
    }

    return double.tryParse(str) ?? defaultValue;
  }

  static int parseAsInt(dynamic value, [int defaultValue = 0]) {
    if (value == null) return defaultValue;
    if (value is num) return value.toInt();
    final str = value.toString().trim();
    if (str.isEmpty) return defaultValue;
    return int.tryParse(str) ?? double.tryParse(str)?.toInt() ?? defaultValue;
  }

  static int? parseAsIntNullable(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    final str = value.toString().trim();
    if (str.isEmpty) return null;
    return int.tryParse(str) ?? double.tryParse(str)?.toInt();
  }

  static bool parseAsBool(dynamic value, [bool defaultValue = false]) {
    if (value == null) return defaultValue;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final str = value.toString().trim().toLowerCase();
    if (str == 'true' || str == '1') return true;
    if (str == 'false' || str == '0') return false;
    return defaultValue;
  }

  static Map<String, dynamic> safeExtractMap(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    return {};
  }

  static List<dynamic> safeExtractList(dynamic value) {
    if (value is List) {
      return value;
    }
    return [];
  }

  /// Restituisce [true] se il cantiere soddisfa tutti i requisiti per
  /// essere matematicamente frammentabile dal solutore (A1, A2, A3).
  bool canBeSplit(
    int maxTechnicians,
    double hMax,
    double overtimeLimit,
    List<TaskModel> allTasks,
    Map<DateTime, DayCapacityModifiers> modifiers,
  ) {
    // 1. Filtri Base Bloccanti
    if (!isFixed || (isTrasferta ?? false) || preemptionLock || startDateUserJ == null) {
      return false;
    }
    
    // 2. Filtro Durata
    final vector = calculateRequiredWorkforceVector(
      hMax: hMax,
      overtimeLimit: overtimeLimit,
    );
    if (vector.length <= 1) return false;
    
    final startDate = DateTime.tryParse(startDateUserJ!);
    if (startDate == null) return false;
    
    // 3. Check Saturazione nei giorni successivi
    DateTime currentDay = startDate;
    int dayCount = 0;
    
    while (dayCount < vector.length) {
      // Ignora i weekend
      if (currentDay.weekday != DateTime.saturday && currentDay.weekday != DateTime.sunday) {
        // Ignora il giorno stesso di inizio (saturazione lì è errore, non frammentazione)
        if (dayCount > 0) {
          final dailyModifier = modifiers[DateTime(currentDay.year, currentDay.month, currentDay.day)];
          
          if (dailyModifier != null && dailyModifier.chiusuraAziendale) {
             // La chiusura aziendale scarta il giorno e non aumenta dayCount,
             // andiamo avanti al prossimo giorno per allocare il blocco
             currentDay = currentDay.add(const Duration(days: 1));
             continue;
          }
          
          int maxCap = maxTechnicians;
          if (dailyModifier != null) {
            maxCap = (maxCap - dailyModifier.tecnicoIndisponibile).clamp(0, 999);
          }
          
          // Somma capacità fissa degli ALTRI cantieri a data fissa (isFixed == true) in questo stesso giorno
          int usedCap = 0;
          for (final otherTask in allTasks) {
            if (otherTask.id == id || !otherTask.isFixed || otherTask.startDateUserJ == null) continue;
            final otherStart = DateTime.tryParse(otherTask.startDateUserJ!);
            if (otherStart == null) continue;
            
            final otherVector = otherTask.calculateRequiredWorkforceVector(
              hMax: hMax, overtimeLimit: overtimeLimit);
            
            int diffDays = currentDay.difference(otherStart).inDays;
            if (diffDays >= 0) {
              // Trova a che indice del vettore corrisponde 'currentDay' per 'otherTask'
              int otherWorkingDayIndex = 0;
              DateTime tempDate = otherStart;
              while (tempDate.isBefore(currentDay)) {
                if (tempDate.weekday != DateTime.saturday && tempDate.weekday != DateTime.sunday) {
                  final tempMod = modifiers[DateTime(tempDate.year, tempDate.month, tempDate.day)];
                  if (tempMod == null || !tempMod.chiusuraAziendale) {
                    otherWorkingDayIndex++;
                  }
                }
                tempDate = tempDate.add(const Duration(days: 1));
              }
              if (otherWorkingDayIndex < otherVector.length) {
                usedCap += otherVector[otherWorkingDayIndex];
              }
            }
          }
          
          // Se la capacità residua in questo giorno non basta per coprire il requisito del task, si frammenta
          if ((maxCap - usedCap) < vector[dayCount]) {
            return true; // Saturazione trovata, consenso alla frammentazione!
          }
        }
        dayCount++;
      }
      currentDay = currentDay.add(const Duration(days: 1));
    }
    
    return false;
  }
}

enum CalendarTag {
  tecnicoIndisponibile,
  chiusuraAziendale,
  meccanico,
  demo,
  straordinario,
}

class OvertimeConfig {
  int numTecnici;
  bool mezzaGiornata;

  OvertimeConfig({this.numTecnici = 1, this.mezzaGiornata = false});

  Map<String, dynamic> toMap() {
    return {'num_tecnici': numTecnici, 'mezza_giornata': mezzaGiornata};
  }

  factory OvertimeConfig.fromMap(Map<String, dynamic> map) {
    return OvertimeConfig(
      numTecnici: TaskModel.parseAsInt(map['num_tecnici'], 1),
      mezzaGiornata: TaskModel.parseAsBool(map['mezza_giornata']),
    );
  }
}

class DayCapacityModifiers {
  int tecnicoIndisponibile;
  bool chiusuraAziendale;
  int meccanico;
  int demo;
  OvertimeConfig? straordinario;

  DayCapacityModifiers({
    this.tecnicoIndisponibile = 0,
    this.chiusuraAziendale = false,
    this.meccanico = 0,
    this.demo = 0,
    this.straordinario,
  });

  DayCapacityModifiers clone() {
    return DayCapacityModifiers(
      tecnicoIndisponibile: tecnicoIndisponibile,
      chiusuraAziendale: chiusuraAziendale,
      meccanico: meccanico,
      demo: demo,
      straordinario: straordinario != null
          ? OvertimeConfig(
              numTecnici: straordinario!.numTecnici,
              mezzaGiornata: straordinario!.mezzaGiornata,
            )
          : null,
    );
  }

  bool get isEmpty =>
      tecnicoIndisponibile == 0 &&
      !chiusuraAziendale &&
      meccanico == 0 &&
      demo == 0 &&
      straordinario == null;

  Map<String, dynamic> toMap(DateTime date) {
    final map = {
      'date': date.toIso8601String().split('T')[0],
      'tecnico_indisponibile': tecnicoIndisponibile,
      'chiusura_aziendale': chiusuraAziendale,
      'meccanico': meccanico,
      'demo': demo,
    };
    if (straordinario != null) {
      map['straordinario'] = straordinario!.toMap();
    }
    return map;
  }

  factory DayCapacityModifiers.fromMap(Map<String, dynamic> map) {
    return DayCapacityModifiers(
      tecnicoIndisponibile: TaskModel.parseAsInt(map['tecnico_indisponibile']),
      chiusuraAziendale: TaskModel.parseAsBool(map['chiusura_aziendale']),
      meccanico: TaskModel.parseAsInt(map['meccanico']),
      demo: TaskModel.parseAsInt(map['demo']),
      straordinario: map['straordinario'] != null
          ? OvertimeConfig.fromMap(
              TaskModel.safeExtractMap(map['straordinario']),
            )
          : null,
    );
  }
}

enum JobStatus { idle, queued, processing, completed, failed }

/// Rappresenta un singolo blocco nel programma ottimizzato.
class ScheduleEntry {
  final DateTime date;
  final String technicianId;
  final String taskId;
  final double hours;

  // KPI fields
  final int workingDaysNeeded;
  final int workingDaysPlanned;
  final bool isCompletedReal;
  final bool isCompletedSolver;
  final double progressReal;

  ScheduleEntry({
    required this.date,
    required this.technicianId,
    required this.taskId,
    required this.hours,
    this.workingDaysNeeded = 0,
    this.workingDaysPlanned = 0,
    this.isCompletedReal = false,
    this.isCompletedSolver = false,
    this.progressReal = 0.0,
  });

  factory ScheduleEntry.fromMap(Map<String, dynamic> json) {
    final entry = ScheduleEntry(
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime.now(),
      technicianId: json['technician_id']?.toString() ?? '',
      taskId: json['task_id']?.toString() ?? 'Unknown',
      hours: TaskModel.parseAsDouble(json['hours']),
      workingDaysNeeded: TaskModel.parseAsInt(json['working_days_needed']),
      workingDaysPlanned: TaskModel.parseAsInt(json['working_days_planned']),
      isCompletedReal: TaskModel.parseAsBool(json['is_completed_real']),
      isCompletedSolver: TaskModel.parseAsBool(json['is_completed_solver']),
      progressReal: TaskModel.parseAsDouble(json['progress_real']),
    );
    return entry;
  }

  Map<String, dynamic> toMap() {
    return {
      'date': date.toIso8601String().split('T')[0],
      'technician_id': technicianId,
      'task_id': taskId,
      'hours': hours,
'working_days_needed': workingDaysNeeded,
      'working_days_planned': workingDaysPlanned,
      'is_completed_real': isCompletedReal,
      'is_completed_solver': isCompletedSolver,
      'progress_real': progressReal,
    };
  }
}

class SolverParameterMetadata {
  final String key;
  final String name;
  final dynamic defaultValue;
  final dynamic min;
  final dynamic max;
  final String category;
  final String description;
  final dynamic warningMin;
  final dynamic warningMax;
  final double step;
  final bool visibleInUi;
  final bool deprecated;

  const SolverParameterMetadata({
    required this.key,
    required this.name,
    required this.defaultValue,
    required this.min,
    required this.max,
    required this.category,
    required this.description,
    this.warningMin,
    this.warningMax,
    this.step = 1.0,
    this.visibleInUi = true,
    this.deprecated = false,
  });

  bool isDefault(dynamic value) => value == defaultValue;
  bool isWarning(dynamic value) {
    if (value is num) {
      if (warningMin != null && value < warningMin!) return true;
      if (warningMax != null && value > warningMax!) return true;
    }
    return false;
  }
}

/// Registry dei metadati solver utilizzato dal client Flutter.
///
/// **Architettura SSOT:**
/// La fonte canonica di default, min, max, step e visible_in_ui è
/// `backend/models.py` → `SOLVER_SETTINGS_REGISTRY`.
///
/// La lista [parameters] qui sotto è un **fallback di bootstrap** usato
/// solo all'avvio offline o prima della prima sincronizzazione REST.
/// I valori vengono sovrascritti da [updateFromSolverRegistry] o
/// [updateFromMetadataList] alla prima connessione col backend.
///
/// Non modificare i valori di questa lista senza prima allineare il backend.
class SolverMetadataRegistry {
  /// Fallback di bootstrap: sovrascritto dal backend alla prima sync.
  /// Vedi doc di classe per il ruolo architetturale.
  static final List<SolverParameterMetadata> parameters = [

    SolverParameterMetadata(
      key: 'weight_multi_block_penalty',
      name: 'Penalità Frammentazione',
      defaultValue: -500000000,
      min: -2500000000,
      max: -50000000,
      step: 25000000,
      category: 'Logistica e Continuità',
      description:
          'Malus applicato quando un cantiere viene spezzato in blocchi non adiacenti per vincoli di capacità.',
    ),
    SolverParameterMetadata(
      key: 'weight_week_homogeneity_penalty',
      name: 'Bilanciamento Settimanale',
      defaultValue: -1000,
      min: -10000,
      max: 0,
      step: 500,
      category: 'Logistica e Continuità',
      description:
          'Evita sbalzi di carico: mantiene il lavoro costante tra una settimana e l\'altra.',
    ),
    SolverParameterMetadata(
      key: 'completion_bonus',
      name: 'Completamento Cantiere',
      defaultValue: 10000000,
      min: 5000000,
      max: 12000000,
      step: 500000,
      category: 'Obiettivi e Scadenze',
      description:
          'Importanza data al finire completamente un lavoro rispetto a lasciarlo parzialmente fatto.',
    ),
    SolverParameterMetadata(
      key: 'hourly_base',
      name: 'Saturazione Tecnici',
      defaultValue: 46000,
      min: 20000,
      max: 70000,
      step: 1000,
      category: 'Efficienza e Performance',
      description:
          'Incoraggia il sistema a sfruttare al massimo tutte le ore disponibili dei tecnici.',
    ),

    SolverParameterMetadata(
      key: 'weightperfectfitbonus',
      name: 'Evita Weekend',
      defaultValue: 5000,
      min: 0,
      max: 15000,
      step: 500,
      category: 'Logistica e Continuità',
      description:
          'Premia i cantieri che iniziano e finiscono durante la settimana.',
    ),
    SolverParameterMetadata(
      key: 'weight_delay_penalty',
      name: 'Priorità Scadenze',
      defaultValue: -5000,
      min: -20000,
      max: 0,
      step: 500,
      category: 'Obiettivi e Scadenze',
      description:
          'Quanto il sistema deve sforzarsi di rispettare la data di fine prevista.',
    ),

    // Motore
    SolverParameterMetadata(
      key: 'max_time_in_seconds',
      name: 'Time Limit (Secondi)',
      defaultValue: 180,
      min: 60,
      max: 900,
      step: 60,
      category: 'Motore',
      description:
          'Tempo massimo di calcolo concesso al solver per cercare la soluzione migliore.',
    ),
    SolverParameterMetadata(
      key: 'relative_gap_limit',
      name: 'Relative Gap Limit',
      defaultValue: 0.005,
      min: 0.0001,
      max: 0.01,
      step: 0.0005,
      category: 'Motore',
      description:
          'Distanza percentuale massima tollerata rispetto all\'ottimo matematico teorico.',
    ),
  ];

  static void updateFromSchema(Map<String, dynamic> schema) {
    try {
      final properties = schema['properties'];
      if (properties is! Map<String, dynamic>) {
        AppLogger.warn(
          'CONFIG',
          'Proprietà non trovate nello schema o non valide.',
        );
        return;
      }

      // Sincronizza la versione di configurazione dei pesi dal backend
      final settingsVersionSchema = properties['settings_version'];
      if (settingsVersionSchema is Map<String, dynamic>) {
        final versionValue = settingsVersionSchema['default'];
        if (versionValue is int) {
          SolverWeightsConfig.currentVersion = versionValue;
          AppLogger.info(
            'CONFIG',
            'Aggiornata la versione dei pesi correnti del backend a: $versionValue',
          );
        }
      }

      for (var i = 0; i < parameters.length; i++) {
        final p = parameters[i];
        final fieldSchema = properties[p.key];
        if (fieldSchema is Map<String, dynamic>) {
          final defaultValue = fieldSchema['default'] ?? p.defaultValue;
          final min = fieldSchema['minimum'] ?? p.min;
          final max = fieldSchema['maximum'] ?? p.max;
          final description = fieldSchema['description'] ?? p.description;
          final double stepVal = fieldSchema['step'] != null
              ? (fieldSchema['step'] as num).toDouble()
              : (fieldSchema['multipleOf'] != null
                  ? (fieldSchema['multipleOf'] as num).toDouble()
                  : p.step);

          parameters[i] = SolverParameterMetadata(
            key: p.key,
            name: p.name,
            defaultValue: defaultValue,
            min: min,
            max: max,
            category: p.category,
            description: description,
            warningMin: p.warningMin,
            warningMax: p.warningMax,
            step: stepVal,
          );
          AppLogger.trace(
            'CONFIG',
            'Parametro ${p.key} aggiornato: default=$defaultValue, min=$min, max=$max',
          );
        }
      }
      AppLogger.info(
        'CONFIG',
        'SolverMetadataRegistry aggiornato con successo dallo schema del backend.',
      );
    } catch (e, stack) {
      AppLogger.error(
        'CONFIG',
        'Errore durante l\'aggiornamento di SolverMetadataRegistry dallo schema: $e\n$stack',
      );
    }
  }

  static void updateFromSolverRegistry(Map<String, dynamic> registry) {
    try {
      final List<SolverParameterMetadata> newParams = [];
      registry.forEach((key, val) {
        if (val is Map<String, dynamic>) {
          final p = get(key);
          final defVal = val['default'];
          final minVal = val['min'];
          final maxVal = val['max'];
          final stepVal = (val['step'] as num?)?.toDouble() ?? p?.step ?? 1.0;
          final visible =
              val['visible_in_ui'] as bool? ?? p?.visibleInUi ?? true;
          final dep = val['deprecated'] as bool? ?? p?.deprecated ?? false;

          newParams.add(
            SolverParameterMetadata(
              key: key,
              name: val['label']?.toString() ?? p?.name ?? key,
              defaultValue: defVal ?? p?.defaultValue,
              min: minVal ?? p?.min,
              max: maxVal ?? p?.max,
              category: val['group']?.toString() ?? p?.category ?? 'General',
              description:
                  val['description']?.toString() ?? p?.description ?? '',
              warningMin: p?.warningMin,
              warningMax: p?.warningMax,
              step: stepVal,
              visibleInUi: visible,
              deprecated: dep,
            ),
          );
        }
      });
      if (newParams.isNotEmpty) {
        parameters.clear();
        parameters.addAll(newParams);
        AppLogger.info(
          'CONFIG',
          'SolverMetadataRegistry aggiornato con successo dal Solver Registry del backend.',
        );
      }
    } catch (e, stack) {
      AppLogger.error(
        'CONFIG',
        'Errore durante l\'aggiornamento di SolverMetadataRegistry dal registry: $e\n$stack',
      );
    }
  }

  static void updateFromMetadataList(List<Map<String, dynamic>> metadataList) {
    try {
      final List<SolverParameterMetadata> newParams = [];
      for (final item in metadataList) {
        final key = item['key']?.toString() ?? '';
        if (key.isEmpty) continue;
        final p = get(key);
        final defVal = item['default_value'] ?? item['default'] ?? p?.defaultValue;
        final minVal = item['min'] ?? p?.min;
        final maxVal = item['max'] ?? p?.max;
        final stepVal = (item['step'] as num?)?.toDouble() ?? p?.step ?? 1.0;
        final visible = (item['visible_in_ui'] as bool?) ?? p?.visibleInUi ?? true;
        final dep = (item['deprecated'] as bool?) ?? p?.deprecated ?? false;

        newParams.add(
          SolverParameterMetadata(
            key: key,
            name: item['label']?.toString() ?? item['name']?.toString() ?? p?.name ?? key,
            defaultValue: defVal,
            min: minVal,
            max: maxVal,
            category: item['group']?.toString() ?? item['category']?.toString() ?? p?.category ?? 'General',
            description: item['description']?.toString() ?? p?.description ?? '',
            warningMin: p?.warningMin,
            warningMax: p?.warningMax,
            step: stepVal,
            visibleInUi: visible,
            deprecated: dep,
          ),
        );
      }
      if (newParams.isNotEmpty) {
        parameters.clear();
        parameters.addAll(newParams);
        AppLogger.info(
          'CONFIG',
          'SolverMetadataRegistry aggiornato con successo dai metadati del backend (${newParams.length} parametri).',
        );
      }
    } catch (e, stack) {
      AppLogger.error(
        'CONFIG',
        'Errore durante l\'aggiornamento di SolverMetadataRegistry dai metadati: $e\n$stack',
      );
    }
  }

  static SolverParameterMetadata? get(String key) {
    try {
      return parameters.firstWhere((p) => p.key == key);
    } catch (_) {
      return null;
    }
  }
}

// ---------------------------------------------------------------------------
// Normalizzazione legacy (boundary di caricamento da disco)
// ---------------------------------------------------------------------------
//
// Queste funzioni sono un adattamento di compatibilità per valori salvati
// nelle SharedPreferences prima di un cambio di contratto backend.
// NON rappresentano una seconda fonte di verità.
//
// La validazione autoritativa avviene nel backend via Pydantic
// (vincoli `ge`, `le`, `multiple_of` su GlobalSettings).
//
// Flutter normalizza al caricamento solo per evitare errori HTTP 422
// quando l'utente riapre l'app con un profilo salvato pre-aggiornamento.
// ---------------------------------------------------------------------------

/// Quantizza [v] al multiplo di [step] più vicino (arrotondamento verso il
/// basso in caso di parità). Usata solo al boundary di caricamento legacy.
num _quantizeToStep(num v, num step) {
  if (step <= 0) return v;
  final double kFloat = (v / step).toDouble();
  final int kFloor = kFloat.floor();
  final int kCeil = kFloat.ceil();

  final num vLower = kFloor * step;
  final num vUpper = kCeil * step;

  final double distLower = (v - vLower).abs().toDouble();
  final double distUpper = (vUpper - v).abs().toDouble();

  const double eps = 1e-9;
  if ((distLower - distUpper).abs() < eps) {
    return vLower;
  } else if (distLower < distUpper) {
    return vLower;
  } else {
    return vUpper;
  }
}

/// Coersce il tipo numerico per allinearlo al tipo del default nel metadata.
dynamic _coerceToMetadataType(num v, dynamic defaultValue) {
  if (defaultValue is double) {
    final double doubleVal = v.toDouble();
    return double.parse(doubleVal.toStringAsFixed(6));
  } else if (defaultValue is int) {
    return v.round();
  }
  return v;
}

/// Normalizza un valore letto da disco: clamp + quantizzazione + coercizione tipo.
/// Applicata solo al boundary di caricamento (fromJson), mai in runtime.
dynamic _normalizeValue(dynamic val, SolverParameterMetadata meta) {
  if (val is! num || meta.min is! num || meta.max is! num) return val;
  final num min = meta.min as num;
  final num max = meta.max as num;
  final num step = meta.step;

  // 1. Clamp iniziale nel range [min, max]
  num v = val.clamp(min, max);

  // 2. Quantizzazione alla griglia k * step (multipli esatti di step)
  v = _quantizeToStep(v, step);

  // 3. Clamp finale dopo quantizzazione
  v = v.clamp(min, max);

  // 4. Conservazione tipo e pulizia precisione floating-point
  return _coerceToMetadataType(v, meta.defaultValue);
}

class SolverWeightsConfig {
  final Map<String, dynamic> _values;

  static int currentVersion = 8; // Sincronizzato dinamicamente con il backend

  SolverWeightsConfig({Map<String, dynamic>? values}) : _values = {} {
    // Carichiamo prima tutti i default definiti nel registro metadati
    for (final param in SolverMetadataRegistry.parameters) {
      _values[param.key] = param.defaultValue;
    }
    // Sovrascriviamo con i valori passati in input
    bool fallbackUsed = false;
    if (values != null) {
      values.forEach((key, val) {
        if (key == 'version' || key == 'settings_version') {
          _values[key] = val;
          return;
        }
        final meta = SolverMetadataRegistry.get(key);
        if (meta == null) {
          print("[SOLVER-TUNING-GUARDRAIL] missing_key=$key");
          fallbackUsed = true;
        } else if (meta.deprecated) {
          print("[SOLVER-TUNING-GUARDRAIL] deprecated_ignored=$key");
        } else {
          _values[key] = _normalizeValue(val, meta);
        }
      });
    }
    print("[SOLVER-TUNING-GUARDRAIL] fallback_used=$fallbackUsed");
    print(
      "[SOLVER-TUNING-GUARDRAIL] final_status=${fallbackUsed ? 'WARNING' : 'OK'}",
    );
    // Assicuriamo version e settings_version
    _values['version'] = _values['version'] ?? currentVersion;
    _values['settings_version'] = _values['settings_version'] ?? 1;
  }

  factory SolverWeightsConfig.defaultConfig() => SolverWeightsConfig();

  // Getter dinamico per qualsiasi chiave con fallback sui metadati
  dynamic getValue(String key) {
    if (_values.containsKey(key)) {
      return _values[key];
    }
    final meta = SolverMetadataRegistry.get(key);
    return meta?.defaultValue;
  }

  dynamic operator [](String key) => getValue(key);

  int get version => getValue('version') as int? ?? currentVersion;
  int get settingsVersion => getValue('settings_version') as int? ?? 1;

  // Getter tipizzati per i pesi attivi.
  //
  // I fallback inline (es. `?? -500000`) devono rispecchiare i default
  // definiti in backend/models.py → SOLVER_SETTINGS_REGISTRY.
  // Servono come safety net per l'avvio offline quando il registry
  // locale non è ancora stato popolato dal backend.

  int get weightMultiBlockPenalty =>
      (getValue('weight_multi_block_penalty') as num?)?.toInt() ?? -250000000;
  int get weightWeekHomogeneityPenalty =>
      (getValue('weight_week_homogeneity_penalty') as num?)?.toInt() ?? -50000;
  int get completionBonus =>
      (getValue('completion_bonus') as num?)?.toInt() ?? 500000000;
  int get hourlyBase => (getValue('hourly_base') as num?)?.toInt() ?? 50000;

  // Nota: la chiave 'weightperfectfitbonus' non segue la convenzione snake_case
  // per compatibilità storica col backend. Non rinominare.
  int get weightPerfectFitBonus =>
      (getValue('weightperfectfitbonus') as num?)?.toInt() ?? 1000000;
  int get weightDelayPenalty =>
      (getValue('weight_delay_penalty') as num?)?.toInt() ?? -10000000;


  int get maxTimeInSeconds =>
      (getValue('max_time_in_seconds') as num?)?.toInt() ?? 180;
  double get relativeGapLimit =>
      (getValue('relative_gap_limit') as num?)?.toDouble() ?? 0.005;

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(_values);

  SolverWeightsConfig copyWith({Map<String, dynamic>? newValues}) {
    final merged = Map<String, dynamic>.from(_values);
    if (newValues != null) {
      merged.addAll(newValues);
    }
    return SolverWeightsConfig(values: merged);
  }

  factory SolverWeightsConfig.fromJson(Map<String, dynamic> json) {
    return SolverWeightsConfig(values: json);
  }
}
