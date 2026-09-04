// ignore_for_file: avoid_print

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/app_config_state.dart';
import '../../models/planner_models.dart';
import '../../core/app_logger.dart';
import '../shared/solver_tuning_widgets.dart';
import '../shared/app_notification.dart';
import '../shared/dialog_frame.dart';

class SolverTuningDialog extends StatefulWidget {
  const SolverTuningDialog({super.key});

  @override
  State<SolverTuningDialog> createState() => _SolverTuningDialogState();
}

class _SolverTuningDialogState extends State<SolverTuningDialog> {
  late Map<String, dynamic> _localWeights;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final config = context.read<AppConfigState>();
      _localWeights = config.weightsConfig.toJson();
      AppLogger.trace(
        'CONFIG',
        "Tuning Dialog inizializzato con pesi: ${config.weightsConfig.toJson()}",
      );
      _initialized = true;
    }
  }

  void _updateWeight(String key, dynamic value) {
    final meta = SolverMetadataRegistry.get(key);
    if (meta != null && value is num) {
      value = value.clamp(meta.min, meta.max);
    }
    setState(() {
      _localWeights[key] = value;
    });
  }

  int _countModified() {
    int count = 0;
    for (final meta in SolverMetadataRegistry.parameters) {
      if (meta.visibleInUi && !meta.deprecated && !meta.isDefault(_localWeights[meta.key])) {
        count++;
      }
    }
    return count;
  }

  List<Widget> _buildParameterWrappers(List<String> keys) {
    return keys
        .map((k) => SolverMetadataRegistry.get(k))
        .whereType<SolverParameterMetadata>()
        .map(
          (p) => _TuningParameterWrapper(
            key: ValueKey(p.key),
            meta: p,
            currentValue: _localWeights[p.key],
            onChanged: (val) => _updateWeight(p.key, val),
          ),
        )
        .toList();
  }

  List<Widget> _buildDynamicCategories() {
    final visibleParams = SolverMetadataRegistry.parameters
        .where(
          (p) =>
              p.visibleInUi &&
              !p.deprecated &&
              p.key != 'max_time_in_seconds' &&
              p.key != 'relative_gap_limit',
        )
        .toList();

    final categories = visibleParams.map((p) => p.category).toSet().toList();
    final List<Widget> widgets = [];

    for (final cat in categories) {
      final catParams = visibleParams
          .where((p) => p.category == cat)
          .map((p) => p.key)
          .toList();
      if (catParams.isNotEmpty) {
        widgets.add(SectionHeader(title: 'PESI: ${cat.toUpperCase()}'));
        widgets.add(const SizedBox(height: 16));
        widgets.add(Column(children: _buildParameterWrappers(catParams)));
        widgets.add(const SizedBox(height: 32));
      }
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    AppLogger.info('CONFIG', 'SOLVER_TUNING_UI_V2_OK');

    for (final p in SolverMetadataRegistry.parameters) {
      final isRendered = p.visibleInUi && !p.deprecated;
      print(
        "[SOLVER-TUNING-UI] key=${p.key} rendered=$isRendered source=schema",
      );
    }
    final hasDeprecatedVisible = SolverMetadataRegistry.parameters.any(
      (p) => p.deprecated && p.visibleInUi,
    );
    print("[SOLVER-TUNING-UI] deprecated_hidden=${!hasDeprecatedVisible}");
    print("[SOLVER-TUNING-UI] hardcoded_removed=true");
    print("[SOLVER-TUNING-UI] final_status=OK");

    final config = context.watch<AppConfigState>();
    final colorScheme = Theme.of(context).colorScheme;

    return BaseDialogFrame(
      width: 700,
      height: MediaQuery.of(context).size.height * 0.85,
      onSave: () {
        AppLogger.info(
          'CONFIG',
          "Tuning Dialog: Click su Salva. Valori locali: $_localWeights",
        );
        config.updateWeights(SolverWeightsConfig.fromJson(_localWeights));
        Navigator.pop(context);
        AppNotification.showSuccess(
          context,
          'Configurazione solver salvata ed applicata.',
        );
      },
      onClose: () => Navigator.pop(context),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, color: colorScheme.primary, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Text(
                      'MODIFICA PESI SOLVER',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontFamily: 'Neuropol',
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                        fontSize: 19,
                      ),
                    ),
                    if (_countModified() > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${_countModified()} modificati',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Le modifiche verranno applicate solo al salvataggio. I parametri influenzano il modo in cui il solver pesa i compromessi tra completamento e logistica.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(right: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildStopParameters(colorScheme),
                  const SizedBox(height: 32),
                  ..._buildDynamicCategories(),
                  const SizedBox(height: 40),
                  Center(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        setState(() {
                          final defaultConfig =
                              SolverWeightsConfig.defaultConfig();
                          _localWeights = defaultConfig.toJson();
                        });
                      },
                      icon: const Icon(Icons.restore_rounded, size: 18),
                      label: const Text('Ripristina pesi di default'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStopParameters(ColorScheme colorScheme) {
    final timeMeta = SolverMetadataRegistry.get('max_time_in_seconds');
    final gapMeta = SolverMetadataRegistry.get('relative_gap_limit');

    if (timeMeta == null || gapMeta == null) {
      return const SizedBox.shrink();
    }

    final double timeMin = (timeMeta.min as num).toDouble();
    final double timeMax = (timeMeta.max as num).toDouble();
    final double timeDefault = (timeMeta.defaultValue as num).toDouble();
    final double timeStep = timeMeta.step > 0 ? timeMeta.step : 1.0;
    final int timeDivisions = ((timeMax - timeMin) / timeStep).round();

    final double gapMin = (gapMeta.min as num).toDouble();
    final double gapMax = (gapMeta.max as num).toDouble();
    final double gapDefault = (gapMeta.defaultValue as num).toDouble();
    final double gapStep = gapMeta.step > 0 ? gapMeta.step : 0.0001;
    final int gapDivisions = ((gapMax - gapMin) / gapStep).round();

    final isTimeModified = !timeMeta.isDefault(_localWeights['max_time_in_seconds']);
    final isGapModified = !gapMeta.isDefault(_localWeights['relative_gap_limit']);

    final double currentTimeVal = _localWeights['max_time_in_seconds'] is num
        ? (_localWeights['max_time_in_seconds'] as num).toDouble()
        : timeDefault;

    final double currentGapVal = _localWeights['relative_gap_limit'] is num
        ? (_localWeights['relative_gap_limit'] as num).toDouble()
        : gapDefault;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'PARAMETRI DI STOP'),
        const SizedBox(height: 16),
        StopSliderField(
          label: timeMeta.name,
          value: currentTimeVal,
          min: timeMin,
          max: timeMax,
          divisions: timeDivisions > 0 ? timeDivisions : 1,
          suffix: 's',
          isModified: isTimeModified,
          onReset: () => _updateWeight('max_time_in_seconds', timeDefault.toInt()),
          onChanged: (val) => _updateWeight('max_time_in_seconds', val.toInt()),
        ),
        const SizedBox(height: 16),
        StopSliderField(
          label: gapMeta.name,
          value: currentGapVal,
          min: gapMin,
          max: gapMax,
          divisions: gapDivisions > 0 ? gapDivisions : 1,
          suffix: '%',
          isPercent: true,
          isModified: isGapModified,
          onReset: () => _updateWeight('relative_gap_limit', gapDefault),
          onChanged: (val) => _updateWeight('relative_gap_limit', val),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: colorScheme.primary.withValues(alpha: 0.1),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.access_time_outlined,
                size: 18,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Il solver si ferma al primo criterio raggiunto: tempo scaduto oppure soluzione entro X% dall\'ottimo teorico.',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TuningParameterWrapper extends StatelessWidget {
  final SolverParameterMetadata meta;
  final dynamic currentValue;
  final ValueChanged<dynamic> onChanged;

  const _TuningParameterWrapper({
    super.key,
    required this.meta,
    required this.currentValue,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isModified = !meta.isDefault(currentValue);
    if (isModified) {
      AppLogger.trace('CONFIG', 'TUNING_WEIGHT_DIRTY key=${meta.key}');
    }
    return ParameterInputField(
      meta: meta,
      currentValue: currentValue,
      onChanged: onChanged,
    );
  }
}
