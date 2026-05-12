
/// Rappresenta un cantiere/task caricato dall'utente.
class TaskModel {
  final String id;
  final double wJ; // Minuti totali (dal file Excel)
  final String? dueDate;
  final int priorita;
  final bool isFixed;
  final int? nMaxLocalJ;
  final String? startDateUserJ;
  final String? deadlineJ;
  final String? idCommessa;
  final String? idLavorazione;
  final int nTecnici;
  final DateTime? preferredStartDate;
  final double travelTime; // Ore di spostamento
  final bool preemptionLock;
  final int? maxDeviationJ;
  final bool isManualModification;
  final double? penaltyDelay;
  final double? penaltySplit;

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
    this.preferredStartDate,
    this.travelTime = 0.0,
    this.preemptionLock = false,
    this.maxDeviationJ,
    this.isManualModification = false,
    this.penaltyDelay,
    this.penaltySplit,
  });

  factory TaskModel.fromMap(Map<String, dynamic> map) {
    return TaskModel(
      id: map['ID_Task']?.toString() ?? 'Unknown',
      wJ: _parseAsDouble(map['W_j']),
      dueDate: map['Due_Date']?.toString(),
      priorita: map['Priorita'] ?? map['Local_Priority_Boost']?.toInt() ?? 5,
      isFixed: map['IsFixed'] ?? false,
      nMaxLocalJ: map['N_max_local_j'] as int?,
      startDateUserJ: map['StartDate_User_j']?.toString(),
      deadlineJ: map['Deadline_j']?.toString(),
      idCommessa: map['ID_Commessa']?.toString(),
      idLavorazione: map['ID_Lavorazione']?.toString(),
      nTecnici: map['N_Tecnici'] ?? 1,
      preferredStartDate: map['preferredStartDate'] != null ? DateTime.tryParse(map['preferredStartDate'].toString()) : null,
      travelTime: _parseAsDouble(map['Travel_Time'] ?? 0.0),
      preemptionLock: map['Preemption_Lock'] ?? false,
      maxDeviationJ: map['Max_Deviation_j'] as int?,
      penaltyDelay: _parseAsDouble(map['Penalty_Delay'] ?? 2.0),
      penaltySplit: _parseAsDouble(map['Penalty_Split'] ?? 5.0),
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
      'preferredStartDate': preferredStartDate?.toIso8601String().split('T')[0],
      'Travel_Time': travelTime,
      'Preemption_Lock': preemptionLock,
      'Max_Deviation_j': maxDeviationJ,
      'Penalty_Delay': penaltyDelay,
      'Penalty_Split': penaltySplit,
    };
  }

  Map<String, dynamic> toJson() {
    return {
      'ID_Task': id,
      'W_j': hours,
      'Due_Date': dueDate,
      'Priorita': priorita,
      'IsFixed': isFixed,
      'N_max_local_j': nMaxLocalJ,
      'StartDateUserj': startDateUserJ,
      'Deadline_j': deadlineJ,
      'ID_Commessa': idCommessa,
      'ID_Lavorazione': idLavorazione,
      'N_Tecnici': nTecnici,
      'preferredStartDate': preferredStartDate?.toIso8601String().split('T')[0],
      'Travel_Time': travelTime,
      'Preemption_Lock': preemptionLock,
      'Max_Deviation_j': maxDeviationJ,
      'Penalty_Delay': penaltyDelay,
      'Penalty_Split': penaltySplit,
    };
  }

  /// Converte i minuti (wJ) in ore per l'algoritmo e i KPI
  double get hours => wJ / 60.0;
  double get oreTot => hours;

  TaskModel copyWith({
    String? id,
    double? wJ,
    String? dueDate,
    int? priorita,
    bool? isFixed,
    int? nMaxLocalJ,
    String? startDateUserJ,
    String? deadlineJ,
    String? idCommessa,
    String? idLavorazione,
    int? nTecnici,
    DateTime? preferredStartDate,
    double? travelTime,
    bool? preemptionLock,
    int? maxDeviationJ,
    bool? isManualModification,
    double? penaltyDelay,
    double? penaltySplit,
  }) {
    return TaskModel(
      id: id ?? this.id,
      wJ: wJ ?? this.wJ,
      dueDate: dueDate ?? this.dueDate,
      priorita: priorita ?? this.priorita,
      isFixed: isFixed ?? this.isFixed,
      nMaxLocalJ: nMaxLocalJ ?? this.nMaxLocalJ,
      startDateUserJ: startDateUserJ ?? this.startDateUserJ,
      deadlineJ: deadlineJ ?? this.deadlineJ,
      idCommessa: idCommessa ?? this.idCommessa,
      idLavorazione: idLavorazione ?? this.idLavorazione,
      nTecnici: nTecnici ?? this.nTecnici,
      preferredStartDate: preferredStartDate ?? this.preferredStartDate,
      travelTime: travelTime ?? this.travelTime,
      preemptionLock: preemptionLock ?? this.preemptionLock,
      maxDeviationJ: maxDeviationJ ?? this.maxDeviationJ,
      isManualModification: isManualModification ?? this.isManualModification,
      penaltyDelay: penaltyDelay ?? this.penaltyDelay,
      penaltySplit: penaltySplit ?? this.penaltySplit,
    );
  }

  static double _parseAsDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().replaceAll(',', '.')) ?? 0.0;
  }
}

enum CalendarTag { tecnicoIndisponibile, chiusuraAziendale, meccanico, demo, straordinario }

class OvertimeConfig {
  int numTecnici;
  bool mezzaGiornata;

  OvertimeConfig({
    this.numTecnici = 1,
    this.mezzaGiornata = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'num_tecnici': numTecnici,
      'mezza_giornata': mezzaGiornata,
    };
  }

  factory OvertimeConfig.fromMap(Map<String, dynamic> map) {
    return OvertimeConfig(
      numTecnici: map['num_tecnici'] ?? 1,
      mezzaGiornata: map['mezza_giornata'] ?? false,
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
      tecnicoIndisponibile: map['tecnico_indisponibile'] ?? 0,
      chiusuraAziendale: map['chiusura_aziendale'] ?? false,
      meccanico: map['meccanico'] ?? 0,
      demo: map['demo'] ?? 0,
      straordinario: map['straordinario'] != null ? OvertimeConfig.fromMap(map['straordinario']) : null,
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

  ScheduleEntry({
    required this.date,
    required this.technicianId,
    required this.taskId,
    required this.hours,
  });

  factory ScheduleEntry.fromMap(Map<String, dynamic> map) {
    return ScheduleEntry(
      date: DateTime.parse(map['date']),
      technicianId: map['technician_id'].toString(),
      taskId: map['task_id']?.toString() ?? 'Unknown',
      hours: (map['hours'] as num).toDouble(),
    );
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

class SolverMetadataRegistry {
  static const List<SolverParameterMetadata> parameters = [
    // Business / Completion
    SolverParameterMetadata(
      key: 'weight_completion_bonus',
      name: 'Bonus Completamento Task',
      defaultValue: 2000000,
      min: 0,
      max: 10000000,
      category: 'Completamento',
      description: 'Premio per ogni task completato al 100%.',
      warningMin: 100000,
    ),
    // Stuck / SNF
    SolverParameterMetadata(
      key: 'weight_stuck_penalty',
      name: 'Penalità Task Incompleto (Stuck)',
      defaultValue: -3000000,
      min: -10000000,
      max: 0,
      category: 'Stuck/SNF',
      description: 'Massima penalità per task iniziati ma non finiti.',
      warningMax: -100000,
    ),
    // Continuity / Fragmentation
    SolverParameterMetadata(
      key: 'weight_fragmentation_penalty',
      name: 'Penalità Frammentazione',
      defaultValue: -1500,
      min: -50000,
      max: 0,
      category: 'Continuità',
      description: 'Malus per ogni giorno extra su cui viene spalmato un task.',
      warningMax: -100,
    ),
    SolverParameterMetadata(
      key: 'weight_span_penalty',
      name: 'Penalità Span Temporale',
      defaultValue: -500,
      min: -50000,
      max: 0,
      category: 'Continuità',
      description: 'Malus per ogni giorno di distanza tra l\'inizio e la fine di un task.',
    ),
    SolverParameterMetadata(
      key: 'weight_continuity_bonus',
      name: 'Bonus Consecutività',
      defaultValue: 1500,
      min: 0,
      max: 50000,
      category: 'Continuità',
      description: 'Premio per ogni giorno di lavoro consecutivo.',
      warningMin: 100,
    ),
    // Stability
    SolverParameterMetadata(
      key: 'weight_tech_stability_bonus',
      name: 'Bonus Stabilità Tecnico',
      defaultValue: 2000,
      min: 0,
      max: 50000,
      category: 'Stabilità',
      description: 'Premio se lo stesso tecnico prosegue sullo stesso task.',
      warningMin: 100,
    ),
    // Deadlines / Early Finish
    SolverParameterMetadata(
      key: 'weight_early_finish_factor',
      name: 'Fattore Chiusura Anticipata',
      defaultValue: 50,
      min: 0,
      max: 100,
      category: 'Scadenze',
      description: 'Premio proporzionale ai giorni di anticipo rispetto alla scadenza.',
    ),
    SolverParameterMetadata(
      key: 'weight_delay_penalty',
      name: 'Penalità Ritardo',
      defaultValue: 2000,
      min: 0,
      max: 50000,
      category: 'Scadenze',
      description: 'Malus per ogni ora di lavoro oltre la scadenza prevista.',
    ),
    SolverParameterMetadata(
      key: 'weight_priority_boost_factor',
      name: 'Moltiplicatore Priorità',
      defaultValue: 50,
      min: 0,
      max: 1000,
      category: 'Scadenze',
      description: 'Aumenta il peso delle ore lavorate sui task con priorità locale alta.',
    ),
    // Parallelism / Saturation
    SolverParameterMetadata(
      key: 'weight_parallelism_bonus',
      name: 'Bonus Parallelismo',
      defaultValue: 150,
      min: 0,
      max: 5000,
      category: 'Parallelismo',
      description: 'Incentiva l\'uso di più tecnici sullo stesso task per chiuderlo prima.',
    ),
    SolverParameterMetadata(
      key: 'weight_hourly_base',
      name: 'Pressione Oraria Base',
      defaultValue: 500,
      min: 0,
      max: 1000,
      category: 'Parallelismo',
      description: 'Spinta minima per saturare le ore disponibili dei tecnici.',
    ),
    // Logistics
    SolverParameterMetadata(
      key: 'weight_travel_malus',
      name: 'Malus Viaggio',
      defaultValue: -20,
      min: -1000,
      max: 0,
      category: 'Logistica',
      description: 'Penalità proporzionale al tempo di spostamento.',
      warningMin: -500,
    ),
    SolverParameterMetadata(
      key: 'weight_concentration_penalty',
      name: 'Penalità Concentrazione Tecnici',
      defaultValue: 0,
      min: -50000,
      max: 0,
      category: 'Logistica',
      description: 'Malus se troppi tecnici lavorano contemporaneamente sullo stesso task.',
    ),
    SolverParameterMetadata(
      key: 'weight_underfill_penalty',
      name: 'Penalità Inattività (Underfill)',
      defaultValue: -1000,
      min: -5000,
      max: 0,
      category: 'Logistica',
      description: 'Malus per ore vuote nel turno di un tecnico attivo.',
      warningMin: -1000,
    ),
    // Thresholds
    SolverParameterMetadata(
      key: 'threshold_small_task_limit',
      name: 'Limite Task Piccolo',
      defaultValue: 48.0,
      min: 8.0,
      max: 200.0,
      category: 'Soglie',
      description: 'Sotto queste ore, il solver forza la consecutività.',
      warningMin: 24.0,
      warningMax: 120.0,
    ),
    SolverParameterMetadata(
      key: 'threshold_medium_task_limit',
      name: 'Limite Task Medio',
      defaultValue: 60.0,
      min: 8.0,
      max: 300.0,
      category: 'Soglie',
      description: 'Sotto queste ore, scatta la penalità SNF.',
      warningMin: 48.0,
    ),
    SolverParameterMetadata(
      key: 'threshold_completion_threshold',
      name: 'Soglia Avanzamento Stuck',
      defaultValue: 0.7,
      min: 0.1,
      max: 0.95,
      category: 'Soglie',
      description: 'Percentuale sopra la quale un task è considerato avviato.',
      warningMin: 0.3,
      warningMax: 0.9,
    ),
    SolverParameterMetadata(
      key: 'split_threshold',
      name: 'Soglia Split Task Grandi',
      defaultValue: 120.0,
      min: 40.0,
      max: 500.0,
      category: 'Soglie',
      description: 'Task superiori a questa soglia possono essere divisi in due per facilitare la pianificazione.',
    ),
    // Motore
    SolverParameterMetadata(
      key: 'max_time_in_seconds',
      name: 'Time Limit (Secondi)',
      defaultValue: 30,
      min: 5,
      max: 300,
      category: 'Motore',
      description: 'Tempo massimo di calcolo del solver.',
    ),
    SolverParameterMetadata(
      key: 'relative_gap_limit',
      name: 'Relative Gap Limit',
      defaultValue: 0.05,
      min: 0.01,
      max: 0.2,
      category: 'Motore',
      description: 'Soglia di arresto basata sulla vicinanza all\'ottimo teorico.',
    ),
  ];

  static SolverParameterMetadata? get(String key) {
    try {
      return parameters.firstWhere((p) => p.key == key);
    } catch (_) {
      return null;
    }
  }
}

class SolverWeightsConfig {
  final int version;
  final int settingsVersion;
  // Pesi
  final int weightCompletionBonus;
  final int weightStuckPenalty;
  final int weightSpanPenalty;
  final int weightTechStabilityBonus;
  final int weightContinuityBonus;
  final int weightFragmentationPenalty;
  final int weightUnderfillPenalty;
  final int weightConcentrationPenalty;
  final int weightHourlyBase;
  final int weightEarlyFinishFactor;
  final int weightPriorityBoostFactor;
  final int weightDelayPenalty;
  final int weightParallelismBonus;
  final int weightTravelMalus;

  // Soglie
  final double thresholdSmallTaskLimit;
  final double thresholdMediumTaskLimit;
  final double thresholdCompletionThreshold;
  final double splitThreshold;

  // Motore
  final int maxTimeInSeconds;
  final double relativeGapLimit;

  static const int currentVersion = 6; // Incrementata versione per sincronizzazione

  SolverWeightsConfig({
    required this.version,
    this.settingsVersion = 1,
    this.weightCompletionBonus = 2000000,
    this.weightStuckPenalty = -3000000,
    this.weightSpanPenalty = -500,
    this.weightTechStabilityBonus = 2000,
    this.weightContinuityBonus = 1500,
    this.weightFragmentationPenalty = -1500,
    this.weightUnderfillPenalty = -1000,
    this.weightConcentrationPenalty = 0,
    this.weightHourlyBase = 500,
    this.weightEarlyFinishFactor = 50,
    this.weightPriorityBoostFactor = 50,
    this.weightDelayPenalty = 2000,
    this.weightParallelismBonus = 150,
    this.weightTravelMalus = -20,
    this.thresholdSmallTaskLimit = 48.0,
    this.thresholdMediumTaskLimit = 60.0,
    this.thresholdCompletionThreshold = 0.7,
    this.splitThreshold = 120.0,
    this.maxTimeInSeconds = 30,
    this.relativeGapLimit = 0.05,
  });

  factory SolverWeightsConfig.defaultConfig() => SolverWeightsConfig(version: currentVersion);

  Map<String, dynamic> toJson() => {
    'version': version,
    'settings_version': settingsVersion,
    'weight_completion_bonus': weightCompletionBonus,
    'weight_stuck_penalty': weightStuckPenalty,
    'weight_span_penalty': weightSpanPenalty,
    'weight_tech_stability_bonus': weightTechStabilityBonus,
    'weight_continuity_bonus': weightContinuityBonus,
    'weight_fragmentation_penalty': weightFragmentationPenalty,
    'weight_underfill_penalty': weightUnderfillPenalty,
    'weight_concentration_penalty': weightConcentrationPenalty,
    'weight_hourly_base': weightHourlyBase,
    'weight_early_finish_factor': weightEarlyFinishFactor,
    'weight_priority_boost_factor': weightPriorityBoostFactor,
    'weight_delay_penalty': weightDelayPenalty,
    'weight_parallelism_bonus': weightParallelismBonus,
    'weight_travel_malus': weightTravelMalus,
    'threshold_small_task_limit': thresholdSmallTaskLimit,
    'threshold_medium_task_limit': thresholdMediumTaskLimit,
    'threshold_completion_threshold': thresholdCompletionThreshold,
    'split_threshold': splitThreshold,
    'max_time_in_seconds': maxTimeInSeconds,
    'relative_gap_limit': relativeGapLimit,
  };

  factory SolverWeightsConfig.fromJson(Map<String, dynamic> json) {
    return SolverWeightsConfig(
      version: json['version'] as int? ?? currentVersion,
      settingsVersion: json['settings_version'] as int? ?? 1,
      weightCompletionBonus: (json['weight_completion_bonus'] as num?)?.toInt() ?? 2000000,
      weightStuckPenalty: (json['weight_stuck_penalty'] as num?)?.toInt() ?? -3000000,
      weightSpanPenalty: (json['weight_span_penalty'] as num?)?.toInt() ?? -500,
      weightTechStabilityBonus: (json['weight_tech_stability_bonus'] as num?)?.toInt() ?? 2000,
      weightContinuityBonus: (json['weight_continuity_bonus'] as num?)?.toInt() ?? 1500,
      weightFragmentationPenalty: (json['weight_fragmentation_penalty'] as num?)?.toInt() ?? -1500,
      weightUnderfillPenalty: (json['weight_underfill_penalty'] as num?)?.toInt() ?? -1000,
      weightConcentrationPenalty: (json['weight_concentration_penalty'] as num?)?.toInt() ?? 0,
      weightHourlyBase: (json['weight_hourly_base'] as num?)?.toInt() ?? 500,
      weightEarlyFinishFactor: (json['weight_early_finish_factor'] as num?)?.toInt() ?? 50,
      weightPriorityBoostFactor: (json['weight_priority_boost_factor'] as num?)?.toInt() ?? 50,
      weightDelayPenalty: (json['weight_delay_penalty'] as num?)?.toInt() ?? 2000,
      weightParallelismBonus: (json['weight_parallelism_bonus'] as num?)?.toInt() ?? 150,
      weightTravelMalus: (json['weight_travel_malus'] as num?)?.toInt() ?? -20,
      thresholdSmallTaskLimit: (json['threshold_small_task_limit'] as num?)?.toDouble() ?? 48.0,
      thresholdMediumTaskLimit: (json['threshold_medium_task_limit'] as num?)?.toDouble() ?? 60.0,
      thresholdCompletionThreshold: (json['threshold_completion_threshold'] as num?)?.toDouble() ?? 0.7,
      splitThreshold: (json['split_threshold'] as num?)?.toDouble() ?? 120.0,
      maxTimeInSeconds: (json['max_time_in_seconds'] as num?)?.toInt() ?? 30,
      relativeGapLimit: (json['relative_gap_limit'] as num?)?.toDouble() ?? 0.05,
    );
  }
}

/// Rappresenta un'azione di drop validata e pronta per l'elaborazione.
class PendingDropAction {
  final String taskId;
  final DateTime fromDate;
  final DateTime targetDate;

  PendingDropAction({
    required this.taskId,
    required this.fromDate,
    required this.targetDate,
  });

  @override
  String toString() => 'PendingDropAction(taskId: $taskId, fromDate: $fromDate, targetDate: $targetDate)';
}
