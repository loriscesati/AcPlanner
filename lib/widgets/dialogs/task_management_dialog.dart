import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/planner_models.dart';
import '../../state/app_config_state.dart';
import '../../state/data_state.dart';
import 'task_management/hours_cell.dart';
import 'task_management/vector_cell.dart';
import '../shared/dialog_frame.dart';

class TaskManagementDialog extends StatefulWidget {
  const TaskManagementDialog({super.key});

  @override
  State<TaskManagementDialog> createState() => _TaskManagementDialogState();
}

class _TaskManagementDialogState extends State<TaskManagementDialog> {
  String _searchQuery = '';
  String _sortColumn =
      'id'; // 'id', 'duration', 'working_days', 'start', 'due', 'tech'
  bool _sortAscending = true;
  late final ScrollController _scrollController;
  late final DataState _dataState;
  bool _isAutomaticEnabled = true;
  bool _isPerformingAuto = false;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _dataState = context.read<DataState>();
    _dataState.enableSandbox();
    _dataState.addListener(_onDataChanged);
  }

  @override
  void dispose() {
    _dataState.removeListener(_onDataChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onDataChanged() {
    if (!mounted) return;
    if (_isAutomaticEnabled && !_isPerformingAuto) {
      _isPerformingAuto = true;
      final config = context.read<AppConfigState>();
      _runAutomaticOvertimeAllocation(_dataState, config);
      _isPerformingAuto = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigState>();
    final data = context.watch<DataState>();
    final colorScheme = Theme.of(context).colorScheme;

    // 1. Filtra i task
    List<TaskModel> filteredTasks = data.tasks.where((t) {
      final query = _searchQuery.toLowerCase().trim();
      if (query.isEmpty) return true;
      final idMatch = t.id.toLowerCase().contains(query);
      final commessaMatch =
          t.idCommessa?.toLowerCase().contains(query) ?? false;
      final lavorazioneMatch =
          t.idLavorazione?.toLowerCase().contains(query) ?? false;
      return idMatch || commessaMatch || lavorazioneMatch;
    }).toList();

    // 2. Ordina i task
    filteredTasks.sort((a, b) {
      int cmp = 0;
      switch (_sortColumn) {
        case 'id':
          cmp = a.id.toLowerCase().compareTo(b.id.toLowerCase());
          break;
        case 'duration':
          cmp = a.hours.compareTo(b.hours);
          break;
        case 'working_days':
          final defaultA = a.hours < config.hMax ? 1 : 2;
          final defaultB = b.hours < config.hMax ? 1 : 2;
          final workingDaysA =
              a.hours / ((a.nMaxLocalJ ?? defaultA) * config.hMax);
          final workingDaysB =
              b.hours / ((b.nMaxLocalJ ?? defaultB) * config.hMax);
          cmp = workingDaysA.compareTo(workingDaysB);
          break;
        case 'start':
          final startA = a.startDateUserJ ?? '';
          final startB = b.startDateUserJ ?? '';
          cmp = startA.compareTo(startB);
          break;
        case 'due':
          final dueA = a.dueDate ?? '';
          final dueB = b.dueDate ?? '';
          cmp = dueA.compareTo(dueB);
          break;
        case 'tech':
          final defaultA = a.hours < config.hMax ? 1 : 2;
          final defaultB = b.hours < config.hMax ? 1 : 2;
          final techA = a.nMaxLocalJ ?? defaultA;
          final techB = b.nMaxLocalJ ?? defaultB;
          cmp = techA.compareTo(techB);
          break;
      }
      return _sortAscending ? cmp : -cmp;
    });

    // 3. Statistiche e Validazioni Generali
    int totalTasks = data.tasks.length;
    int splitTasks =
        data.tasks
            .where((t) => t.id.endsWith('_A') || t.id.endsWith('_B'))
            .length ~/
        2;
    int manualOverrides = data.tasks
        .where((t) => t.isManualModification)
        .length;
    int invalidCount = 0;

    for (var t in data.tasks) {
      final validation = data.validateTask(t, config);
      if (validation != null) {
        invalidCount++;
      }
    }

    return BaseDialogFrame(
      width: 1250,
      height: 820,
      onSave: () {
        if (data.hasValidationErrors(config)) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "Impossibile salvare: sono presenti errori di validazione nei cantieri.",
              ),
            ),
          );
          return;
        }
        data.applySandbox();
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Modifiche ai cantieri applicate con successo."),
          ),
        );
      },
      onClose: () {
        data.discardSandbox();
        Navigator.pop(context);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(
            colorScheme,
            totalTasks,
            splitTasks,
            manualOverrides,
            invalidCount,
          ),
          const SizedBox(height: 20),
          _buildSearchAndFilters(colorScheme, data, config),
          const SizedBox(height: 20),
          Expanded(
            child: _buildTable(
              context,
              filteredTasks,
              config,
              data,
              colorScheme,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    ColorScheme colorScheme,
    int total,
    int split,
    int manual,
    int invalid,
  ) => Row(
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
                Text(
                  "GESTIONE CANTIERI",
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontFamily: 'Neuropol',
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                    fontSize: 19,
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
                    onTap: () => _showTutorialDialog(context),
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
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildStatCard(
            Icons.workspaces_outline,
            "$total Cantieri",
            colorScheme.primary.withValues(alpha: 0.08),
            colorScheme.primary,
          ),
          const SizedBox(width: 8),
          _buildStatCard(
            Icons.call_split_rounded,
            "$split Divisi",
            Colors.indigo.withValues(alpha: 0.08),
            Colors.indigo,
          ),
          const SizedBox(width: 8),
          _buildStatCard(
            Icons.edit_note_rounded,
            "$manual Modificati",
            Colors.teal.withValues(alpha: 0.08),
            Colors.teal,
          ),
          if (invalid > 0) ...[
            const SizedBox(width: 8),
            _buildStatCard(
              Icons.warning_amber_rounded,
              "$invalid Incompatibili",
              colorScheme.error.withValues(alpha: 0.08),
              colorScheme.error,
            ),
          ],
        ],
      ),
    ],
  );

  Widget _buildStatCard(
    IconData icon,
    String label,
    Color bgColor,
    Color fgColor,
  ) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: bgColor,
      borderRadius: BorderRadius.circular(12),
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
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ],
    ),
  );

  void _runAutomaticOvertimeAllocation(DataState data, AppConfigState config) {
    final double hMax = config.hMax;

    // 1. Perfezionamento orari dei cantieri divisi
    final Set<String> baseTaskIdsToMergeAndSplit = {};
    for (final task in data.tasks) {
      if (task.id.endsWith('_A') || task.id.endsWith('_B')) {
        final baseId = task.id.substring(0, task.id.length - 2);
        baseTaskIdsToMergeAndSplit.add(baseId);
      }
    }

    for (final baseId in baseTaskIdsToMergeAndSplit) {
      final indexA = data.tasks.indexWhere((t) => t.id == '${baseId}_A');
      final indexB = data.tasks.indexWhere((t) => t.id == '${baseId}_B');
      if (indexA != -1 && indexB != -1) {
        final taskA = data.tasks[indexA];
        final taskB = data.tasks[indexB];
        final double wTotal = taskA.hours + taskB.hours;

        final int n = taskA.nMaxLocalJ ?? (wTotal < hMax ? 1 : 2);
        final double h = hMax;
        final double nh = n * h;

        // Dobbiamo trovare un numero x tale per cui x % (n * h) == 0,
        // che tra tutti gli x possibili si avvicini al 50% delle ore totali (wTotal * 0.5)
        final double target = wTotal * 0.5;
        final int kFloor = (target / nh).floor();
        final int kCeil = (target / nh).ceil();

        final double xFloor = kFloor * nh;
        final double xCeil = kCeil * nh;

        double xSelected;
        if (xFloor <= 0) {
          xSelected = xCeil;
        } else if (xCeil >= wTotal) {
          xSelected = xFloor;
        } else {
          final diffFloor = (target - xFloor).abs();
          final diffCeil = (target - xCeil).abs();
          if (diffFloor <= diffCeil) {
            xSelected = xFloor;
          } else {
            xSelected = xCeil;
          }
        }

        // Salvaguardia di sicurezza
        if (xSelected <= 0 || xSelected >= wTotal) {
          xSelected = ((wTotal - 0.1) ~/ nh) * nh;
          if (xSelected <= 0 || xSelected >= wTotal) {
            xSelected = target;
          }
        }

        final double hoursA = xSelected;
        final double hoursB = wTotal - hoursA;

        data.mergeSplitTasks(baseId);
        data.splitTask(baseId, hoursA, hoursB);
      }
    }
  }

  Widget _buildSearchAndFilters(
    ColorScheme colorScheme,
    DataState data,
    AppConfigState config,
  ) => Container(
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
          child: TextField(
            decoration: const InputDecoration(
              hintText: "Cerca cantiere per nome...",
              border: InputBorder.none,
              isDense: true,
              contentPadding: EdgeInsets.symmetric(vertical: 12),
            ),
            style: const TextStyle(fontSize: 15),
            onChanged: (val) => setState(() => _searchQuery = val),
          ),
        ),
        if (_searchQuery.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.clear_rounded, size: 18),
            onPressed: () => setState(() => _searchQuery = ''),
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
                  value: _isAutomaticEnabled,
                  onChanged: (val) {
                    setState(() {
                      _isAutomaticEnabled = val;
                    });
                    if (_isAutomaticEnabled) {
                      _isPerformingAuto = true;
                      _runAutomaticOvertimeAllocation(data, config);
                      _isPerformingAuto = false;
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildTable(
    BuildContext context,
    List<TaskModel> tasks,
    AppConfigState config,
    DataState data,
    ColorScheme colorScheme,
  ) {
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
                    controller: _scrollController,
                    thumbVisibility: true,
                    child: ListView.builder(
                      controller: _scrollController,
                      itemCount: tasks.length + 1,
                      itemBuilder: (context, index) {
                        if (index == tasks.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.settings_backup_restore_rounded,
                                  size: 18,
                                ),
                                label: const Text(
                                  "Ripristina tutti i cantieri da Excel",
                                ),
                                onPressed: () {
                                  AppDialog.show(
                                    context: context,
                                    child: BaseDialogFrame(
                                      width: 520,
                                      onClose: () => Navigator.pop(context),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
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
                                            mainAxisAlignment:
                                                MainAxisAlignment.end,
                                            children: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(context),
                                                child: const Text("Annulla"),
                                              ),
                                              const SizedBox(width: 12),
                                              FilledButton(
                                                onPressed: () {
                                                  data.restoreOriginalTasks();
                                                  Navigator.pop(context);
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    const SnackBar(
                                                      content: Text(
                                                        "Tutti i cantieri sono stati ripristinati allo stato iniziale dell'Excel.",
                                                      ),
                                                    ),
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
                        return _buildTableRow(
                          context,
                          tasks[index],
                          index,
                          config,
                          data,
                          colorScheme,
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
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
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
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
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
    final isSelected = _sortColumn == column;
    return InkWell(
      onTap: () {
        setState(() {
          if (_sortColumn == column) {
            _sortAscending = !_sortAscending;
          } else {
            _sortColumn = column;
            _sortAscending = true;
          }
        });
      },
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
                _sortAscending
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 14,
              )
            else
              Icon(
                Icons.arrow_upward_rounded,
                size: 14,
                color: Colors.transparent,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTableRow(
    BuildContext context,
    TaskModel task,
    int index,
    AppConfigState config,
    DataState data,
    ColorScheme colorScheme,
  ) {
    final isSplit = task.id.endsWith('_A') || task.id.endsWith('_B');
    final isPartA = task.id.endsWith('_A');
    final baseId = isSplit ? task.id.substring(0, task.id.length - 2) : task.id;

    // Validazione
    final errorMsg = data.validateTask(task, config);
    final hasError = errorMsg != null;

    // Cambia il colore del testo se modificato o in errore
    Color rowTextColor = colorScheme.onSurface;
    FontWeight rowFontWeight = FontWeight.normal;
    IconData? indicatorIcon;
    Color? indicatorColor;

    if (hasError) {
      rowTextColor = colorScheme.error;
      rowFontWeight = FontWeight.bold;
      indicatorIcon = Icons.error_rounded;
      indicatorColor = colorScheme.error;
    } else if (task.isManualModification) {
      rowTextColor = colorScheme.onSurface;
      rowFontWeight = FontWeight.normal;
      indicatorIcon = Icons.check_circle_outline_rounded;
      indicatorColor = colorScheme.secondary; // Blue instead of red primary
    }

    final isEven = index % 2 == 0;
    final rowBgColor = isSplit
        ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.1)
        : hasError
        ? colorScheme.errorContainer.withValues(alpha: 0.08)
        : (isEven
              ? colorScheme.onSurface.withValues(alpha: 0.04)
              : Colors.transparent);

    final rowContent = Container(
      decoration: BoxDecoration(
        color: rowBgColor,
        border: Border(
          bottom: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.2),
          ),
        ),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: 20,
        vertical: isSplit ? 12 : 15,
      ),
      child: Row(
        children: [
          Expanded(
            flex: 42,
            child: _buildTaskIdentityCell(
              context,
              task,
              colorScheme,
              rowTextColor,
              rowFontWeight,
              hasError,
              errorMsg,
              isSplit,
              indicatorIcon,
              indicatorColor,
            ),
          ),
          Expanded(
            flex: 16,
            child: _buildTaskHoursCell(
              context,
              task,
              data,
              colorScheme,
              rowTextColor,
              baseId,
              isSplit,
              isPartA,
            ),
          ),
          Expanded(
            flex: 17,
            child: _buildWorkingDaysCell(context, task, config, rowTextColor),
          ),
          Expanded(
            flex: 22,
            child: _buildWorkersVectorCell(context, task, config, rowTextColor),
          ),
          Expanded(
            flex: 15,
            child: _buildTaskDatePicker(
              context,
              task,
              data,
              config,
              colorScheme,
              true,
            ),
          ),
          Expanded(
            flex: 15,
            child: _buildTaskDatePicker(
              context,
              task,
              data,
              config,
              colorScheme,
              false,
            ),
          ),
          Expanded(
            flex: 11,
            child: _buildTaskTechniciansDropdown(context, task, config, data),
          ),
          Expanded(
            flex: 12,
            child: _buildTrasfertaCheckbox(context, task, data, colorScheme),
          ),
          Expanded(
            flex: 11,
            child: _buildStandbyButton(context, task, data, colorScheme),
          ),
          Expanded(
            flex: 12,
            child: _buildTaskActionButtons(
              context,
              task,
              data,
              colorScheme,
              baseId,
              isSplit,
              isPartA,
            ),
          ),
        ],
      ),
    );

    if (task.isStandby) {
      return Opacity(opacity: 0.3, child: rowContent);
    }
    return rowContent;
  }

  Widget _buildTaskIdentityCell(
    BuildContext context,
    TaskModel task,
    ColorScheme colorScheme,
    Color rowTextColor,
    FontWeight rowFontWeight,
    bool hasError,
    String? errorMsg,
    bool isSplit,
    IconData? indicatorIcon,
    Color? indicatorColor,
  ) {
    return Row(
      children: [
        if (isSplit) ...[
          Icon(
            Icons.subdirectory_arrow_right_rounded,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            size: 16,
          ),
          const SizedBox(width: 6),
        ],
        if (indicatorIcon != null) ...[
          Icon(indicatorIcon, color: indicatorColor, size: 16),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                task.id,
                style: TextStyle(
                  fontWeight: rowFontWeight,
                  color: rowTextColor,
                  fontSize: 15,
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
              if (task.idCommessa != null || task.idLavorazione != null)
                Text(
                  "${task.idCommessa ?? 'No Commessa'} • ${task.idLavorazione ?? 'No Lav'}",
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              if (hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    errorMsg!,
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTaskHoursCell(
    BuildContext context,
    TaskModel task,
    DataState data,
    ColorScheme colorScheme,
    Color rowTextColor,
    String baseId,
    bool isSplit,
    bool isPartA,
  ) {
    Widget cellChild;
    if (isSplit) {
      final counterpartId = isPartA ? '${baseId}_B' : '${baseId}_A';
      final counterpartIndex = data.tasks.indexWhere(
        (t) => t.id == counterpartId,
      );
      final counterpart = counterpartIndex != -1
          ? data.tasks[counterpartIndex]
          : task;
      final totalHours =
          task.hours + (counterpart == task ? 0.0 : counterpart.hours);

      cellChild = HoursCell(
        task: task,
        counterpart: counterpart,
        totalHours: totalHours,
        data: data,
        rowTextColor: rowTextColor,
        colorScheme: colorScheme,
        isPartA: isPartA,
      );
    } else {
      cellChild = Text(
        "${task.hours.toStringAsFixed(1)} h",
        style: TextStyle(fontSize: 15, color: rowTextColor),
      );
    }

    return Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 24),
      child: cellChild,
    );
  }

  Widget _buildWorkingDaysCell(
    BuildContext context,
    TaskModel task,
    AppConfigState config,
    Color rowTextColor,
  ) {
    final defaultLimit = task.hours < config.hMax ? 1 : 2;
    final double maxTechs = (task.nMaxLocalJ ?? defaultLimit).toDouble();
    final double divisor = maxTechs * config.hMax;
    final double workingDays = divisor > 0 ? task.hours / divisor : 0.0;

    final rounded = (workingDays * 10).round() / 10;
    final displayStr = rounded % 1 == 0
        ? rounded.toInt().toString()
        : rounded.toStringAsFixed(1);

    final int daysPieni = divisor > 0 ? (task.hours / divisor).floor() : 0;
    final double oreResiduo = divisor > 0
        ? task.hours - (daysPieni * divisor)
        : 0.0;

    // Calcolo del vettore effettivo per estrarre il numero di tecnici dell'ultimo giorno
    final List<int> vector = task.calculateRequiredWorkforceVector(
      hMax: config.hMax,
      overtimeLimit: config.overtimeLimit,
      ignoreCustom: false,
    );
    final List<int> effVector = vector.isNotEmpty ? vector : [task.nTecnici];
    final int lastDayTechs = effVector.isNotEmpty ? effVector.last : 1;

    final double orePerTecnico = lastDayTechs > 0
        ? oreResiduo / lastDayTechs
        : 0.0;

    final excessStr = orePerTecnico % 1 == 0
        ? orePerTecnico.toInt().toString()
        : orePerTecnico.toStringAsFixed(1);

    return Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 24),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            fontSize: 15,
            color: rowTextColor,
            fontWeight: FontWeight.w600,
          ),
          children: [
            TextSpan(text: displayStr),
            TextSpan(
              text: " / $excessStr h",
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(
                  context,
                ).colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                fontWeight: FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkersVectorCell(
    BuildContext context,
    TaskModel task,
    AppConfigState config,
    Color rowTextColor,
  ) {
    final List<int> vector = task.calculateRequiredWorkforceVector(
      hMax: config.hMax,
      overtimeLimit: config.overtimeLimit,
      ignoreCustom: true,
    );

    final List<int> defaultVector = vector.isNotEmpty
        ? vector
        : [task.nTecnici];

    final colorScheme = Theme.of(context).colorScheme;
    final data = context.read<DataState>();

    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: VectorCell(
        task: task,
        defaultVector: defaultVector,
        data: data,
        rowTextColor: rowTextColor,
        colorScheme: colorScheme,
      ),
    );
  }

  Widget _buildTaskDatePicker(
    BuildContext context,
    TaskModel task,
    DataState data,
    AppConfigState config,
    ColorScheme colorScheme,
    bool isStart,
  ) {
    final dateStr = isStart ? task.startDateUserJ : task.dueDate;

    return Row(
      children: [
        Expanded(
          child: TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              alignment: Alignment.centerLeft,
            ),
            onPressed: () async {
              DateTime initialDate = dateStr != null
                  ? DateTime.tryParse(dateStr.split('T')[0]) ??
                        config.referenceMonth
                  : config.referenceMonth;

              final firstDate = DateTime(
                config.referenceMonth.year,
                config.referenceMonth.month,
                1,
              );
              final lastDate = DateTime(
                config.referenceMonth.year,
                config.referenceMonth.month + (isStart ? 1 : 2),
                0,
              );

              // Clamp initialDate within [firstDate, lastDate]
              if (initialDate.isBefore(firstDate)) {
                initialDate = firstDate;
              } else if (initialDate.isAfter(lastDate)) {
                initialDate = lastDate;
              }

              final selected = await showDatePicker(
                context: context,
                initialDate: initialDate,
                firstDate: firstDate,
                lastDate: lastDate,
              );
              if (selected != null) {
                final formattedStr =
                    "${selected.year}-${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')}";

                final bool targetIsFixed = isStart ? true : task.isFixed;
                final int devVal = task.maxDeviationJ ?? 0;
                debugPrint(
                  "[GANTT-UI] task=${task.id} startDate=$formattedStr isFixed=$targetIsFixed maxDeviation=$devVal",
                );

                data.updateTaskProperty(
                  task.id,
                  (t) => isStart
                      ? t.copyWith(
                          startDateUserJ: formattedStr,
                          isFixed: true,
                          isManualModification: true,
                        )
                      : t.copyWith(
                          dueDate: formattedStr,
                          deadlineJ: formattedStr,
                          isManualModification: true,
                        ),
                );
              }
            },
            child: dateStr != null
                ? Text(
                    formatDateString(dateStr),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.primary,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  )
                : Icon(
                    Icons.calendar_today_rounded,
                    size: 18,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                  ),
          ),
        ),
        if (isStart && dateStr != null)
          IconButton(
            icon: const Icon(Icons.clear_rounded, size: 14),
            onPressed: () {
              final String? formattedStr = null;
              final bool targetIsFixed = false;
              final int devVal = task.maxDeviationJ ?? 0;
              assert(
                formattedStr != null
                    ? targetIsFixed == true
                    : targetIsFixed == false,
              );
              debugPrint(
                "[FIXED-START-UI] task=${task.id} startDate=$formattedStr isFixed=$targetIsFixed maxDeviation=$devVal",
              );

              data.updateTaskProperty(
                task.id,
                (t) => t.copyWith(
                  startDateUserJ: null,
                  isFixed: false,
                  isManualModification: true,
                ),
              );
            },
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
      ],
    );
  }

  Widget _buildTaskTechniciansDropdown(
    BuildContext context,
    TaskModel task,
    AppConfigState config,
    DataState data,
  ) {
    final maxTechs = config.nMax;
    final defaultLimit = task.hours < config.hMax ? 1 : 2;
    final int currentVal = task.nMaxLocalJ ?? defaultLimit;
    final colorScheme = Theme.of(context).colorScheme;

    void updateVal(int newVal) {
      final clampedVal = newVal.clamp(1, maxTechs);
      if (clampedVal == currentVal) return;

      final updatedTask = task.copyWith(nMaxLocalJ: clampedVal);
      final List<int> newVector = updatedTask.calculateRequiredWorkforceVector(
        hMax: config.hMax,
        overtimeLimit: config.overtimeLimit,
        ignoreCustom: true,
      );
      final defaultVec = newVector.isNotEmpty ? newVector : [task.nTecnici];

      data.updateTaskProperty(
        task.id,
        (t) => t.copyWith(
          nMaxLocalJ: clampedVal,
          customVector: defaultVec,
          isManualModification: true,
        ),
      );
    }

    final bool canDecrement = currentVal > 1;
    final bool canIncrement = currentVal < maxTechs;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: canDecrement ? () => updateVal(currentVal - 1) : null,
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Icon(
              Icons.remove_rounded,
              size: 15,
              color: canDecrement
                  ? colorScheme.primary
                  : colorScheme.onSurface.withValues(alpha: 0.2),
            ),
          ),
        ),
        const SizedBox(width: 4),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 100),
          transitionBuilder: (Widget child, Animation<double> animation) {
            return ScaleTransition(
              scale: animation,
              child: FadeTransition(opacity: animation, child: child),
            );
          },
          child: Text(
            '$currentVal',
            key: ValueKey<int>(currentVal),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
        ),
        const SizedBox(width: 4),
        InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: canIncrement ? () => updateVal(currentVal + 1) : null,
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Icon(
              Icons.add_rounded,
              size: 15,
              color: canIncrement
                  ? colorScheme.primary
                  : colorScheme.onSurface.withValues(alpha: 0.2),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTrasfertaCheckbox(
    BuildContext context,
    TaskModel task,
    DataState data,
    ColorScheme colorScheme,
  ) {
    final isSplit = task.id.endsWith('_A') || task.id.endsWith('_B');
    // Per gli split task mostriamo il checkbox solo sulla parte A (o task unico)
    // e la parte B eredita il valore dalla parte A
    if (isSplit && task.id.endsWith('_B')) return const SizedBox.shrink();

    final isTrasfertaActive = task.isTrasferta ?? false;

    return Tooltip(
      message: isTrasfertaActive
          ? "Trasferta attiva: il cantiere non può essere interrotto da chiusure o weekend."
          : "Attiva trasferta per impedire interruzioni durante il cantiere.",
      child: Checkbox(
        value: isTrasfertaActive,
        activeColor: Colors.deepOrange,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        onChanged: (val) {
          data.updateTaskProperty(
            task.id,
            (t) => t.copyWith(
              isTrasferta: val ?? false,
              isManualModification: true,
            ),
          );
        },
      ),
    );
  }

  Widget _buildStandbyButton(
    BuildContext context,
    TaskModel task,
    DataState data,
    ColorScheme colorScheme,
  ) {
    final isStandby = task.isStandby;

    return Tooltip(
      message: isStandby
          ? "Cantiere in Stand-by (Pausa ⏸️). Clicca per attivare (Play ▶️)."
          : "Cantiere Attivo (Play ▶️). Clicca per mettere in Stand-by (Pausa ⏸️).",
      child: IconButton(
        icon: Icon(
          isStandby
              ? Icons.pause_circle_filled_rounded
              : Icons.play_circle_fill_rounded,
          color: isStandby ? Colors.amber.shade700 : Colors.green.shade600,
          size: 22,
        ),
        onPressed: () {
          data.updateTaskProperty(
            task.id,
            (t) =>
                t.copyWith(isStandby: !isStandby, isManualModification: true),
          );
        },
      ),
    );
  }

  Widget _buildTaskActionButtons(
    BuildContext context,
    TaskModel task,
    DataState data,
    ColorScheme colorScheme,
    String baseId,
    bool isSplit,
    bool isPartA,
  ) {
    if (isSplit) {
      if (isPartA) {
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => data.mergeSplitTasks(baseId),
            icon: const Icon(Icons.merge_type_rounded, size: 14),
            label: const Text(
              "UNISCI",
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              visualDensity: VisualDensity.compact,
              foregroundColor: colorScheme.secondary,
              side: BorderSide(
                color: colorScheme.secondary.withValues(alpha: 0.4),
                width: 1.0,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    } else {
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: () {
            final half = (task.hours / 2.0);
            final hoursA = (half * 2.0).round() / 2.0;
            final hoursB = task.hours - hoursA;
            data.splitTask(task.id, hoursA, hoursB);
          },
          icon: const Icon(Icons.content_cut_rounded, size: 14),
          label: const Text(
            "DIVIDI",
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
          ),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            visualDensity: VisualDensity.compact,
            foregroundColor: colorScheme.primary,
            side: BorderSide(
              color: colorScheme.primary.withValues(alpha: 0.4),
              width: 1.0,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      );
    }
  }

  String formatDateString(String isoStr) {
    try {
      final dt = DateTime.parse(isoStr.split('T')[0]);
      return "${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}";
    } catch (_) {
      return isoStr;
    }
  }

  void _showTutorialDialog(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    AppDialog.show(
      context: context,
      child: BaseDialogFrame(
        width: 600,
        height: 550,
        onSave: null,
        onClose: () => Navigator.pop(context),
        child: Container(
          width: 600,
          constraints: const BoxConstraints(maxHeight: 460),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.help_outline_rounded,
                    color: colorScheme.primary,
                    size: 26,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    "GUIDA VINCOLI OPERATIVI",
                    style: TextStyle(
                      fontFamily: 'Neuropol',
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                      fontSize: 19,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                "Usa questa schermata per definire i vincoli che l'algoritmo rispetterà durante la pianificazione mensile. Ogni cantiere può essere configurato indipendentemente.",
                style: TextStyle(fontSize: 14, height: 1.5),
              ),
              const SizedBox(height: 20),
              const Text(
                "SIGNIFICATO DELLE COLONNE",
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  letterSpacing: 0.5,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    _buildTutorialItem(
                      "Nome cantiere",
                      "Codice identificativo del cantiere con commessa e lavorazione associata. I cantieri suddivisi in due fasi mostrano i suffissi _A e _B.",
                    ),
                    _buildTutorialItem(
                      "Ore Lavoro",
                      "Ore totali stimate per completare il cantiere. Per i cantieri suddivisi, clicca sul valore della parte _A per impostare manualmente la quota ore; la parte _B riceverà le ore rimanenti.",
                    ),
                    _buildTutorialItem(
                      "Giornate",
                      "Numero stimato di giornate lavorative, calcolato dividendo le ore totali per la capacità giornaliera della squadra. Il valore a destra indica le ore previste per l'ultimo giorno per singolo tecnico.",
                    ),
                    _buildTutorialItem(
                      "Squadra",
                      "Composizione dei tecnici per ogni giornata di lavoro, espressa come vettore (es. [2, 2, 1] = due giorni interi da 2 tecnici + un giorno da 1). Modifica i valori direttamente nel campo testo, separandoli con virgole.",
                    ),
                    _buildTutorialItem(
                      "Inizio",
                      "Data di inizio forzata: l'algoritmo avvierà il cantiere esattamente in quel giorno. Lascia vuoto per lasciare libera la pianificazione.",
                    ),
                    _buildTutorialItem(
                      "Scadenza",
                      "Data limite entro cui il cantiere deve essere completato. L'algoritmo garantisce il rispetto di questa scadenza, segnalando eventuali conflitti.",
                    ),
                    _buildTutorialItem(
                      "Tecnici/gg",
                      "Numero massimo di tecnici impiegabili nello stesso giorno su questo cantiere. Utile per rispettare vincoli di sicurezza o di spazio fisico sul sito.",
                    ),
                    _buildTutorialItem(
                      "Azioni (Dividi / Unisci)",
                      "Dividi un cantiere in due blocchi separati per pianificarli in periodi diversi del mese. Una volta diviso, usa Unisci per ripristinarlo come cantiere unico.",
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      "CODICI COLORE DEL VETTORE SQUADRA",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        letterSpacing: 0.5,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildColorTutorialItem(
                      "Neutro / Standard (Grigio Scuro)",
                      "Composizione della squadra standard senza l'uso di straordinari né personale in eccesso.",
                      colorScheme.onSurface,
                    ),
                    _buildColorTutorialItem(
                      "Blu (Squadra allargata)",
                      "Impostati più tecnici contemporanei rispetto alla stima teorica dell'algoritmo.",
                      colorScheme.secondary,
                    ),
                    _buildColorTutorialItem(
                      "Arancione (Straordinari)",
                      "Impostati meno tecnici rispetto al teorico, implicando l'uso di straordinari per completare le ore.",
                      const Color(0xFFE65100),
                    ),
                    _buildColorTutorialItem(
                      "Rosso (Errore di riga)",
                      "Viene evidenziato quando i vincoli del cantiere sono incoerenti (es. la data di inizio supera la data di scadenza).",
                      colorScheme.error,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialItem(String title, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "• $title",
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              description,
              style: const TextStyle(
                fontSize: 13,
                height: 1.3,
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorTutorialItem(
    String label,
    String description,
    Color color,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.only(top: 2, right: 10),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.black87,
                  height: 1.3,
                ),
                children: [
                  TextSpan(
                    text: "$label: ",
                    style: TextStyle(fontWeight: FontWeight.bold, color: color),
                  ),
                  TextSpan(text: description),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
