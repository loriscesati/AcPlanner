import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  final SharedPreferences _prefs;

  SettingsService(this._prefs);

  static Future<SettingsService> init() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsService(prefs);
  }

  // Chiavi
  static const _kHMax = 'h_max';
  static const _kNMax = 'n_max';
  static const _kBufferTime = 'buffer_time';
  static const _kTravelTime = 'travel_time_between';
  static const _kRelativeGap = 'relative_gap_limit';
  static const _kMaxTime = 'max_time_seconds';
  static const _kAllowMultipleTasks = 'allow_multiple_tasks';
  static const _kWeightsConfig = 'solver_weights_v2'; // Incrementata versione chiave
  static const _kVansCount = 'vans_count';

  // Getter
  double? getHMax() => _prefs.getDouble(_kHMax);
  int? getNMax() => _prefs.getInt(_kNMax);
  double? getBufferTime() => _prefs.getDouble(_kBufferTime);
  double? getTravelTimeBetweenTasks() => _prefs.getDouble(_kTravelTime);
  double? getRelativeGapLimit() => _prefs.getDouble(_kRelativeGap);
  int? getMaxTimeInSeconds() => _prefs.getInt(_kMaxTime);
  bool? getAllowMultipleTasks() => _prefs.getBool(_kAllowMultipleTasks);
  String? getWeightsConfig() => _prefs.getString(_kWeightsConfig);
  int? getVansCount() => _prefs.getInt(_kVansCount);

  // Setter
  Future<void> setHMax(double value) => _prefs.setDouble(_kHMax, value);
  Future<void> setNMax(int value) => _prefs.setInt(_kNMax, value);
  Future<void> setBufferTime(double value) => _prefs.setDouble(_kBufferTime, value);
  Future<void> setTravelTimeBetweenTasks(double value) => _prefs.setDouble(_kTravelTime, value);
  Future<void> setRelativeGapLimit(double value) => _prefs.setDouble(_kRelativeGap, value);
  Future<void> setMaxTimeInSeconds(int value) => _prefs.setInt(_kMaxTime, value);
  Future<void> setAllowMultipleTasks(bool value) => _prefs.setBool(_kAllowMultipleTasks, value);
  Future<void> setWeightsConfig(String json) => _prefs.setString(_kWeightsConfig, json);
  Future<void> setVansCount(int value) => _prefs.setInt(_kVansCount, value);

  Future<void> save(String key, dynamic value) async {
    if (value is double) await _prefs.setDouble(key, value);
    if (value is int) await _prefs.setInt(key, value);
    if (value is bool) await _prefs.setBool(key, value);
    if (value is String) await _prefs.setString(key, value);
  }

  Future<void> clear() => _prefs.clear();
}
