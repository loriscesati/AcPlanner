import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/app_config_state.dart';
import '../models/planner_models.dart';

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

      debugPrint(
        "[TUNING DIALOG] Inizializzato con pesi: ${config.weightsConfig.toJson()}",
      );

      _initialized = true;
    }
  }

  final Map<String, Map<String, String>> _displayMap = {
    'weight_completion_bonus': {
      'name': 'Premio Completamento',
      'tooltip':
          'Quanto il solver vuole chiudere cantieri al 100%. Aumentare → preferisce finire pochi cantieri bene piuttosto che avanzare su molti.',
    },
    'weight_stuck_penalty': {
      'name': 'Penalità Cantiere Bloccato',
      'tooltip':
          'Punisce i cantieri avanzati (≥70%) ma non finiti. Aumentare in negativo → il solver evita di lasciare cantieri a metà a qualsiasi costo.',
    },
    'weight_delay_penalty': {
      'name': 'Penalità Ritardo',
      'tooltip':
          'Malus per ore lavorate dopo la DueDate. Aumentare → il solver rispetta le scadenze anche a costo di lasciare tecnici inattivi.',
    },
    'weight_early_finish_factor': {
      'name': 'Incentivo Anticipo',
      'tooltip':
          'Incentiva a lavorare presto nel mese. Aumentare → il solver concentra il lavoro a inizio mese.',
    },
    'weight_priority_boost_factor': {
      'name': 'Amplificatore Priorità',
      'tooltip':
          'Moltiplica l\'effetto del LocalPriorityBoost dei singoli cantieri. Aumentare → i boost manuali hanno più impatto sul piano.',
    },
    'weight_fragmentation_penalty': {
      'name': 'Penalità Frammentazione',
      'tooltip':
          'Penalizza cantieri distribuiti su troppi giorni. Aumentare → il solver preferisce blocchi di lavoro compatti.',
    },
    'weight_continuity_bonus': {
      'name': 'Premio Continuità',
      'tooltip':
          'Premio per giorni consecutivi sullo stesso cantiere. Aumentare → meno salti tra cantieri diversi.',
    },
    'weight_tech_stability_bonus': {
      'name': 'Premio Stabilità Tecnico',
      'tooltip':
          'Premio se lo stesso tecnico rimane sul cantiere in giorni consecutivi. Aumentare → meno rotazione del personale.',
    },
    'weight_span_penalty': {
      'name': 'Penalità Durata Solare',
      'tooltip':
          'Penalizza cantieri con lunga durata solare. Aumentare → il solver comprime i cantieri nel tempo.',
    },
    'weight_concentration_penalty': {
      'name': 'Penalità Concentrazione',
      'tooltip':
          'Penalizza troppi tecnici sullo stesso cantiere. Aumentare → distribuisce meglio il team.',
    },
    'weight_underfill_penalty': {
      'name': 'Penalità Giornata Parziale',
      'tooltip':
          'Penalizza tecnici non pienamente occupati nei giorni in cui lavorano. Aumentare → il solver evita giornate di lavoro ridotto.',
    },
    'weight_hourly_base': {
      'name': 'Base Oraria',
      'tooltip':
          'Micro-incentivo per ogni ora lavorata. Mantenere basso: se troppo alto contraddice la filosofia "completamento > saturazione".',
    },
    'weight_parallelism_bonus': {
      'name': 'Premio Parallelismo',
      'tooltip':
          'Micro-premio per ogni assegnazione tecnico-task-giorno attiva. Favorisce l\'utilizzo parallelo dei tecnici.',
    },
    'weight_travel_malus': {
      'name': 'Malus Spostamento',
      'tooltip':
          'Penalità proporzionale al TravelTime del cantiere. Aumentare → il solver evita di assegnare più cantieri distanti nella stessa giornata.',
    },
    'split_threshold': {
      'name': 'Soglia Split Task',
      'tooltip': 'Task con monte ore superiore a questa soglia possono essere divise automaticamente in due parti per facilitare la pianificazione mensile.',
    },
  };

  void _updateWeight(String key, dynamic value) {
    setState(() {
      _localWeights[key] = value;
    });
  }

  int _countModified() {
    int count = 0;
    // Pesi
    for (var meta in SolverMetadataRegistry.parameters) {
      if (!meta.isDefault(_localWeights[meta.key])) {
        count++;
      }
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigState>();
    final colorScheme = Theme.of(context).colorScheme;
    final modifiedCount = _countModified();
    final isCustom = modifiedCount > 0;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 700,
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              // Header
              Row(
                children: [
                  Icon(
                    Icons.tune_rounded,
                    color: colorScheme.primary,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        const Text(
                          'Modifica Pesi Solver',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                        if (isCustom) _buildCustomBadge(modifiedCount),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Summary Info
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.3,
                  ),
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
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Content
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildStopParameters(colorScheme),
                      const SizedBox(height: 32),

                      _buildSectionHeader('GESTIONE TASK'),
                      const SizedBox(height: 16),
                      _buildParameterInput(SolverMetadataRegistry.get('split_threshold')!),
                      const SizedBox(height: 32),

                      _buildSectionHeader('PESI DELLA FUNZIONE OBIETTIVO'),
                      const SizedBox(height: 16),

                      _buildTierSection('TIER 1 — Chiusura Cantieri', [
                        'weight_completion_bonus',
                        'weight_stuck_penalty',
                      ], initiallyExpanded: true),
                      _buildTierSection('TIER 2 — Scadenze e Urgenze', [
                        'weight_delay_penalty',
                        'weight_early_finish_factor',
                        'weight_priority_boost_factor',
                        'weight_fragmentation_penalty',
                      ], initiallyExpanded: true),
                      _buildTierSection('TIER 3 — Qualità del Piano', [
                        'weight_continuity_bonus',
                        'weight_tech_stability_bonus',
                        'weight_span_penalty',
                        'weight_concentration_penalty',
                        'weight_underfill_penalty',
                        'weight_hourly_base',
                        'weight_parallelism_bonus',
                        'weight_travel_malus',
                      ], initiallyExpanded: false),

                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ),

              // Footer
              const Divider(height: 48),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 12,
                overflowSpacing: 12,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        final defaultConfig =
                            SolverWeightsConfig.defaultConfig();
                        _localWeights = defaultConfig.toJson();
                      });
                    },
                    icon: const Icon(Icons.restore_rounded, size: 20),
                    label: const Text('Ripristina default'),
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Annulla'),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      debugPrint(
                        "[TUNING DIALOG] Click su Salva. Valori locali: $_localWeights",
                      );
                      // Applichiamo i cambiamenti allo stato globale
                      config.updateWeights(
                        SolverWeightsConfig.fromJson(_localWeights),
                      );
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Configurazione solver salvata ed applicata.',
                          ),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 16,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Salva',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomBadge(int count) {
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

  Widget _buildStopParameters(ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('PARAMETRI DI STOP'),
        const SizedBox(height: 16),
        _buildStopSlider(
          label: 'Timeout di Calcolo',
          key: 'max_time_in_seconds',
          min: 5,
          max: 120,
          divisions: 115,
          suffix: 's',
        ),
        const SizedBox(height: 16),
        _buildStopSlider(
          label: 'Margine di Errore (Gap)',
          key: 'relative_gap_limit',
          min: 0.01,
          max: 0.20,
          divisions: 19,
          suffix: '%',
          isPercent: true,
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
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStopSlider({
    required String label,
    required String key,
    required double min,
    required double max,
    required int divisions,
    required String suffix,
    bool isPercent = false,
  }) {
    final value = _localWeights[key] is int
        ? (_localWeights[key] as int).toDouble()
        : (_localWeights[key] as double);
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
            onChanged: (val) => _updateWeight(
              key,
              key == 'max_time_in_seconds' ? val.toInt() : val,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTierSection(
    String title,
    List<String> keys, {
    bool initiallyExpanded = false,
  }) {
    final params = keys
        .map((k) => SolverMetadataRegistry.get(k))
        .whereType<SolverParameterMetadata>()
        .toList();

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        initiallyExpanded: initiallyExpanded,
        childrenPadding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
        children: params.map((p) => _buildParameterInput(p)).toList(),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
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

  Widget _buildParameterInput(SolverParameterMetadata meta) {
    final value = _localWeights[meta.key];
    final isModified = !meta.isDefault(value);
    final isWarning = meta.isWarning(value);
    final colorScheme = Theme.of(context).colorScheme;

    final displayInfo =
        _displayMap[meta.key] ??
        {'name': meta.name, 'tooltip': meta.description};

    bool isPercent = meta.key.contains('threshold');
    if (meta.key == 'threshold_completion_threshold') isPercent = true;

    final displayValue = isPercent ? (value * 100).toInt() : value;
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
                  displayInfo['name']!,
                  style: const TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: displayInfo['tooltip']!,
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
                  _localWeights[meta.key] = finalVal;
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}
