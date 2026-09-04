import '../state/app_config_state.dart';
import '../core/app_logger.dart';

class PayloadBuilder {
  static Map<String, dynamic> buildOptimizationSettings(AppConfigState config) {
    final weights = config.weightsConfig;
    final settings = {
      'H_max': config.hMax,
      'N_max': config.nMax,
      'N_vans': config.vansCount,
      'Time_Fence': config.timeFence?.toIso8601String().split('T')[0],
      'relative_gap_limit': config.relativeGapLimit,
      'max_time_in_seconds': config.maxTimeInSeconds,
      'weight_multi_block_penalty': weights.weightMultiBlockPenalty,
      'weight_week_homogeneity_penalty': weights.weightWeekHomogeneityPenalty,
      'weight_delay_penalty': weights.weightDelayPenalty,
      'weightperfectfitbonus': weights.weightPerfectFitBonus,
      'completion_bonus': weights.completionBonus,
      'hourly_base': weights.hourlyBase,
    };
    
    AppLogger.trace(
      'SOLVER',
      "[PAYLOAD BUILDER] Generazione settings per payload: $settings",
    );
    return settings;
  }
}
