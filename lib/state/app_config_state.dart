import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import '../services/settings_service.dart';
import '../models/planner_models.dart';
import '../core/app_logger.dart';

class AppConfigState extends ChangeNotifier {
  final SettingsService _settingsService;

  // Global Settings
  bool _allowMultipleTasksPerDay = true;
  double _hMax = 6.0;
  int _nMax = 4;
  int _vansCount = 4;
  double _bufferTime = 1.0;
  double _travelTimeBetweenTasks = 0.5;
  DateTime? _timeFence;
  DateTime _referenceMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  bool _isSidebarCollapsed = false;

  // Solver Weights & Thresholds (Single Source of Truth)
  late SolverWeightsConfig _weightsConfig;

  AppConfigState({required SettingsService settingsService}) : _settingsService = settingsService {
    _weightsConfig = SolverWeightsConfig.defaultConfig();
    _loadSettings();
  }

  // Getters
  int get nMax => _nMax;
  int get vansCount => _vansCount;
  double get hMax => _hMax;
  double get bufferTime => _bufferTime;
  double get travelTimeBetweenTasks => _travelTimeBetweenTasks;
  bool get allowMultipleTasksPerDay => _allowMultipleTasksPerDay;
  int get maxTimeInSeconds => _weightsConfig.maxTimeInSeconds;
  double get relativeGapLimit => _weightsConfig.relativeGapLimit;
  DateTime get referenceMonth => _referenceMonth;
  DateTime? get timeFence => _timeFence;
  bool get isSidebarCollapsed => _isSidebarCollapsed;
  SolverWeightsConfig get weightsConfig => _weightsConfig;

  // Weights & Thresholds Getters
  int get wCompletion => _weightsConfig.weightCompletionBonus;
  int get wStuck => _weightsConfig.weightStuckPenalty;
  int get wSpan => _weightsConfig.weightSpanPenalty;
  int get wStability => _weightsConfig.weightTechStabilityBonus;
  int get wHourlyBase => _weightsConfig.weightHourlyBase;
  int get wEarlyFinish => _weightsConfig.weightEarlyFinishFactor;
  int get wPriorityBoost => _weightsConfig.weightPriorityBoostFactor;
  int get wDelay => _weightsConfig.weightDelayPenalty;
  int get wParallelism => _weightsConfig.weightParallelismBonus;
  int get wTravelMalus => _weightsConfig.weightTravelMalus;
  int get wContinuity => _weightsConfig.weightContinuityBonus;
  int get wConcentration => _weightsConfig.weightConcentrationPenalty;
  int get wFragmentation => _weightsConfig.weightFragmentationPenalty;
  int get wUnderfill => _weightsConfig.weightUnderfillPenalty;

  double get tSmallTask => _weightsConfig.thresholdSmallTaskLimit;
  double get tMediumTask => _weightsConfig.thresholdMediumTaskLimit;
  double get tCompletion => _weightsConfig.thresholdCompletionThreshold;
  double get splitThreshold => _weightsConfig.splitThreshold;

  void toggleSidebar() {
    _isSidebarCollapsed = !_isSidebarCollapsed;
    notifyListeners();
  }

  void _loadSettings() {
    _allowMultipleTasksPerDay = _settingsService.getAllowMultipleTasks() ?? _allowMultipleTasksPerDay;
    _hMax = _settingsService.getHMax() ?? _hMax;
    _nMax = _settingsService.getNMax() ?? _nMax;
    _vansCount = _settingsService.getVansCount() ?? _vansCount;
    _bufferTime = _settingsService.getBufferTime() ?? _bufferTime;
    _travelTimeBetweenTasks = _settingsService.getTravelTimeBetweenTasks() ?? _travelTimeBetweenTasks;
    
    _loadWeights();
    notifyListeners();
  }

  void _loadWeights() {
    final jsonStr = _settingsService.getWeightsConfig();
    if (jsonStr != null) {
      try {
        final Map<String, dynamic> decoded = jsonDecode(jsonStr);
        final loadedConfig = SolverWeightsConfig.fromJson(decoded);
        
        if (loadedConfig.version < SolverWeightsConfig.currentVersion) {
          AppLogger.info('CONFIG', "Versione obsoleta (${loadedConfig.version} < ${SolverWeightsConfig.currentVersion}), reset a default...");
          _weightsConfig = SolverWeightsConfig.defaultConfig();
          _saveWeightsToConfig();
        } else {
          _weightsConfig = loadedConfig;
          AppLogger.info('CONFIG', "Pesi caricati con successo (Versione: ${_weightsConfig.version}).");
        }
      } catch (e) {
        AppLogger.error('CONFIG', "Errore nel caricamento dei pesi (fallback a default): $e");
        _weightsConfig = SolverWeightsConfig.defaultConfig();
      }
    } else {
      AppLogger.info('CONFIG', "Nessuna configurazione pesi trovata su disco, uso i default.");
      _weightsConfig = SolverWeightsConfig.defaultConfig();
    }
  }

  void _saveWeightsToConfig() {
    final json = jsonEncode(_weightsConfig.toJson());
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
  void setBufferTime(double value) { 
    _bufferTime = value; 
    _settingsService.setBufferTime(value);
    notifyListeners(); 
  }
  
  void setAllowMultipleTasksPerDay(bool value) {
    _allowMultipleTasksPerDay = value;
    _settingsService.setAllowMultipleTasks(value);
    notifyListeners();
  }

  void setTravelTimeBetweenTasks(double value) {
    _travelTimeBetweenTasks = value;
    _settingsService.setTravelTimeBetweenTasks(value);
    notifyListeners();
  }

  void setTimeFence(DateTime? fence) {
    _timeFence = fence;
    notifyListeners();
  }

  void setTimeFenceFromDays(int days) {
    final now = DateTime.now();
    _timeFence = DateTime(now.year, now.month, now.day).add(Duration(days: days));
    notifyListeners();
  }

  void setReferenceMonth(DateTime month) {
    _referenceMonth = DateTime(month.year, month.month, 1);
    notifyListeners();
  }



  void updateWeights(SolverWeightsConfig newConfig) {
    AppLogger.info('CONFIG', "Ricevuto updateWeights. Nuovi pesi: ${newConfig.toJson()}");
    _weightsConfig = newConfig;
    _saveWeightsToConfig();
    
    // VERIFICA POST-SALVATAGGIO
    final currentJson = _weightsConfig.toJson();
    final expectedJson = newConfig.toJson();
    bool isMatch = true;
    expectedJson.forEach((key, value) {
      if (currentJson[key] != value) {
        AppLogger.warn('CONFIG', "[VERIFICA PERSISTENZA] MISMATCH rilevato per $key: atteso $value, trovato ${currentJson[key]}");
        isMatch = false;
      }
    });
    if (isMatch) {
      AppLogger.info('CONFIG', "[VERIFICA PERSISTENZA] Modello centrale aggiornato correttamente.");
    }
    
    notifyListeners();
  }

  void resetToDefault() {
    _weightsConfig = SolverWeightsConfig.defaultConfig();
    _saveWeightsToConfig();
    notifyListeners();
  }

  void updateTuningParameter(String key, dynamic value) {
    AppLogger.info('CONFIG', "updateTuningParameter (delegato a weights): $key = $value");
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
    final Map<String, dynamic> fullConfig = {
      'type': 'AcPlanner_Solver_Settings',
      'exported_at': DateTime.now().toIso8601String(),
      'global': {
        'h_max': _hMax,
        'n_max': _nMax,
        'vans': _vansCount,
        'buffer': _bufferTime,
        'max_time': _weightsConfig.maxTimeInSeconds,
        'gap': _weightsConfig.relativeGapLimit,
      },
      'weights': _weightsConfig.toJson(),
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
        _bufferTime = (g['buffer'] as num?)?.toDouble() ?? _bufferTime;
        
        _settingsService.setHMax(_hMax);
        _settingsService.setNMax(_nMax);
        _settingsService.setVansCount(_vansCount);
        _settingsService.setBufferTime(_bufferTime);

        // Motore (iniettati nel JSON dei weights per compatibilità col nuovo modello)
        Map<String, dynamic> wJson = data['weights'] ?? _weightsConfig.toJson();
        if (g['max_time'] != null) wJson['max_time_in_seconds'] = (g['max_time'] as num).toInt();
        if (g['gap'] != null) wJson['relative_gap_limit'] = (g['gap'] as num).toDouble();
        
        _weightsConfig = SolverWeightsConfig.fromJson(wJson);
        _saveWeightsToConfig();
      }

      if (data['weights'] != null) {
        _weightsConfig = SolverWeightsConfig.fromJson(data['weights']);
        _saveWeightsToConfig();
      }

      notifyListeners();
      return true;
    } catch (e) {
      AppLogger.error('CONFIG', "Errore import settings: $e");
      return false;
    }
  }
}
