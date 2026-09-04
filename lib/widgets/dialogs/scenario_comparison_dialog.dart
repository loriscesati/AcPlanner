import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/scenario_state.dart';
import '../../models/scenario_model.dart';
import '../shared/dialog_frame.dart';

class ScenarioComparisonDialog extends StatelessWidget {
  const ScenarioComparisonDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final state = context.watch<ScenarioState>();
    
    // Recupera solo gli scenari effettivamente selezionati
    final selectedScenarios = state.scenarios.where(
      (s) => state.selectedScenarioIdsForComparison.contains(s.id)
    ).toList();

    return BaseDialogFrame(
      width: 820,
      height: 600,
      onClose: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.compare_arrows_rounded, color: colorScheme.primary, size: 28),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Confronto Scenari What-If",
                      style: TextStyle(fontFamily: 'Neuropol', fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    SizedBox(height: 2),
                    Text(
                      "Analisi comparativa delle metriche logistiche e dei KPI",
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: selectedScenarios.length < 2
                ? _buildInsufficientSelection(colorScheme)
                : SingleChildScrollView(
                    padding: const EdgeInsets.only(right: 18),
                    child: Table(
                      columnWidths: {
                        0: const FlexColumnWidth(2.0), // Parametro
                        for (int i = 0; i < selectedScenarios.length; i++)
                          (i + 1): const FlexColumnWidth(1.8), // Scenari
                      },
                      border: TableBorder(
                        horizontalInside: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.25), width: 0.8),
                      ),
                      children: [
                        // Header Row
                        _buildHeaderRow(context, selectedScenarios),
                        
                        // KPI Section Title
                        _buildSectionRow(context, "INDICATORI DI PERFORMANCE (KPI)", selectedScenarios.length),
                        _buildComparisonRow(
                          "Saturazione Personale",
                          selectedScenarios.map((s) {
                            final pct = s.saturationIndex.toStringAsFixed(1);
                            final indexVal = s.saturationIndex / 100.0;
                            return _buildKpiCell(
                              text: "$pct%",
                              color: indexVal >= 0.9 ? Colors.red[800]! : (indexVal >= 0.7 ? Colors.orange[800]! : Colors.green[800]!),
                              icon: indexVal >= 0.9 ? Icons.trending_up : (indexVal >= 0.7 ? Icons.trending_flat : Icons.check_circle_outline_rounded),
                            );
                          }).toList(),
                        ),
                        _buildComparisonRow(
                          "Avanzamento Cantieri",
                          selectedScenarios.map((s) {
                            final pct = (s.completionRate * 100).toStringAsFixed(0);
                            return _buildKpiCell(
                              text: "$pct% (${s.completedTasks}/${s.totalProjects})",
                              color: s.completionRate >= 0.9 ? Colors.green[800]! : (s.completionRate >= 0.6 ? Colors.orange[800]! : Colors.red[800]!),
                              icon: s.completionRate >= 0.9 ? Icons.done_all_rounded : Icons.pending_actions_rounded,
                            );
                          }).toList(),
                        ),
                        _buildComparisonRow(
                          "Utilizzo Furgoni",
                          selectedScenarios.map((s) {
                            final pct = (s.vansUtilization * 100).toStringAsFixed(0);
                            return _buildKpiCell(
                              text: "${s.vansAvailable.toStringAsFixed(1)} su ${s.vansTotal} liberi ($pct%)",
                              color: s.warningMezzi ? Colors.red[800]! : Colors.blue[900]!,
                              icon: Icons.airport_shuttle_rounded,
                            );
                          }).toList(),
                        ),
                        _buildComparisonRow(
                          "Giornate Pianificate / Richieste",
                          selectedScenarios.map((s) {
                            return _buildTextCell("${s.totalPlannedDays} su ${s.totalNeededDays} gg", isBold: true);
                          }).toList(),
                        ),
                        _buildComparisonRow(
                          "Ore Pianificate Totali",
                          selectedScenarios.map((s) {
                            final totalHours = (s.schedule ?? []).fold<double>(0, (sum, e) => sum + e.hours);
                            return _buildTextCell("${totalHours.toStringAsFixed(1)} h", isBold: true);
                          }).toList(),
                        ),
                        
                        // Config Section Title
                        _buildSectionRow(context, "PARAMETRI LOGISTICI", selectedScenarios.length),
                        _buildComparisonRow(
                          "Organico (N_max)",
                          selectedScenarios.map((s) => _buildTextCell("${s.settings['n_max'] ?? '—'} tecnici")).toList(),
                        ),
                        _buildComparisonRow(
                          "Capacità Logistica (Furgoni)",
                          selectedScenarios.map((s) => _buildTextCell("${s.settings['vans_count'] ?? '—'} furgoni")).toList(),
                        ),
                        _buildComparisonRow(
                          "Ore per Turno (H_max)",
                          selectedScenarios.map((s) => _buildTextCell("${s.settings['h_max'] ?? '—'} h")).toList(),
                        ),
                        _buildComparisonRow(
                          "Data Limite (Time Fence)",
                          selectedScenarios.map((s) => _buildTextCell(s.settings['time_fence']?.toString().toUpperCase() ?? "NESSUNA")).toList(),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text("Chiudi"),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInsufficientSelection(ColorScheme colorScheme) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.warning_amber_rounded, size: 48, color: Colors.orange[800]),
          const SizedBox(height: 12),
          const Text(
            "Selezione insufficiente",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            "Seleziona almeno 2 scenari dal gestore per effettuare il confronto.",
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  TableRow _buildHeaderRow(BuildContext context, List<ScenarioModel> scenarios) {
    final colorScheme = Theme.of(context).colorScheme;
    return TableRow(
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.04),
      ),
      children: [
        // Colonna Parametro
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16, horizontal: 12),
          child: Text(
            "Metrica / Parametro",
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
          ),
        ),
        
        // Colonne Scenari
        for (final s in scenarios)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  s.name.toUpperCase(),
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                    color: colorScheme.primary,
                    letterSpacing: 0.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  "${s.createdAt.day}/${s.createdAt.month} ${s.createdAt.hour.toString().padLeft(2, '0')}:${s.createdAt.minute.toString().padLeft(2, '0')}",
                  style: const TextStyle(fontSize: 9, color: Colors.grey),
                ),
              ],
            ),
          ),
      ],
    );
  }

  TableRow _buildSectionRow(BuildContext context, String title, int colsCount) {
    final colorScheme = Theme.of(context).colorScheme;
    return TableRow(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.15),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          child: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w900, 
              fontSize: 10, 
              letterSpacing: 1.0, 
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7)
            ),
          ),
        ),
        for (int i = 0; i < colsCount; i++)
          const SizedBox.shrink(),
      ],
    );
  }

  TableRow _buildComparisonRow(String parameterName, List<Widget> cells) {
    return TableRow(
      children: [
        // Nome Parametro
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
          child: Text(
            parameterName,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
        ),
        
        // Celle Scenari
        ...cells,
      ],
    );
  }

  Widget _buildTextCell(String text, {bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }

  Widget _buildKpiCell({
    required String text,
    required Color color,
    required IconData icon,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 14),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
