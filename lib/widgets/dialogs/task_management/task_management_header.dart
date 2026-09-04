import 'package:flutter/material.dart';
import 'task_constraints_guide_dialog.dart';

class TaskManagementHeader extends StatelessWidget {
  final int totalTasks;
  final int splitTasks;
  final int manualOverrides;
  final int invalidCount;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final bool isAutomaticEnabled;
  final ValueChanged<bool> onAutomaticToggleChanged;
  final String categoryFilter;
  final ValueChanged<String> onCategoryFilterChanged;
  final FocusNode? searchFocusNode;

  const TaskManagementHeader({
    super.key,
    required this.totalTasks,
    required this.splitTasks,
    required this.manualOverrides,
    required this.invalidCount,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.isAutomaticEnabled,
    required this.onAutomaticToggleChanged,
    required this.categoryFilter,
    required this.onCategoryFilterChanged,
    this.searchFocusNode,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isCompact = constraints.maxWidth < 680;

        final statCards = [
          _buildStatCard(
            Icons.workspaces_outline,
            "$totalTasks Cantieri",
            colorScheme.primary.withValues(alpha: categoryFilter == 'all' ? 0.2 : 0.08),
            colorScheme.primary,
            isActive: categoryFilter == 'all',
            onTap: () => onCategoryFilterChanged('all'),
          ),
          _buildStatCard(
            Icons.call_split_rounded,
            "$splitTasks Divisi",
            Colors.indigo.withValues(alpha: categoryFilter == 'split' ? 0.25 : 0.08),
            Colors.indigo,
            isActive: categoryFilter == 'split',
            onTap: () => onCategoryFilterChanged(categoryFilter == 'split' ? 'all' : 'split'),
          ),
          _buildStatCard(
            Icons.edit_note_rounded,
            "$manualOverrides Modificati",
            Colors.teal.withValues(alpha: categoryFilter == 'manual' ? 0.25 : 0.08),
            Colors.teal,
            isActive: categoryFilter == 'manual',
            onTap: () => onCategoryFilterChanged(categoryFilter == 'manual' ? 'all' : 'manual'),
          ),
          if (invalidCount > 0)
            _buildStatCard(
              Icons.warning_amber_rounded,
              "$invalidCount Incompatibili",
              colorScheme.error.withValues(alpha: categoryFilter == 'invalid' ? 0.25 : 0.08),
              colorScheme.error,
              isActive: categoryFilter == 'invalid',
              onTap: () => onCategoryFilterChanged(categoryFilter == 'invalid' ? 'all' : 'invalid'),
            ),
        ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isCompact) ...[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.assignment_rounded,
                        color: colorScheme.primary,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          "GESTIONE CANTIERI",
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                fontFamily: 'Neuropol',
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.5,
                                fontSize: 19,
                              ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        "Configura vincoli operativi",
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: "Clicca per visualizzare la guida dei vincoli",
                        child: InkWell(
                          onTap: () => TaskConstraintsGuideDialog.show(context),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.all(4.0),
                            child: Icon(
                              Icons.help_outline_rounded,
                              size: 16,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: statCards,
              ),
            ] else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.assignment_rounded,
                              color: colorScheme.primary,
                              size: 26,
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                "GESTIONE CANTIERI",
                                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                      fontFamily: 'Neuropol',
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -0.5,
                                      fontSize: 19,
                                    ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Text(
                              "Configura vincoli operativi",
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(width: 6),
                            Tooltip(
                              message: "Clicca per visualizzare la guida dei vincoli",
                              child: InkWell(
                                onTap: () => TaskConstraintsGuideDialog.show(context),
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.all(4.0),
                                  child: Icon(
                                    Icons.help_outline_rounded,
                                    size: 16,
                                    color: colorScheme.primary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: statCards,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            _buildSearchAndFilters(colorScheme),
          ],
        );
      },
    );
  }

  Widget _buildStatCard(
    IconData icon,
    String label,
    Color bgColor,
    Color fgColor, {
    bool isActive = false,
    VoidCallback? onTap,
  }) =>
      Tooltip(
        message: isActive ? "Filtro attivo (clicca per disattivare)" : "Filtra cantieri per questa categoria",
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isActive ? fgColor : fgColor.withValues(alpha: 0.2),
                width: isActive ? 1.8 : 1.0,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: fgColor, size: 16),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: fgColor,
                    fontWeight: isActive ? FontWeight.w900 : FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildSearchAndFilters(ColorScheme colorScheme) => Container(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(
              Icons.search_rounded,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                focusNode: searchFocusNode,
                initialValue: searchQuery,
                decoration: const InputDecoration(
                  hintText: "Cerca cantiere per nome, commessa o lavorazione (Ctrl + F)...",
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 12),
                ),
                style: const TextStyle(fontSize: 15),
                onChanged: onSearchChanged,
              ),
            ),
            if (searchQuery.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.clear_rounded, size: 18),
                onPressed: () => onSearchChanged(''),
              ),
            const SizedBox(width: 4),
            Container(
              width: 1.2,
              height: 20,
              color: colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: "Abilita ottimizzazione automatica straordinari e tecnici",
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    "Auto-Ottimizza",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Transform.scale(
                    scale: 0.8,
                    child: Switch(
                      value: isAutomaticEnabled,
                      onChanged: onAutomaticToggleChanged,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}
