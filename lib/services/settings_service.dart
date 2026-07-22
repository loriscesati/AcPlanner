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
  static const _kRelativeGap = 'relative_gap_limit';
  static const _kMaxTime = 'max_time_seconds';
  static const _kWeightsConfig = 'solver_weights_v2'; // Incrementata versione chiave
  static const _kVansCount = 'vans_count';
  static const _kOvertimeLimit = 'overtime_limit';

  // Getter
  double? getHMax() => _prefs.getDouble(_kHMax);
  int? getNMax() => _prefs.getInt(_kNMax);
  double? getRelativeGapLimit() => _prefs.getDouble(_kRelativeGap);
  int? getMaxTimeInSeconds() => _prefs.getInt(_kMaxTime);
  String? getWeightsConfig() => _prefs.getString(_kWeightsConfig);
  int? getVansCount() => _prefs.getInt(_kVansCount);
  double? getOvertimeLimit() => _prefs.getDouble(_kOvertimeLimit);

  // Setter
  Future<void> setHMax(double value) => _prefs.setDouble(_kHMax, value);
  Future<void> setNMax(int value) => _prefs.setInt(_kNMax, value);
  Future<void> setRelativeGapLimit(double value) => _prefs.setDouble(_kRelativeGap, value);
  Future<void> setMaxTimeInSeconds(int value) => _prefs.setInt(_kMaxTime, value);
  Future<void> setWeightsConfig(String json) => _prefs.setString(_kWeightsConfig, json);
  Future<void> setVansCount(int value) => _prefs.setInt(_kVansCount, value);
  Future<void> setOvertimeLimit(double value) => _prefs.setDouble(_kOvertimeLimit, value);

  Future<void> save(String key, dynamic value) async {
    if (value is double) await _prefs.setDouble(key, value);
    if (value is int) await _prefs.setInt(key, value);
    if (value is bool) await _prefs.setBool(key, value);
    if (value is String) await _prefs.setString(key, value);
  }

  Future<void> clear() => _prefs.clear();
}
