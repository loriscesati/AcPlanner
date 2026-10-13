import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/scenario_state.dart';
import '../../state/data_state.dart';
import '../../state/solver_state.dart';
import '../../state/app_config_state.dart';
import '../../models/scenario_model.dart';
import 'scenario_comparison_dialog.dart';
import '../../core/date_utils.dart';
import '../../core/app_logger.dart';
import '../shared/dialog_frame.dart';
import '../shared/dialog_buttons.dart';
import '../shared/app_notification.dart';

class ScenarioManagementDialog extends StatelessWidget {
  const ScenarioManagementDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final scenarioState = context.watch<ScenarioState>();
    final dataState = context.watch<DataState>();
    final solverState = context.watch<SolverState>();
    final configState = context.watch<AppConfigState>();

    final list = scenarioState.scenarios;
    final selectedCount = scenarioState.selectedScenarioIdsForComparison.length;

    return BaseDialogFrame(
      width: 700,
      height: 660,
      onClose: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.schema_rounded, color: colorScheme.primary, size: 28),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "GESTIONE SCENARI E PROGRAMMI",
                      style: TextStyle(
                        fontFamily: 'Neuropol',
                        fontWeight: FontWeight.bold,
                        fontSize: 19,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      "Salva, riapri e confronta i programmi di pianificazione del mese",
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.normal,
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSaveCurrentSection(
                  context,
                  dataState,
                  solverState,
                  configState,
                  scenarioState,
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: scenarioState.isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : list.isEmpty
                      ? _buildEmptyState(colorScheme)
                      : ListView.builder(
                          itemCount: list.length,
                          itemBuilder: (context, index) {
                            final scenario = list[index];
                            final isSelected = scenarioState
                                .selectedScenarioIdsForComparison
                                .contains(scenario.id);
                            final isActive =
                                scenarioState.activeScenario?.id == scenario.id;
                            return _buildScenarioTile(
                              context,
                              scenario,
                              isSelected,
                              isActive,
                              scenarioState,
                              dataState,
                              solverState,
                              configState,
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (selectedCount > 0)
                TextButton(
                  onPressed: () => scenarioState.clearComparisonSelection(),
                  child: const Text("Azzera selezione"),
                ),
              const Spacer(),
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text("Chiudi"),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: selectedCount >= 2
                    ? () {
                        AppDialog.show(
                          context: context,
                          child: const ScenarioComparisonDialog(),
                        );
                      }
                    : null,
                icon: const Icon(Icons.compare_arrows_rounded, size: 18),
                label: Text("CONFRONTA ($selectedCount/3)"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: colorScheme.primary.withValues(
                    alpha: 0.15,
                  ),
                  disabledForegroundColor: colorScheme.onSurface.withValues(
                    alpha: 0.38,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: selectedCount >= 2 ? 4 : 0,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSaveCurrentSection(
    BuildContext context,
    DataState data,
    SolverState solver,
    AppConfigState config,
    ScenarioState state,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final canSave = data.isDataLoaded;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.15),
          width: 1.2,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Salva Configurazione Attuale",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  canSave
                      ? "Salva l'agenda, le assenze e i parametri correnti"
                      : "Carica prima un file Excel per salvare uno scenario",
                  style: TextStyle(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton.icon(
            onPressed: (canSave && !state.isLoading)
                ? () => _showSaveScenarioNameDialog(
                    context,
                    data,
                    solver,
                    config,
                    state,
                  )
                : null,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text("SALVA"),
            style: ElevatedButton.styleFrom(
              backgroundColor: colorScheme.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme colorScheme) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.schema_outlined,
            size: 48,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 12),
          Text(
            "Nessuno scenario salvato",
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            "Salva il programma corrente per riaprirlo o confrontarlo in seguito.",
            style: TextStyle(fontSize: 11, color: Colors.grey),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildScenarioTile(
    BuildContext context,
    ScenarioModel scenario,
    bool isSelected,
    bool isActive,
    ScenarioState state,
    DataState data,
    SolverState solver,
    AppConfigState config,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final dateStr =
        "${scenario.createdAt.day}/${scenario.createdAt.month}/${scenario.createdAt.year} ${scenario.createdAt.hour.toString().padLeft(2, '0')}:${scenario.createdAt.minute.toString().padLeft(2, '0')}";

    // Mese di riferimento
    final refStr =
        "${kItalianMonthsShort[scenario.referenceMonth.month - 1]} ${scenario.referenceMonth.year}";

    final hasSchedule =
        scenario.schedule != null && scenario.schedule!.isNotEmpty;

    // Colori KPI
    final satColor = scenario.saturationIndex >= 0.9
        ? Colors.red[800]!
        : (scenario.saturationIndex >= 0.7
              ? Colors.orange[800]!
              : Colors.green[800]!);
    final compColor = scenario.completionRate >= 0.9
        ? Colors.green[800]!
        : (scenario.completionRate >= 0.6
              ? Colors.orange[800]!
              : Colors.red[800]!);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isActive
            ? colorScheme.primaryContainer.withValues(alpha: 0.1)
            : colorScheme.surfaceContainerLow.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isActive
              ? colorScheme.primary.withValues(alpha: 0.4)
              : colorScheme.outlineVariant.withValues(alpha: 0.4),
          width: isActive ? 1.5 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            // Checkbox per il confronto
            Checkbox(
              value: isSelected,
              activeColor: colorScheme.primary,
              onChanged: (val) {
                state.toggleComparisonSelected(scenario.id);
              },
            ),
            const SizedBox(width: 8),

            // Corpo metadati
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          scenario.name,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: isActive
                                ? colorScheme.primary
                                : colorScheme.onSurface,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isActive) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: colorScheme.primary.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            "ATTIVO",
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.calendar_today_rounded,
                        size: 10,
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.6,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          "Mese: $refStr • Creato: $dateStr",
                          style: TextStyle(
                            fontSize: 10,
                            color: colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.7,
                            ),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // KPI compatti dello scenario
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _buildMiniBadge(
                        "Tecnici: ${scenario.settings['n_max'] ?? '—'}",
                        Colors.blue[900]!,
                        Colors.blue[50]!,
                      ),
                      if (hasSchedule) ...[
                        _buildMiniBadge(
                          "Saturazione: ${(scenario.saturationIndex * 100).toStringAsFixed(0)}%",
                          satColor,
                          satColor.withValues(alpha: 0.08),
                        ),
                        _buildMiniBadge(
                          "Avanzamento: ${(scenario.completionRate * 100).toStringAsFixed(0)}%",
                          compColor,
                          compColor.withValues(alpha: 0.08),
                        ),
                      ] else ...[
                        _buildMiniBadge(
                          "Nessun piano calcolato",
                          Colors.grey[700]!,
                          Colors.grey[100]!,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),

            // Azioni
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Duplica
                IconButton(
                  icon: const Icon(Icons.copy_all_rounded, size: 20),
                  color: colorScheme.primary,
                  hoverColor: colorScheme.primary.withValues(alpha: 0.08),
                  onPressed: state.isLoading
                      ? null
                      : () => _showDuplicateScenarioDialog(
                          context,
                          scenario,
                          state,
                          data,
                          solver,
                          config,
                        ),
                  tooltip: "Duplica scenario per tuning",
                ),
                const SizedBox(width: 6),

                // Carica
                OutlinedButton(
                  onPressed: state.isLoading
                      ? null
                      : () async {
                          final success = await state.loadScenario(
                            scenarioId: scenario.id,
                            data: data,
                            solver: solver,
                            config: config,
                          );
                          if (!context.mounted) return;

                          debugPrint(
                            '[SCENARIO_UI_LOAD] opened=$success refresh=${state.lastRefreshStatus.name}',
                          );

                          if (success) {
                            if (state.lastRefreshStatus ==
                                ScenarioRefreshStatus.failed) {
                              AppNotification.showWarning(
                                context,
                                "Scenario caricato dai dati salvati. Impossibile aggiornare i risultati dal backend; i dati mostrati sono quelli dell'ultimo salvataggio.",
                                duration: const Duration(seconds: 8),
                              );
                            } else {
                              AppNotification.showSuccess(
                                context,
                                "Scenario '${scenario.name}' caricato con successo!",
                              );
                            }
                            Navigator.pop(context);
                          } else if (state.lastScenarioError != null) {
                            AppNotification.showError(
                              context,
                              state.lastScenarioError!.message,
                            );
                          }
                        },
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: colorScheme.primary.withValues(alpha: 0.4),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    "CARICA",
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 6),

                // Cestino elimina
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  color: Colors.red[800],
                  hoverColor: Colors.red[50],
                  onPressed: state.isLoading
                      ? null
                      : () =>
                            _showConfirmDeleteDialog(context, scenario, state),
                  tooltip: "Elimina scenario",
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniBadge(String text, Color color, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  void _showSaveScenarioNameDialog(
    BuildContext context,
    DataState data,
    SolverState solver,
    AppConfigState config,
    ScenarioState state,
  ) {
    final textController = TextEditingController(
      text: "Scenario ${state.scenarios.length + 1}",
    );
    final colorScheme = Theme.of(context).colorScheme;

    AppDialog.show(
      context: context,
      child: BaseDialogFrame(
        width: 480,
        onClose: () => Navigator.pop(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Salva Scenario Corrente",
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 16),
            const Text(
              "Inserisci un nome descrittivo per identificare questo scenario:",
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: textController,
              decoration: InputDecoration(
                labelText: "Nome Scenario",
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: colorScheme.primary, width: 2),
                ),
              ),
              autofocus: true,
            ),
            const SizedBox(height: 24),
            DialogConfirmFooter(
              confirmLabel: "Salva Scenario",
              isLoading: state.isLoading,
              confirmIcon: Icons.save_rounded,
              onCancel: () => Navigator.pop(context),
              onConfirm: () async {
                final name = textController.text.trim();
                if (name.isEmpty) return;

                Navigator.pop(context);
                final success = await state.saveCurrentStateAsScenario(
                  name: name,
                  data: data,
                  solver: solver,
                  config: config,
                );
                if (!context.mounted) return;

                if (success) {
                  AppNotification.showSuccess(
                    context,
                    "Scenario '$name' salvato con successo!",
                  );
                } else if (state.lastScenarioError != null) {
                  AppNotification.showError(
                    context,
                    state.lastScenarioError!.message,
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showConfirmDeleteDialog(
    BuildContext context,
    ScenarioModel scenario,
    ScenarioState state,
  ) {
    AppDialog.show(
      context: context,
      child: BaseDialogFrame(
        width: 480,
        onClose: () => Navigator.pop(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DialogHeader(
              title: "Elimina Scenario",
              icon: Icons.warning_amber_rounded,
              headerColor: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              "Sei sicuro di voler eliminare definitivamente lo scenario '${scenario.name}'?\nQuesta operazione non può essere annullata.",
              style: const TextStyle(height: 1.4),
            ),
            const SizedBox(height: 24),
            DialogConfirmFooter(
              confirmLabel: "Elimina Scenario",
              isDanger: true,
              isLoading: state.isLoading,
              confirmIcon: Icons.delete_forever_rounded,
              onCancel: () => Navigator.pop(context),
              onConfirm: () async {
                Navigator.pop(context);
                final success = await state.deleteScenario(scenario.id);
                if (!context.mounted) return;
                if (success) {
                  AppNotification.showInfo(
                    context,
                    "Scenario '${scenario.name}' eliminato.",
                  );
                } else if (state.lastScenarioError != null) {
                  AppNotification.showError(
                    context,
                    state.lastScenarioError!.message,
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showDuplicateScenarioDialog(
    BuildContext context,
    ScenarioModel scenario,
    ScenarioState state,
    DataState data,
    SolverState solver,
    AppConfigState config,
  ) {
    if (scenario.id.isEmpty) return;

    final textController = TextEditingController(
      text: "${scenario.name} - tuning A",
    );
    final colorScheme = Theme.of(context).colorScheme;

    AppLogger.info('SCENARIO_STATE', 'SCENARIO_DUPLICATE_UI_OK');

    AppDialog.show(
      context: context,
      child: BaseDialogFrame(
        width: 480,
        onClose: () => Navigator.pop(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Duplica per Tuning",
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 12),
            const Text(
              "Crea una copia per prove di tuning senza toccare l’originale",
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: textController,
              decoration: InputDecoration(
                labelText: "Nome Copia Scenario",
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: colorScheme.primary, width: 2),
                ),
              ),
              autofocus: true,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Annulla"),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: state.isLoading
                      ? null
                      : () async {
                          final newName = textController.text.trim();
                          if (newName.isEmpty) return;
                          if (newName == scenario.name) {
                            AppNotification.showWarning(
                              context,
                              "Il nome della copia deve essere diverso dall'originale.",
                            );
                            return;
                          }

                          Navigator.pop(context);

                          final oldSourceId = scenario.id;

                          final success = await state.duplicateScenario(
                            sourceScenarioId: oldSourceId,
                            newName: newName,
                          );

                          if (!context.mounted) return;

                          if (success) {
                            if (state.scenarios.isNotEmpty) {
                              final newScenario = state.scenarios.first;
                              await state.loadScenario(
                                scenarioId: newScenario.id,
                                data: data,
                                solver: solver,
                                config: config,
                              );
                            }

                            if (!context.mounted) return;

                            AppNotification.showSuccess(
                              context,
                              "Scenario duplicato come '$newName' e caricato!",
                            );
                          } else if (state.lastScenarioError != null) {
                            AppNotification.showError(
                              context,
                              state.lastScenarioError!.message,
                            );
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text("Duplica"),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
