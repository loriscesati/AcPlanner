import 'package:flutter/material.dart';
import '../../models/import_diff_model.dart';
import '../shared/dialog_frame.dart';

/// Dialog per l'anteprima comparativa ed il confronto (Diff) prima di applicare un file Excel/CSV.
class ImportDiffDialog extends StatefulWidget {
  final ImportDiffResult diff;
  final String fileName;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  const ImportDiffDialog({
    super.key,
    required this.diff,
    required this.fileName,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  State<ImportDiffDialog> createState() => _ImportDiffDialogState();
}

class _ImportDiffDialogState extends State<ImportDiffDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Widget _buildSummaryCard(
    BuildContext context, {
    required String title,
    required int count,
    required Color color,
    required IconData icon,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  count.toString(),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemTile(BuildContext context, TaskDiffItem item) {
    final colorScheme = Theme.of(context).colorScheme;

    Color badgeColor;
    String badgeText;
    IconData badgeIcon;

    switch (item.status) {
      case TaskDiffStatus.newTasks:
        badgeColor = const Color(0xFF2E7D32);
        badgeText = "NUOVO";
        badgeIcon = Icons.add_circle_outline_rounded;
        break;
      case TaskDiffStatus.modified:
        badgeColor = Colors.amber[800]!;
        badgeText = "MODIFICATO";
        badgeIcon = Icons.edit_note_rounded;
        break;
      case TaskDiffStatus.removed:
        badgeColor = colorScheme.error;
        badgeText = "RIMOSSO DAL FILE";
        badgeIcon = Icons.remove_circle_outline_rounded;
        break;
      case TaskDiffStatus.unchanged:
        badgeColor = Colors.grey[600]!;
        badgeText = "INVARIATO";
        badgeIcon = Icons.check_circle_outline_rounded;
        break;
    }

    final task = item.task;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: badgeColor.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(badgeIcon, size: 12, color: badgeColor),
                    const SizedBox(width: 4),
                    Text(
                      badgeText,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: badgeColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                task.id,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              if (task.idCommessa != null && task.idCommessa!.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  "(${task.idCommessa})",
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const Spacer(),
              Text(
                "${task.wJ.toStringAsFixed(1)}h",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          if (item.changedFields.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: item.changedFields.map((change) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    change,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Colors.amber[900],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildListForStatus(List<TaskDiffItem> items) {
    if (items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24.0),
          child: Text(
            "Nessun cantiere in questa categoria.",
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: items.length,
      padding: const EdgeInsets.only(top: 8, right: 4),
      itemBuilder: (context, index) => _buildItemTile(context, items[index]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final diff = widget.diff;

    return BaseDialogFrame(
      width: 680,
      onClose: widget.onCancel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.compare_arrows_rounded, color: colorScheme.primary, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Anteprima Importazione File",
                      style: TextStyle(
                        fontFamily: 'Neuropol',
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      "File: ${widget.fileName} (${diff.totalIncoming} cantieri)",
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Cards riassuntive Delta
          Row(
            children: [
              _buildSummaryCard(
                context,
                title: "Nuovi",
                count: diff.countNew,
                color: const Color(0xFF2E7D32),
                icon: Icons.add_circle_outline_rounded,
              ),
              const SizedBox(width: 8),
              _buildSummaryCard(
                context,
                title: "Modificati",
                count: diff.countModified,
                color: Colors.amber[800]!,
                icon: Icons.edit_note_rounded,
              ),
              const SizedBox(width: 8),
              _buildSummaryCard(
                context,
                title: "Rimossi",
                count: diff.countRemoved,
                color: colorScheme.error,
                icon: Icons.remove_circle_outline_rounded,
              ),
              const SizedBox(width: 8),
              _buildSummaryCard(
                context,
                title: "Invariati",
                count: diff.countUnchanged,
                color: Colors.grey[700]!,
                icon: Icons.check_circle_outline_rounded,
              ),
            ],
          ),

          const SizedBox(height: 16),

          TabBar(
            controller: _tabController,
            isScrollable: false,
            labelColor: colorScheme.primary,
            unselectedLabelColor: colorScheme.onSurfaceVariant,
            indicatorColor: colorScheme.primary,
            tabs: [
              Tab(text: "Modificati (${diff.countModified})"),
              Tab(text: "Nuovi (${diff.countNew})"),
              Tab(text: "Rimossi (${diff.countRemoved})"),
              Tab(text: "Invariati (${diff.countUnchanged})"),
            ],
          ),

          SizedBox(
            height: 260,
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildListForStatus(diff.modifiedItems),
                _buildListForStatus(diff.newItems),
                _buildListForStatus(diff.removedItems),
                _buildListForStatus(diff.unchangedItems),
              ],
            ),
          ),

          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: widget.onCancel,
                child: Text(
                  "Annulla",
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: widget.onConfirm,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text("Conferma ed Importa"),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
