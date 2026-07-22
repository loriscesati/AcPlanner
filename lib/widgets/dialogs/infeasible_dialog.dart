import 'package:flutter/material.dart';
import '../shared/dialog_frame.dart';

/// Dialog mostrato quando il solver fallisce (stato INFEASIBLE o MODEL_INVALID).
/// Mostra una lista di suggerimenti (hints) se disponibili, altrimenti un messaggio generico.
class InfeasibleDialog extends StatelessWidget {
  final List<String> hints;
  final VoidCallback onRelaxConstraints;
  final VoidCallback onDismiss;

  const InfeasibleDialog({
    super.key,
    required this.hints,
    required this.onRelaxConstraints,
    required this.onDismiss,
  });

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
      width: 580,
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
            constraints: const BoxConstraints(maxHeight: 320),
            child: SingleChildScrollView(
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
                      "Possibili cause rilevate:",
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ...hints.map((hint) => Padding(
                          padding: const EdgeInsets.only(bottom: 8.0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.warning_amber_rounded, size: 14, color: colorScheme.error),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  hint,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )),
                  ] else ...[
                    Text(
                      "Possibili cause rilevate per categoria:",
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
                              padding: const EdgeInsets.only(left: 24.0, bottom: 8.0),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text("• ",
                                      style: TextStyle(
                                          color: color.withValues(alpha: 0.7),
                                          fontWeight: FontWeight.bold)),
                                  Expanded(
                                    child: Text(
                                      hint,
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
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
                child: const Text("Rivedi vincoli"),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
