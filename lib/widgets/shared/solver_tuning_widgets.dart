// ignore_for_file: avoid_print

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/planner_models.dart';
import '../../core/app_design_tokens.dart';

class StopSliderField extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String suffix;
  final bool isPercent;
  final ValueChanged<double> onChanged;
  final bool isModified;
  final VoidCallback? onReset;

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
    this.isModified = false,
    this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                if (isModified && onReset != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    icon: Icon(Icons.undo_rounded, size: 15, color: colorScheme.primary),
                    tooltip: 'Ripristina valore di default',
                    onPressed: onReset,
                  ),
                ],
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: AppBorderRadius.radiusXS,
              ),
              child: Text(
                isPercent
                    ? '${(value * 100).toStringAsFixed(2)}$suffix'
                    : '${value.toInt()}$suffix',
                style: TextStyle(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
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
            value: value.clamp(min, max),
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
            fontSize: 14,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }
}

String _formatAbsThousands(dynamic value) {
  if (value == null) return '';
  if (value is! num) return value.toString();

  final isNeg = value < 0;
  final absVal = value.abs();

  String str = absVal.toString();
  if (str.endsWith('.0')) {
    str = str.substring(0, str.length - 2);
  }

  final parts = str.split('.');
  final intPart = parts[0];
  final decPart = parts.length > 1 ? '.${parts[1]}' : '';

  final buffer = StringBuffer();
  int count = 0;
  for (int i = intPart.length - 1; i >= 0; i--) {
    if (count > 0 && count % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(intPart[i]);
    count++;
  }

  final formattedInt = buffer.toString().split('').reversed.join('');
  return (isNeg ? '-' : '') + formattedInt + decPart;
}

class ParameterInputField extends StatefulWidget {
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
  State<ParameterInputField> createState() => _ParameterInputFieldState();
}

class _ParameterInputFieldState extends State<ParameterInputField> {
  late TextEditingController _textController;
  bool _isEditing = false;

  /// I pesi sono negativi (malus). Lo slider lavora in valore assoluto
  /// dove destra = più critico = valore assoluto più alto.
  bool get _isNegativeWeight => widget.meta.max <= 0 && widget.meta.min < 0;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: _displayText);
  }

  @override
  void didUpdateWidget(covariant ParameterInputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isEditing && oldWidget.currentValue != widget.currentValue) {
      _textController.text = _displayText;
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  String get _displayText => _formatAbsThousands(widget.currentValue);

  /// Converte il valore reale (negativo) in valore slider (positivo, invertito)
  double _toSliderValue(num realValue) {
    if (_isNegativeWeight) {
      return realValue.abs().toDouble();
    }
    return realValue.toDouble();
  }

  /// Converte il valore slider (positivo) in valore reale (negativo)
  num _fromSliderValue(double sliderValue) {
    if (_isNegativeWeight) {
      final negVal = -sliderValue;
      return widget.meta.defaultValue is int ? negVal.toInt() : negVal;
    }
    return widget.meta.defaultValue is int ? sliderValue.toInt() : sliderValue;
  }

  double get _sliderMin {
    if (_isNegativeWeight) {
      return widget.meta.max.abs().toDouble(); // 0
    }
    return widget.meta.min.toDouble();
  }

  double get _sliderMax {
    if (_isNegativeWeight) {
      return widget.meta.min.abs().toDouble(); // e.g. 100000
    }
    return widget.meta.max.toDouble();
  }

  num get _step {
    return widget.meta.step;
  }

  int? get _divisions {
    final double range = _sliderMax - _sliderMin;
    final double stepVal = _step.abs().toDouble();
    if (stepVal > 0 && range > 0) {
      final double divsFloat = range / stepVal;
      final int divsInt = divsFloat.round();
      // Se la divisione è quasi intera (entro tolleranza float), la usiamo
      if (divsInt > 0 && (divsFloat - divsInt).abs() < 1e-4) {
        return divsInt;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_isNegativeWeight) {
      print(
        '[NEG-SLIDER] field=${widget.meta.key} uiMin=${_formatAbsThousands(widget.meta.max)} uiMax=${_formatAbsThousands(widget.meta.min)} persisted=${widget.currentValue}',
      );
      print('[NEG-SLIDER] left_is_weaker=true');
      print('[NEG-SLIDER] right_is_stronger=true');
      print('[NEG-SLIDER] final_status=OK');
    }

    final isModified = !widget.meta.isDefault(widget.currentValue);
    final isWarning = widget.meta.isWarning(widget.currentValue);
    final colorScheme = Theme.of(context).colorScheme;

    final name = widget.displayInfoOverride?['name'] ?? widget.meta.name;
    final tooltip =
        widget.displayInfoOverride?['tooltip'] ?? widget.meta.description;

    final double sliderVal = _toSliderValue(
      widget.currentValue as num,
    ).clamp(_sliderMin, _sliderMax);

    // Colore dello slider proporzionale all'impatto
    final ratio = _sliderMax > _sliderMin
        ? (sliderVal - _sliderMin) / (_sliderMax - _sliderMin)
        : 0.0;
    final sliderColor =
        Color.lerp(Colors.grey.shade400, colorScheme.primary, ratio) ??
        colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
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
                  fontSize: 13,
                ),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 15,
                  color: colorScheme.primary.withValues(alpha: 0.6),
                ),
              ),
              if (isModified) ...[
                const SizedBox(width: 8),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(Icons.undo_rounded, size: 15, color: colorScheme.primary),
                  tooltip: 'Ripristina valore di default',
                  onPressed: () => widget.onChanged(widget.meta.defaultValue),
                ),
              ],
              if (isWarning) ...[
                const SizedBox(width: 8),
                const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.orange,
                  size: 15,
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          // Etichette semantiche sotto lo slider
          Row(
            children: [
              if (widget.currentValue is num)
                Expanded(
                  child: Column(
                    children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 14,
                          ),
                          activeTrackColor: sliderColor,
                          inactiveTrackColor: colorScheme
                              .surfaceContainerHighest
                              .withValues(alpha: 0.5),
                          thumbColor: sliderColor,
                        ),
                        child: Slider(
                          value: sliderVal,
                          min: _sliderMin,
                          max: _sliderMax,
                          divisions: _divisions,
                          onChanged: (val) {
                            widget.onChanged(_fromSliderValue(val));
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _isNegativeWeight
                                  ? '${_formatAbsThousands(widget.meta.max)} (meno influente)'
                                  : _formatAbsThousands(widget.meta.min),
                              style: TextStyle(
                                fontSize: 9,
                                color: colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                            ),
                            Text(
                              _isNegativeWeight
                                  ? '${_formatAbsThousands(widget.meta.min)} (più influente)'
                                  : _formatAbsThousands(widget.meta.max),
                              style: TextStyle(
                                fontSize: 9,
                                color: colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(width: 12),
              // Valore numerico con +/- buttons
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.currentValue is num)
                    _buildStepButton(
                      context,
                      icon: Icons.remove_rounded,
                      onTap: () {
                        final step = _step;
                        if (_isNegativeWeight) {
                          // "meno" = meno critico = valore assoluto più basso
                          final newAbs =
                              ((widget.currentValue as num).abs() - step).clamp(
                                widget.meta.max.abs(),
                                widget.meta.min.abs(),
                              );
                          final finalVal = -newAbs;
                          widget.onChanged(
                            widget.meta.defaultValue is int
                                ? finalVal.toInt()
                                : finalVal.toDouble(),
                          );
                        } else {
                          final finalVal = (widget.currentValue as num) - step;
                          widget.onChanged(
                            widget.meta.defaultValue is int
                                ? finalVal.toInt()
                                : finalVal.toDouble(),
                          );
                        }
                      },
                    ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 90,
                    child: TextFormField(
                      controller: _textController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: false,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[-?\d.]')),
                      ],
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: AppBorderRadius.radiusM,
                        ),
                      ),
                      onTap: () => _isEditing = true,
                      onChanged: (val) {
                        final cleanVal = val
                            .replaceAll('.', '')
                            .replaceAll(',', '.')
                            .trim();
                        final numVal = num.tryParse(cleanVal);
                        if (numVal != null) {
                          if (_isNegativeWeight) {
                            final finalVal = numVal < 0 ? numVal : -numVal;
                            widget.onChanged(
                              widget.meta.defaultValue is int
                                  ? finalVal.toInt()
                                  : finalVal.toDouble(),
                            );
                          } else {
                            widget.onChanged(
                              widget.meta.defaultValue is int
                                  ? numVal.toInt()
                                  : numVal.toDouble(),
                            );
                          }
                        }
                      },
                      onEditingComplete: () {
                        _isEditing = false;
                        _textController.text = _displayText;
                        FocusScope.of(context).unfocus();
                      },
                      onTapOutside: (_) {
                        _isEditing = false;
                        _textController.text = _displayText;
                        FocusScope.of(context).unfocus();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (widget.currentValue is num)
                    _buildStepButton(
                      context,
                      icon: Icons.add_rounded,
                      onTap: () {
                        final step = _step;
                        if (_isNegativeWeight) {
                          // "più" = più critico = valore assoluto più alto
                          final newAbs =
                              ((widget.currentValue as num).abs() + step).clamp(
                                widget.meta.max.abs(),
                                widget.meta.min.abs(),
                              );
                          final finalVal = -newAbs;
                          widget.onChanged(
                            widget.meta.defaultValue is int
                                ? finalVal.toInt()
                                : finalVal.toDouble(),
                          );
                        } else {
                          final finalVal = (widget.currentValue as num) + step;
                          widget.onChanged(
                            widget.meta.defaultValue is int
                                ? finalVal.toInt()
                                : finalVal.toDouble(),
                          );
                        }
                      },
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStepButton(
    BuildContext context, {
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
