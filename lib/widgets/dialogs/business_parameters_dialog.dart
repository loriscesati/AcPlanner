import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/app_config_state.dart';
import '../shared/dialog_frame.dart';
import '../shared/app_notification.dart';

class BusinessParametersDialog extends StatefulWidget {
  const BusinessParametersDialog({super.key});

  @override
  State<BusinessParametersDialog> createState() => _BusinessParametersDialogState();
}

class _BusinessParametersDialogState extends State<BusinessParametersDialog> {
  // Variabili locali per tenere traccia delle modifiche prima del salvataggio
  late double _localHMax;
  late double _localOvertimeLimit;
  late int _localNMax;
  late int _localVansCount;

  @override
  void initState() {
    super.initState();
    final config = context.read<AppConfigState>();
    _localHMax = config.hMax;
    _localOvertimeLimit = config.overtimeLimit;
    _localNMax = config.nMax;
    _localVansCount = config.vansCount;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final config = context.watch<AppConfigState>();

    return BaseDialogFrame(
      width: 550,
      height: 520,
      onSave: () {
        config.setHMax(_localHMax);
        config.setOvertimeLimit(_localOvertimeLimit);
        config.setNMax(_localNMax);
        config.setVansCount(_localVansCount);

        Navigator.pop(context);
        AppNotification.showSuccess(
          context,
          "Parametri aziendali salvati ed applicati.",
        );
      },
      onClose: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.business_center_rounded,
                color: colorScheme.primary,
                size: 26,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  "PARAMETRI AZIENDALI",
                  style: TextStyle(
                    fontFamily: 'Neuropol',
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.5,
                    color: colorScheme.primary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            "Regola le capacità lavorative e logistiche a livello aziendale.",
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 28),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(right: 18),
              child: Column(
                children: [
                  _buildBusinessSlider(
                    context,
                    label: "Ore per turno",
                    subtitle: "Ore lavorative standard al giorno per ciascun tecnico",
                    value: _localHMax,
                    min: 4,
                    max: 12,
                    suffix: "h",
                    onChanged: (v) => setState(() => _localHMax = v),
                  ),
                  const SizedBox(height: 24),
                  _buildBusinessSlider(
                    context,
                    label: "Limite straordinario",
                    subtitle: "Ore massime di straordinario consentite per giorno",
                    value: _localOvertimeLimit,
                    min: 0,
                    max: 3,
                    suffix: "h",
                    onChanged: (v) => setState(() => _localOvertimeLimit = v),
                  ),
                  const SizedBox(height: 24),
                  _buildStepperRow(
                    context,
                    label: "Organico",
                    subtitle: "Numero massimo di tecnici disponibili in squadra",
                    value: _localNMax,
                    onChanged: (v) => setState(() => _localNMax = v),
                  ),
                  const SizedBox(height: 24),
                  _buildStepperRow(
                    context,
                    label: "Furgoni",
                    subtitle: "Numero totale di furgoni per la capacità logistica",
                    value: _localVansCount,
                    onChanged: (v) => setState(() => _localVansCount = v),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBusinessSlider(
    BuildContext context, {
    required String label,
    required String subtitle,
    required double value,
    required double min,
    required double max,
    required String suffix,
    int? divisions,
    required ValueChanged<double> onChanged,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              "${value.toStringAsFixed(value == value.toInt() ? 0 : 1)} $suffix",
              style: TextStyle(fontWeight: FontWeight.w900, color: colorScheme.primary, fontSize: 13),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            activeTrackColor: colorScheme.primary,
            inactiveTrackColor: colorScheme.primary.withValues(alpha: 0.15),
            thumbColor: colorScheme.primary,
            overlayColor: colorScheme.primary.withValues(alpha: 0.1),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions ?? ((max - min) * 2).toInt(),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _buildStepperRow(
    BuildContext context, {
    required String label,
    required String subtitle,
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.remove_rounded, size: 15),
                onPressed: value > 1 ? () => onChanged(value - 1) : null,
                visualDensity: VisualDensity.compact,
              ),
              SizedBox(
                width: 32,
                child: Text(
                  value.toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_rounded, size: 15),
                onPressed: value < 99 ? () => onChanged(value + 1) : null,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
