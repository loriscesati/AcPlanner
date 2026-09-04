import 'package:flutter/material.dart';
import '../shared/dialog_frame.dart';

/// Dialog mostrato quando il solver fallisce (stato INFEASIBLE, MODEL_INVALID o UNKNOWN).
/// Mostra una lista di suggerimenti (hints) organizzati per categoria.
/// Rende ciascun hint riferito ad un cantiere specifico interattivo e cliccabile
/// per selezionare ed aprire i dettagli del cantiere in errore.
class InfeasibleDialog extends StatelessWidget {
  final List<String> hints;
  final List<String>? availableTaskIds;
  final ValueChanged<String>? onSelectTask;
  final VoidCallback onRelaxConstraints;
  final VoidCallback onDismiss;

  const InfeasibleDialog({
    super.key,
    required this.hints,
    this.availableTaskIds,
    this.onSelectTask,
    required this.onRelaxConstraints,
    required this.onDismiss,
  });

  String? _extractTaskId(String hint) {
    // 1. Tenta matching tramite regex 'Task <ID_TASK>'
    final regExp = RegExp(r'Task\s+([A-Za-z0-9_\-]+)', caseSensitive: false);
    final match = regExp.firstMatch(hint);
    if (match != null && match.groupCount >= 1) {
      final extracted = match.group(1);
      if (extracted != null && extracted.isNotEmpty) {
        return extracted;
      }
    }

    // 2. Fallback: cerca match esatto con gli ID dei cantieri nel workspace
    if (availableTaskIds != null) {
      for (final id in availableTaskIds!) {
        if (hint.contains(id)) {
          return id;
        }
      }
    }
    return null;
  }

  Widget _buildHintTile(
    BuildContext context,
    String hint,
    Color categoryColor, {
    bool isBullet = false,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final taskId = _extractTaskId(hint);

    Widget content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isBullet)
            Text("• ",
                style: TextStyle(
                    color: categoryColor.withValues(alpha: 0.8),
                    fontWeight: FontWeight.bold))
          else
            Icon(Icons.warning_amber_rounded, size: 16, color: categoryColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (taskId != null) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: "Seleziona cantiere $taskId ed apri i dettagli",
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.near_me_rounded,
                      size: 12,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      taskId,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.open_in_new_rounded,
                      size: 12,
                      color: colorScheme.primary,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (taskId != null && onSelectTask != null) {
      return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          hoverColor: colorScheme.primaryContainer.withValues(alpha: 0.25),
          onTap: () => onSelectTask!(taskId),
          child: content,
        ),
      );
    }

    return content;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final Map<String, List<String>> categories = {};
    for (final hint in hints) {
      final lowercase = hint.toLowerCase();
      if (lowercase.contains('capacità') || lowercase.contains('capacita') || lowercase.contains('risors')) {
        categories.putIfAbsent('Capacità e Risorse', () => []).add(hint);
      } else if (lowercase.contains('data') || lowercase.contains('date') || lowercase.contains('scadenz')) {
        categories.putIfAbsent('Date e Scadenze', () => []).add(hint);
      } else if (lowercase.contains('no-gap') || lowercase.contains('vincol') || lowercase.contains('preemption') || lowercase.contains('fiss')) {
        categories.putIfAbsent('Vincoli e Consecutività', () => []).add(hint);
      } else {
        categories.putIfAbsent('Generico / Altro', () => []).add(hint);
      }
    }

    final bool useFlatList = categories.isEmpty ||
        (categories.length == 1 && categories.containsKey('Generico / Altro'));

    IconData getIconForCategory(String category) {
      switch (category) {
        case 'Capacità e Risorse':
          return Icons.bolt_rounded;
        case 'Date e Scadenze':
          return Icons.calendar_month_rounded;
        case 'Vincoli e Consecutività':
          return Icons.lock_rounded;
        default:
          return Icons.warning_amber_rounded;
      }
    }

    Color getColorForCategory(String category) {
      switch (category) {
        case 'Capacità e Risorse':
          return Colors.amber[800]!;
        case 'Date e Scadenze':
          return Colors.blue[700]!;
        case 'Vincoli e Consecutività':
          return Colors.purple[700]!;
        default:
          return colorScheme.error;
      }
    }

    return BaseDialogFrame(
      width: 620,
      onClose: onDismiss,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: colorScheme.error, size: 28),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  "Ottimizzazione impossibile",
                  style: TextStyle(fontFamily: 'Neuropol', fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(right: 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hints.isEmpty)
                    Text(
                      "Il solver non ha trovato una soluzione ammissibile. Prova ad aumentare Nmax, allargare le date o rimuovere vincoli No-Gap.",
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    )
                  else if (useFlatList) ...[
                    Text(
                      "Possibili cause rilevate (fai clic sul cantiere per aprirne i dettagli):",
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ...hints.map((hint) => _buildHintTile(
                          context,
                          hint,
                          colorScheme.error,
                          isBullet: false,
                        )),
                  ] else ...[
                    Text(
                      "Possibili cause rilevate per categoria (fai clic sul cantiere per aprirne i dettagli):",
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ...categories.entries.expand((entry) {
                      final categoryName = entry.key;
                      final categoryHints = entry.value;
                      final icon = getIconForCategory(categoryName);
                      final color = getColorForCategory(categoryName);

                      return [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.0),
                          child: Row(
                            children: [
                              Icon(icon, size: 16, color: color),
                              const SizedBox(width: 8),
                              Text(
                                categoryName,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: color,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ...categoryHints.map((hint) => Padding(
                              padding: const EdgeInsets.only(left: 16.0),
                              child: _buildHintTile(
                                context,
                                hint,
                                color,
                                isBullet: true,
                              ),
                            )),
                        const SizedBox(height: 8),
                      ];
                    }),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onDismiss,
                child: Text(
                  "Chiudi",
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: onRelaxConstraints,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text("Apri Gestione Vincoli"),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
