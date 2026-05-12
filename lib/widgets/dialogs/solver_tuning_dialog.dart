import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/app_config_state.dart';
import '../../models/planner_models.dart';
import '../../core/app_logger.dart';
import '../shared/solver_tuning_widgets.dart';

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
      AppLogger.trace('CONFIG', "Tuning Dialog inizializzato con pesi: ${config.weightsConfig.toJson()}");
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
                        if (isCustom) CustomBadge(count: modifiedCount),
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

                      const SectionHeader(title: 'GESTIONE TASK'),
                      const SizedBox(height: 16),
                      ParameterInputField(
                        meta: SolverMetadataRegistry.get('split_threshold')!,
                        currentValue: _localWeights['split_threshold'],
                        onChanged: (val) => _updateWeight('split_threshold', val),
                        displayInfoOverride: _displayMap['split_threshold'],
                      ),
                      const SizedBox(height: 32),

                      const SectionHeader(title: 'PESI DELLA FUNZIONE OBIETTIVO'),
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
                      AppLogger.info('CONFIG', "Tuning Dialog: Click su Salva. Valori locali: $_localWeights");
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

  Widget _buildStopParameters(ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'PARAMETRI DI STOP'),
        const SizedBox(height: 16),
        StopSliderField(
          label: 'Timeout di Calcolo',
          value: _localWeights['max_time_in_seconds'] is int
              ? (_localWeights['max_time_in_seconds'] as int).toDouble()
              : (_localWeights['max_time_in_seconds'] as double),
          min: 5,
          max: 120,
          divisions: 115,
          suffix: 's',
          onChanged: (val) => _updateWeight('max_time_in_seconds', val.toInt()),
        ),
        const SizedBox(height: 16),
        StopSliderField(
          label: 'Margine di Errore (Gap)',
          value: _localWeights['relative_gap_limit'] is int
              ? (_localWeights['relative_gap_limit'] as int).toDouble()
              : (_localWeights['relative_gap_limit'] as double),
          min: 0.01,
          max: 0.20,
          divisions: 19,
          suffix: '%',
          isPercent: true,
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
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                ),
              ),
            ],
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
        children: params.map((p) => ParameterInputField(
          meta: p,
          currentValue: _localWeights[p.key],
          onChanged: (val) => _updateWeight(p.key, val),
          displayInfoOverride: _displayMap[p.key],
        )).toList(),
      ),
    );
  }

}
