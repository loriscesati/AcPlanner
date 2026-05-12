import 'package:flutter/material.dart';
import '../core/app_logger.dart';
import 'package:flutter/services.dart';

enum DndConfirmMode { hard, soft }

class DndConfirmResult {
  final String taskId;
  final DateTime targetDate;
  final DndConfirmMode mode;

  DndConfirmResult({
    required this.taskId,
    required this.targetDate,
    required this.mode,
  });
}

class DndConfirmDialog extends StatelessWidget {
  final String taskId;
  final DateTime targetDate;

  const DndConfirmDialog({
    super.key,
    required this.taskId,
    required this.targetDate,
  });

  @override
  Widget build(BuildContext context) {
    final cleanName = taskId.replaceAll(RegExp(r'_[AB]$'), '');
    final dateStr =
        "${targetDate.day.toString().padLeft(2, '0')}/${targetDate.month.toString().padLeft(2, '0')}/${targetDate.year}";
    final isSplit = taskId.contains(RegExp(r'_[AB]$'));
    final segment = taskId.endsWith('_A')
        ? 'A'
        : (taskId.endsWith('_B') ? 'B' : '');

    AppLogger.info(
      'DND',
      '[DND_DIALOG_OPEN] taskId=$taskId targetDate=${targetDate.toIso8601String().split('T')[0]} isSplit=$isSplit',
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        // Gestione manuale Escape o back button -> Annulla
        AppLogger.info(
          'DND',
          '[DND_DIALOG_ACTION] action=cancel taskId=$taskId targetDate=${targetDate.toIso8601String().split('T')[0]}',
        );
        Navigator.pop(context, null);
      },
      child: KeyboardListener(
        focusNode: FocusNode()..requestFocus(),
        onKeyEvent: (event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            AppLogger.info(
              'DND',
              '[DND_DIALOG_ACTION] action=cancel taskId=$taskId targetDate=${targetDate.toIso8601String().split('T')[0]}',
            );
            Navigator.pop(context, null);
          }
        },
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
          title: Text(
            "Sposta $cleanName al $dateStr?",
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isSplit) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.amber,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          "⚠️ Stai spostando solo il segmento $segment. L'altro segmento non viene modificato.",
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.amber[900],
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],
              Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message:
                          "Il cantiere inizierà esattamente in questa data. Il solver non potrà anticiparlo né posticiparlo.",
                      child: ElevatedButton.icon(
                        onPressed: () {
                          AppLogger.info(
                            'DND',
                            '[DND_DIALOG_ACTION] action=fissa taskId=$taskId targetDate=${targetDate.toIso8601String().split('T')[0]}',
                          );
                          Navigator.pop(
                            context,
                            DndConfirmResult(
                              taskId: taskId,
                              targetDate: targetDate,
                              mode: DndConfirmMode.hard,
                            ),
                          );
                        },
                        icon: const Icon(Icons.lock_outline, size: 18),
                        label: const Text("🔒 Fissa"),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Tooltip(
                      message:
                          "Il solver preferirà questa data ma potrà scostarsene se necessario.",
                      child: OutlinedButton.icon(
                        onPressed: () {
                          AppLogger.info(
                            'DND',
                            '[DND_DIALOG_ACTION] action=mobile taskId=$taskId targetDate=${targetDate.toIso8601String().split('T')[0]}',
                          );
                          Navigator.pop(
                            context,
                            DndConfirmResult(
                              taskId: taskId,
                              targetDate: targetDate,
                              mode: DndConfirmMode.soft,
                            ),
                          );
                        },
                        icon: const Icon(Icons.push_pin_outlined, size: 18),
                        label: const Text("📌 Mobile"),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Center(
                child: TextButton(
                  onPressed: () {
                    AppLogger.info(
                      'DND',
                      '[DND_DIALOG_ACTION] action=cancel taskId=$taskId targetDate=${targetDate.toIso8601String().split('T')[0]}',
                    );
                    Navigator.pop(context, null);
                  },
                  child: const Text(
                    "Annulla",
                    style: TextStyle(
                      fontSize: 13,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
