import 'package:flutter/material.dart';
import '../../models/planner_models.dart';

class StopSliderField extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String suffix;
  final bool isPercent;
  final ValueChanged<double> onChanged;

  const StopSliderField({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.suffix,
    this.isPercent = false,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                isPercent
                    ? '${(value * 100).toInt()}$suffix'
                    : '${value.toInt()}$suffix',
                style: TextStyle(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;

  const SectionHeader({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          width: 4,
          height: 18,
          decoration: BoxDecoration(
            color: colorScheme.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }
}

class CustomBadge extends StatelessWidget {
  final int count;

  const CustomBadge({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, size: 14, color: Colors.orange),
          const SizedBox(width: 4),
          Text(
            'CUSTOM ($count)',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.orange,
            ),
          ),
        ],
      ),
    );
  }
}

class ParameterInputField extends StatelessWidget {
  final SolverParameterMetadata meta;
  final dynamic currentValue;
  final ValueChanged<dynamic> onChanged;
  final Map<String, String>? displayInfoOverride;

  const ParameterInputField({
    super.key,
    required this.meta,
    required this.currentValue,
    required this.onChanged,
    this.displayInfoOverride,
  });

  @override
  Widget build(BuildContext context) {
    final isModified = !meta.isDefault(currentValue);
    final isWarning = meta.isWarning(currentValue);
    final colorScheme = Theme.of(context).colorScheme;

    final name = displayInfoOverride?['name'] ?? meta.name;
    final tooltip = displayInfoOverride?['tooltip'] ?? meta.description;

    bool isPercent = meta.key.contains('threshold');
    if (meta.key == 'threshold_completion_threshold') isPercent = true;

    final displayValue = isPercent ? (currentValue * 100).toInt() : currentValue;
    String suffix = meta.key.contains('limit') ? 'h' : (isPercent ? '%' : '');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: tooltip,
                  waitDuration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.outlineVariant),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  textStyle: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 12,
                  ),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: colorScheme.primary.withValues(alpha: 0.6),
                  ),
                ),
                if (isModified) ...[
                  const SizedBox(width: 8),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: Colors.blue,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                if (isWarning) ...[
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orange,
                    size: 16,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 120,
            child: TextFormField(
              key: ValueKey('tuning_${meta.key}'),
              initialValue: displayValue.toString(),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                suffixText: suffix.isNotEmpty ? ' $suffix' : null,
                suffixStyle: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
              onChanged: (val) {
                final numVal = num.tryParse(val.replaceAll(',', '.'));
                if (numVal != null) {
                  final finalVal = isPercent
                      ? numVal.toDouble() / 100.0
                      : (meta.defaultValue is int
                            ? numVal.toInt()
                            : numVal.toDouble());
                  onChanged(finalVal);
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}
