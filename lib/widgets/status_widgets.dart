import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/solver_state.dart';

class ErrorCard extends StatefulWidget {
  final String errorMessage;
  final VoidCallback? onRecoverResult;

  const ErrorCard({
    super.key,
    required this.errorMessage,
    this.onRecoverResult,
  });

  @override
  State<ErrorCard> createState() => _ErrorCardState();
}

class _ErrorCardState extends State<ErrorCard> {
  bool _isRecovering = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.error.withValues(alpha: 0.2)),
        boxShadow: [
          BoxShadow(color: colorScheme.error.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 6,
                color: colorScheme.error,
              ),
              const SizedBox(width: 16),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Icon(Icons.warning_amber_rounded, color: colorScheme.error, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "ERRORE DI VALIDAZIONE DATI",
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1,
                          color: colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.errorMessage,
                        style: TextStyle(
                          color: colorScheme.onErrorContainer,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "L'ottimizzazione è disabilitata finché il file non viene corretto.",
                        style: TextStyle(
                          color: colorScheme.error.withValues(alpha: 0.7),
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                      if (widget.onRecoverResult != null) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _isRecovering
                              ? null
                              : () async {
                                  setState(() => _isRecovering = true);
                                  try {
                                    widget.onRecoverResult!();
                                  } finally {
                                    if (mounted) {
                                      setState(() => _isRecovering = false);
                                    }
                                  }
                                },
                          icon: _isRecovering
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text(
                            "Verifica risultato",
                            semanticsLabel: "Verifica risultato",
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colorScheme.error,
                            side: BorderSide(color: colorScheme.error.withValues(alpha: 0.5)),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  Provider.of<SolverState>(context, listen: false).setLastError(null);
                },
                icon: Icon(Icons.close_rounded, size: 20, color: colorScheme.error.withValues(alpha: 0.4)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

