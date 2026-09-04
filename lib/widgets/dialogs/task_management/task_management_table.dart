import 'package:flutter/material.dart';
import '../../../models/planner_models.dart';
import '../../../state/app_config_state.dart';
import '../../../state/data_state.dart';
import '../../shared/dialog_frame.dart';
import '../../shared/app_notification.dart';
import 'task_table_row.dart';

class TaskManagementTable extends StatelessWidget {
  final List<TaskModel> tasks;
  final ScrollController scrollController;
  final String sortColumn;
  final bool sortAscending;
  final Function(String column) onSort;
  final AppConfigState config;
  final DataState data;

  const TaskManagementTable({
    super.key,
    required this.tasks,
    required this.scrollController,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
    required this.config,
    required this.data,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTableHeader(colorScheme),
          Expanded(
            child: tasks.isEmpty
                ? Container(
                    padding: const EdgeInsets.all(40),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.search_off_rounded,
                          size: 48,
                          color: colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          "Nessun cantiere corrisponde ai criteri di ricerca",
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  )
                : Scrollbar(
                    controller: scrollController,
                    thumbVisibility: true,
                    child: ListView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.only(right: 12.0),
                      itemCount: tasks.length + 1,
                      itemBuilder: (context, index) {
                        if (index == tasks.length) {
                          return _buildRestoreFooter(context);
                        }
                        return TaskTableRow(
                          task: tasks[index],
                          index: index,
                          config: config,
                          data: data,
                          colorScheme: colorScheme,
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableHeader(ColorScheme colorScheme) {
    return Container(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          Expanded(
            flex: 42,
            child: _buildSortableHeader("Nome cantiere", 'id'),
          ),
          Expanded(
            flex: 16,
            child: _buildSortableHeader(
              "Ore Lavoro",
              'duration',
              alignRight: true,
            ),
          ),
          Expanded(
            flex: 17,
            child: _buildSortableHeader(
              "Giornate",
              'working_days',
              alignRight: true,
            ),
          ),
          Expanded(
            flex: 22,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Text(
                "Squadra",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
          ),
          Expanded(flex: 15, child: _buildSortableHeader("Inizio", 'start')),
          Expanded(flex: 15, child: _buildSortableHeader("Scadenza", 'due')),
          Expanded(flex: 11, child: _buildSortableHeader("Tecnici/gg", 'tech')),
          Expanded(
            flex: 12,
            child: Tooltip(
              message:
                  "Indica se il cantiere richiede trasferta. I cantieri in trasferta non possono essere interrotti da chiusure o weekend.",
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    "Trasferta",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 11,
            child: Tooltip(
              message:
                  "Stato del cantiere (Play ▶️ = Attivo / Pause ⏸️ = Stand-by). I cantieri in Stand-by vengono schiariti ed esclusi dai calcoli.",
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    "Stand-by",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 12,
            child: const Text(
              "Azioni",
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSortableHeader(
    String label,
    String column, {
    bool alignRight = false,
  }) {
    final isSelected = sortColumn == column;
    return InkWell(
      onTap: () => onSort(column),
      child: Padding(
        padding: EdgeInsets.only(right: alignRight ? 24 : 0),
        child: Row(
          mainAxisAlignment: alignRight
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 2,
                textAlign: alignRight ? TextAlign.end : TextAlign.start,
              ),
            ),
            const SizedBox(width: 4),
            if (isSelected)
              Icon(
                sortAscending
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 14,
              )
            else
              const Icon(
                Icons.arrow_upward_rounded,
                size: 14,
                color: Colors.transparent,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRestoreFooter(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: TextButton.icon(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: const Icon(Icons.settings_backup_restore_rounded, size: 18),
          label: const Text("Ripristina tutti i cantieri da Excel"),
          onPressed: () {
            AppDialog.show(
              context: context,
              child: BaseDialogFrame(
                width: 520,
                onClose: () => Navigator.pop(context),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Conferma Ripristino",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      "Sei sicuro di voler ripristinare TUTTI i cantieri ai valori originali dell'Excel? Questa azione sovrascriverà le modifiche correnti nella sandbox.",
                      style: TextStyle(height: 1.4),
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
                        FilledButton(
                          onPressed: () {
                            data.restoreOriginalTasks();
                            Navigator.pop(context);
                            AppNotification.showInfo(
                              context,
                              "Tutti i cantieri sono stati ripristinati allo stato iniziale dell'Excel.",
                            );
                          },
                          child: const Text("Ripristina"),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
