// ignore_for_file: avoid_print

import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/settings_service.dart';
import '../services/api_service.dart';
import '../models/planner_models.dart';
import '../core/app_logger.dart';
import '../core/event_bus.dart';

class AppConfigState extends ChangeNotifier {
  final SettingsService _settingsService;

  double _hMax = 6.0;
  int _nMax = 4;
  int _vansCount = 4;
  DateTime? _timeFence;
  DateTime _referenceMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    1,
  );
  bool _isSidebarCollapsed = false;
  bool _isSidebarAnimating = false;
  double _overtimeLimit = 1.0;

  // Solver Weights & Thresholds (Single Source of Truth)
  late SolverWeightsConfig _weightsConfig;

  AppConfigState({required SettingsService settingsService})
    : _settingsService = settingsService {
    _weightsConfig = SolverWeightsConfig.defaultConfig();
    _loadSettings();
    AppLogger.info('CONFIG', 'APP_CONFIG_SOLVER_V2_OK');
    fetchSolverSettingsRegistry();
    fetchSolverSettingsMetadata();
  }

  List<Map<String, dynamic>>? _cachedSolverMetadata;
  bool _isMetadataLoading = false;

  List<Map<String, dynamic>>? get cachedSolverMetadata => _cachedSolverMetadata;

  Future<void> fetchSolverSettingsMetadata({bool forceRefresh = false}) async {
    if (_cachedSolverMetadata != null && !forceRefresh) {
      AppLogger.trace('CONFIG', '[SOLVER-METADATA-CACHE] Utilizzati metadati in cache (${_cachedSolverMetadata!.length} elementi)');
      return;
    }
    if (_isMetadataLoading) return;
    _isMetadataLoading = true;

    final apiService = ApiService();
    final result = await apiService.getSolverSettingsMetadata();
    _isMetadataLoading = false;

    result.fold(
      onSuccess: (metadataList) {
        _cachedSolverMetadata = metadataList;
        SolverMetadataRegistry.updateFromMetadataList(metadataList);
        _weightsConfig = SolverWeightsConfig.fromJson(_weightsConfig.toJson());

        print("[SOLVER-METADATA-FETCH] loaded=true count=${metadataList.length} source=backend status=OK");
        notifyListeners();
      },
      onError: (failure) {
        print("[SOLVER-METADATA-FETCH] loaded=false error=\"${failure.message}\" status=WARNING");
        AppLogger.warn(
          'CONFIG',
          'Impossibile caricare i metadati dal backend: ${failure.message}',
        );
      },
    );
  }

  Future<void> fetchSolverSettingsRegistry() async {
    final apiService = ApiService();
    final result = await apiService.getSolverSettingsRegistry();
    result.fold(
      onSuccess: (registry) {
        SolverMetadataRegistry.updateFromSolverRegistry(registry);
        // Refresh weights config with the new defaults from registry
        _weightsConfig = SolverWeightsConfig.fromJson(_weightsConfig.toJson());

        final keysCount = registry.keys.length;
        print("[SOLVER-SCHEMA-FETCH] loaded=true keys=$keysCount");
        print("[SOLVER-SCHEMA-FETCH] source=backend");
        print("[SOLVER-SCHEMA-FETCH] final_status=OK");

        notifyListeners();
      },
      onError: (failure) {
        print("[SOLVER-SCHEMA-FETCH] loaded=false keys=0");
        print("[SOLVER-SCHEMA-FETCH] source=backend");
        print("[SOLVER-SCHEMA-FETCH] final_status=WARNING");

        AppLogger.warn(
          'CONFIG',
          'Impossibile caricare il registry dal backend: ${failure.message}',
        );
      },
    );
  }

  // Getters
  int get nMax => _nMax;
  int get vansCount => _vansCount;
  double get hMax => _hMax;
  int get maxTimeInSeconds => _weightsConfig.maxTimeInSeconds == 30
      ? 90
      : _weightsConfig.maxTimeInSeconds;
  double get relativeGapLimit => _weightsConfig.relativeGapLimit;
  DateTime get referenceMonth => _referenceMonth;
  DateTime? get timeFence => _timeFence;
  bool get isSidebarCollapsed => _isSidebarCollapsed;
  bool get isSidebarAnimating => _isSidebarAnimating;
  SolverWeightsConfig get weightsConfig => _weightsConfig;
  double get overtimeLimit => _overtimeLimit;

  // Weights & Thresholds Getters (Solo attivi coerenti col nuovo modello V2)
  int get wMultiBlock => _weightsConfig.weightMultiBlockPenalty;
  int get wWeekHomogeneity => _weightsConfig.weightWeekHomogeneityPenalty;
  int get wPerfectFit => _weightsConfig.weightPerfectFitBonus;

  void setOvertimeLimit(double value) {
    _overtimeLimit = value;
    _settingsService.setOvertimeLimit(value);
    notifyListeners();
  }

  void toggleSidebar() {
    _isSidebarCollapsed = !_isSidebarCollapsed;
    _isSidebarAnimating = true;
    notifyListeners();

    // 180ms consente di iniziare il rendering del Gantt prima della fine completa della transizione (250ms),
    // riducendo sensibilmente i tempi percepiti di attesa a schermo.
    Future.delayed(const Duration(milliseconds: 250), () {
      _isSidebarAnimating = false;
      notifyListeners();
    });
  }

  void _loadSettings() {
    _hMax = _settingsService.getHMax() ?? _hMax;
    _nMax = _settingsService.getNMax() ?? _nMax;
    _vansCount = _settingsService.getVansCount() ?? _vansCount;
    _overtimeLimit = _settingsService.getOvertimeLimit() ?? _overtimeLimit;

    _loadWeights();
    AppLogger.info(
      'CONFIG',
      "[CONFIG] weight_multi_block_penalty = $wMultiBlock",
    );
    AppLogger.info(
      'CONFIG',
      "[CONFIG] weight_week_homogeneity_penalty = $wWeekHomogeneity",
    );
    notifyListeners();
  }

  void _loadWeights() {
    final jsonStr = _settingsService.getWeightsConfig();
    if (jsonStr != null) {
      try {
        final Map<String, dynamic> decoded = jsonDecode(jsonStr);
        final Map<String, dynamic> cleanDecoded = _cleanAndMigrateLegacyWeights(
          decoded,
        );

        final loadedConfig = SolverWeightsConfig.fromJson(cleanDecoded);

        if (loadedConfig.version < SolverWeightsConfig.currentVersion) {
          AppLogger.warn(
            'CONFIG',
            "Versione obsoleta (${loadedConfig.version} < ${SolverWeightsConfig.currentVersion}), reset a default...",
          );
          _weightsConfig = SolverWeightsConfig.defaultConfig();
          _saveWeightsToConfig();
        } else {
          _weightsConfig = loadedConfig;
          AppLogger.info(
            'CONFIG',
            "Pesi caricati con successo (Versione: ${_weightsConfig.version}).",
          );
        }
      } catch (e) {
        AppLogger.error(
          'CONFIG',
          "Errore nel caricamento dei pesi (fallback a default): $e",
        );
        _weightsConfig = SolverWeightsConfig.defaultConfig();
      }
    } else {
      AppLogger.info(
        'CONFIG',
        "Nessuna configurazione pesi trovata su disco, uso i default.",
      );
      _weightsConfig = SolverWeightsConfig.defaultConfig();
    }
  }

  void _saveWeightsToConfig() {
    final Map<String, dynamic> cleanWeights = _weightsConfig.toJson();
    _sanitizeAndAssertNoLegacyWeights(cleanWeights);
    final json = jsonEncode(cleanWeights);
    AppLogger.info('CONFIG', "Salvataggio pesi su disco: $json");
    _settingsService.setWeightsConfig(json);
  }

  void setHMax(double value) {
    _hMax = value;
    _settingsService.setHMax(value);
    notifyListeners();
  }

  void setNMax(int value) {
    _nMax = value;
    _settingsService.setNMax(value);
    notifyListeners();
  }

  void setVansCount(int value) {
    _vansCount = value.clamp(1, 20);
    _settingsService.setVansCount(_vansCount);
    notifyListeners();
  }

  void setTimeFence(DateTime? fence) {
    _timeFence = fence;
    notifyListeners();
  }

  void setTimeFenceFromDays(int days) {
    final now = DateTime.now();
    _timeFence = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(Duration(days: days));
    notifyListeners();
  }

  void setReferenceMonth(DateTime month) {
    _referenceMonth = DateTime(month.year, month.month, 1);
    notifyListeners();
  }

  void updateWeights(SolverWeightsConfig newConfig) {
    AppLogger.info(
      'CONFIG',
      "Ricevuto updateWeights. Nuovi pesi: ${newConfig.toJson()}",
    );
    final cleanJson = _cleanAndMigrateLegacyWeights(newConfig.toJson());
    _weightsConfig = SolverWeightsConfig.fromJson(cleanJson);
    _saveWeightsToConfig();

    // VERIFICA POST-SALVATAGGIO
    final currentJson = _weightsConfig.toJson();
    final expectedJson = newConfig.toJson();
    bool isMatch = true;
    expectedJson.forEach((key, value) {
      // Ignora la discrepanza per le chiavi legacy che sono state rimosse/migrate intenzionalmente
      final List<String> legacyKeys = [
        'weight_tech_stability_bonus',
        'weighttechstabilitybonus',
        'weight_parallelism_bonus',
        'weightparallelismbonus',
        'weight_continuity_bonus',
        'weightcontinuitybonus',
        'threshold_medium_task_limit',
        'thresholdmediumtasklimit',
        'split_threshold',
        'splitthreshold',
      ];
      if (legacyKeys.contains(key)) return;

      if (currentJson[key] != value) {
        AppLogger.warn(
          'CONFIG',
          "[VERIFICA PERSISTENZA] MISMATCH rilevato per $key: atteso $value, trovato ${currentJson[key]}",
        );
        isMatch = false;
      }
    });
    if (isMatch) {
      AppLogger.info(
        'CONFIG',
        "[VERIFICA PERSISTENZA] Modello centrale aggiornato correttamente.",
      );
    }

    notifyListeners();
  }

  void resetToDefault() {
    _weightsConfig = SolverWeightsConfig.defaultConfig();
    _saveWeightsToConfig();
    notifyListeners();
  }

  void updateTuningParameter(String key, dynamic value) {
    AppLogger.info(
      'CONFIG',
      "updateTuningParameter (delegato a weights): $key = $value",
    );
    updateSolverWeight(key, value);
  }

  void updateSolverWeight(String key, dynamic value) {
    // Validazione basata sui metadati
    final meta = SolverMetadataRegistry.get(key);
    if (meta != null) {
      if (value is num) {
        // Clamp del valore tra min e max per sicurezza hard
        value = value.clamp(meta.min, meta.max);
      }
    }

    // Creiamo una copia aggiornata della configurazione
    Map<String, dynamic> json = _weightsConfig.toJson();
    json[key] = value;
    _weightsConfig = SolverWeightsConfig.fromJson(json);
    _saveWeightsToConfig();
    notifyListeners();
  }

  // Helpers per la UI
  bool get isConfigCustom {
    try {
      for (var meta in SolverMetadataRegistry.parameters) {
        if (isModified(meta.key)) return true;
      }
    } catch (e) {
      AppLogger.error('CONFIG', "Errore nel calcolo isConfigCustom: $e");
    }
    return false;
  }

  bool isModified(String key) {
    final meta = SolverMetadataRegistry.get(key);
    if (meta == null) return false;

    final currentValues = _weightsConfig.toJson();
    return !meta.isDefault(currentValues[key]);
  }

  bool isWarning(String key) {
    final meta = SolverMetadataRegistry.get(key);
    if (meta == null) return false;

    final currentValues = _weightsConfig.toJson();
    return meta.isWarning(currentValues[key]);
  }

  // Export / Import
  String exportSettings() {
    final Map<String, dynamic> cleanWeights = _weightsConfig.toJson();
    _sanitizeAndAssertNoLegacyWeights(cleanWeights);

    final Map<String, dynamic> fullConfig = {
      'type': 'AcPlanner_Solver_Settings',
      'exported_at': DateTime.now().toIso8601String(),
      'global': {
        'h_max': _hMax,
        'n_max': _nMax,
        'vans': _vansCount,
        'max_time': _weightsConfig.maxTimeInSeconds,
        'gap': _weightsConfig.relativeGapLimit,
      },
      'weights': cleanWeights,
    };
    return const JsonEncoder.withIndent('  ').convert(fullConfig);
  }

  bool importSettings(String jsonStr) {
    try {
      final Map<String, dynamic> data = jsonDecode(jsonStr);
      if (data['type'] != 'AcPlanner_Solver_Settings') return false;

      if (data['global'] != null) {
        final g = data['global'];
        _hMax = (g['h_max'] as num?)?.toDouble() ?? _hMax;
        _nMax = (g['n_max'] as num?)?.toInt() ?? _nMax;
        _vansCount = (g['vans'] as num?)?.toInt() ?? _vansCount;

        _settingsService.setHMax(_hMax);
        _settingsService.setNMax(_nMax);
        _settingsService.setVansCount(_vansCount);

        // Motore (iniettati nel JSON dei weights per compatibilità col nuovo modello)
        Map<String, dynamic> wJson = data['weights'] ?? _weightsConfig.toJson();
        wJson = _cleanAndMigrateLegacyWeights(wJson);

        if (g['max_time'] != null) {
          wJson['max_time_in_seconds'] = (g['max_time'] as num).toInt();
        }
        if (g['gap'] != null) {
          wJson['relative_gap_limit'] = (g['gap'] as num).toDouble();
        }

        _weightsConfig = SolverWeightsConfig.fromJson(wJson);
        _saveWeightsToConfig();
      }

      if (data['weights'] != null) {
        final wJson = _cleanAndMigrateLegacyWeights(data['weights']);
        _weightsConfig = SolverWeightsConfig.fromJson(wJson);
        _saveWeightsToConfig();
      }

      notifyListeners();
      return true;
    } catch (e) {
      AppLogger.error('CONFIG', "Errore import settings: $e");
      return false;
    }
  }

  // --- Helper interni per la sanificazione e la migrazione sicura dei pesi legacy ---

  Map<String, dynamic> _cleanAndMigrateLegacyWeights(
    Map<String, dynamic> inputJson,
  ) {
    final Map<String, dynamic> output = Map<String, dynamic>.from(inputJson);
    final List<String> legacyKeys = [
      'weight_tech_stability_bonus',
      'weighttechstabilitybonus',
      'weight_parallelism_bonus',
      'weightparallelismbonus',
      'weight_continuity_bonus',
      'weightcontinuitybonus',
      'threshold_medium_task_limit',
      'thresholdmediumtasklimit',
      'split_threshold',
      'splitthreshold',
    ];

    for (final key in legacyKeys) {
      if (output.containsKey(key)) {
        AppLogger.warn('CONFIG', 'APP_CONFIG_LEGACY_WEIGHT_IGNORED key=$key');

        // Migrazione: Mappiamo il vecchio premio continuità sul nuovo Premio Aderenza Squadra (Team Target)
        if (key == 'weight_continuity_bonus' ||
            key == 'weightcontinuitybonus') {
          output['weight_team_target_bonus'] =
              output['weight_team_target_bonus'] ?? output[key];
        }
        output.remove(key);
      }
    }
    return output;
  }

  void _sanitizeAndAssertNoLegacyWeights(Map<String, dynamic> weightsMap) {
    final List<String> legacyKeys = [
      'weight_tech_stability_bonus',
      'weighttechstabilitybonus',
      'weight_parallelism_bonus',
      'weightparallelismbonus',
      'weight_continuity_bonus',
      'weightcontinuitybonus',
      'threshold_medium_task_limit',
      'thresholdmediumtasklimit',
      'split_threshold',
      'splitthreshold',
    ];

    for (final key in legacyKeys) {
      if (weightsMap.containsKey(key)) {
        AppLogger.warn('CONFIG', 'APP_CONFIG_LEGACY_WEIGHT_REMOVED key=$key');
        weightsMap.remove(key);
      }
    }
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    AppEventBus().fire(AppConfigUpdatedEvent(this));
  }
}
