import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/planner_models.dart';
import '../../models/task_validation_model.dart';
import '../../state/app_config_state.dart';
import '../../state/data_state.dart';
import '../shared/dialog_frame.dart';
import '../shared/app_notification.dart';
import 'task_management/task_management_header.dart';
import 'task_management/task_management_table.dart';

class TaskManagementDialog extends StatefulWidget {
  const TaskManagementDialog({super.key});

  @override
  State<TaskManagementDialog> createState() => _TaskManagementDialogState();
}

class _TaskManagementDialogState extends State<TaskManagementDialog> {
  String _searchQuery = '';
  String _categoryFilter = 'all'; // 'all', 'split', 'manual', 'invalid'
  String _sortColumn = 'id';
  bool _sortAscending = true;
  late final ScrollController _scrollController;
  late final FocusNode _searchFocusNode;
  late final DataState _dataState;
  bool _isAutomaticEnabled = true;
  bool _isPerformingAuto = false;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _searchFocusNode = FocusNode();
    _dataState = context.read<DataState>();
    _dataState.enableSandbox();
    _dataState.addListener(_onDataChanged);
  }

  @override
  void dispose() {
    _dataState.removeListener(_onDataChanged);
    _searchFocusNode.dispose();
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

  void _runAutomaticOvertimeAllocation(DataState data, AppConfigState config) {
    final double hMax = config.hMax;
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

        final int n = taskA.effectiveNMaxLocal(hMax);
        final double h = hMax;
        final double nh = n * h;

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

  void _handleSort(String column) {
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending = true;
      }
    });
  }

  void _handleClose(
    BuildContext context,
    DataState data,
    ColorScheme colorScheme,
  ) {
    if (data.hasSandboxChanges) {
      AppDialog.show(
        context: context,
        child: BaseDialogFrame(
          width: 500,
          onClose: () => Navigator.pop(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DialogHeader(
                icon: Icons.warning_amber_rounded,
                title: "Scartare le modifiche?",
                headerColor: colorScheme.error,
              ),
              const SizedBox(height: 16),
              const Text(
                "Sono presenti modifiche non salvate nella Gestione Cantieri. Vuoi scartare le modifiche effettuate o tornare alla gestione?",
                style: TextStyle(height: 1.4, fontSize: 14),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text("Torna indietro"),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.error,
                    ),
                    onPressed: () {
                      Navigator.pop(context);
                      data.discardSandbox();
                      Navigator.pop(context);
                    },
                    child: const Text("Scarta modifiche"),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    } else {
      data.discardSandbox();
      Navigator.pop(context);
    }
  }

  void _handleSave(
    BuildContext context,
    DataState data,
    AppConfigState config,
    ColorScheme colorScheme,
  ) {
    final validationResults = data.evaluateAllTaskConstraints(config);
    final hardErrors =
        validationResults.values.where((s) => s.isHardError).toList();
    final softWarnings =
        validationResults.values.where((s) => s.isSoftWarning).toList();

    if (hardErrors.isNotEmpty) {
      AppDialog.show(
        context: context,
        child: BaseDialogFrame(
          width: 520,
          onClose: () => Navigator.pop(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DialogHeader(
                icon: Icons.error_outline_rounded,
                title: "Impossibile Salvare (${hardErrors.length} Errori Bloccanti)",
                headerColor: colorScheme.error,
              ),
              const SizedBox(height: 16),
              const Text(
                "Sono presenti errori di capacità o date che impediscono la risoluzione matematica da parte del solver OR-Tools:",
                style: TextStyle(height: 1.4, fontSize: 13),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: hardErrors.map((err) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colorScheme.errorContainer.withValues(
                              alpha: 0.15,
                            ),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: colorScheme.error.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            "• ${err.message}",
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text("Modifica Cantieri"),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      return;
    }

    if (softWarnings.isNotEmpty) {
      AppDialog.show(
        context: context,
        child: BaseDialogFrame(
          width: 520,
          onClose: () => Navigator.pop(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DialogHeader(
                icon: Icons.warning_amber_rounded,
                title: "Avviso di Frammentazione",
                headerColor: Colors.amber.shade900,
              ),
              const SizedBox(height: 16),
              Text(
                "Tutti i vincoli hard sono rispettati. Tuttavia, per ${softWarnings.length} cantieri il solver sarà costretto a frammentare l'esecuzione in più blocchi distanziati perché alcuni giorni successivi risultano già saturi.",
                style: const TextStyle(height: 1.4, fontSize: 13),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text("Modifica Cantieri"),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () {
                      AppNotification.showSuccess(
                        context,
                        "Modifiche ai cantieri applicate con successo.",
                      );
                      Navigator.pop(context);
                      data.applySandbox();
                      Navigator.pop(context);
                    },
                    child: const Text("Procedi Comunque"),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      return;
    }

    AppNotification.showSuccess(
      context,
      "Modifiche ai cantieri applicate con successo.",
    );
    data.applySandbox();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigState>();
    final data = context.watch<DataState>();
    final colorScheme = Theme.of(context).colorScheme;

    final allValidation = data.evaluateAllTaskConstraints(config);

    // 1. Filtra i task per Categoria e Ricerca
    final List<TaskModel> filteredTasks = data.tasks.where((t) {
      // Filtro per Categoria (Stat Cards)
      if (_categoryFilter == 'split' && !(t.id.endsWith('_A') || t.id.endsWith('_B'))) {
        return false;
      }
      if (_categoryFilter == 'manual' && !t.isManualModification) {
        return false;
      }
      if (_categoryFilter == 'invalid') {
        final status = allValidation[t.id] ?? TaskValidationStatus.ok;
        if (status.isOk) return false;
      }

      // Filtro per testo (Ricerca)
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
          final defaultA = a.effectiveNMaxLocal(config.hMax);
          final defaultB = b.effectiveNMaxLocal(config.hMax);
          final workingDaysA = a.hours / (defaultA * config.hMax);
          final workingDaysB = b.hours / (defaultB * config.hMax);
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
          final techA = a.effectiveNMaxLocal(config.hMax);
          final techB = b.effectiveNMaxLocal(config.hMax);
          cmp = techA.compareTo(techB);
          break;
      }
      return _sortAscending ? cmp : -cmp;
    });

    // 3. Statistiche e Validazioni Generali
    final int totalTasks = data.tasks.length;
    final int splitTasks =
        data.tasks.where((t) => t.id.endsWith('_A') || t.id.endsWith('_B')).length ~/ 2;
    final int manualOverrides =
        data.tasks.where((t) => t.isManualModification).length;
    final int invalidCount =
        allValidation.values.where((s) => !s.isOk).length;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _searchFocusNode.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () {
          _searchFocusNode.requestFocus();
        },
      },
      child: BaseDialogFrame(
        width: 1250,
        height: 820,
        onSave: () => _handleSave(context, data, config, colorScheme),
        onClose: () => _handleClose(context, data, colorScheme),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TaskManagementHeader(
              totalTasks: totalTasks,
              splitTasks: splitTasks,
              manualOverrides: manualOverrides,
              invalidCount: invalidCount,
              searchQuery: _searchQuery,
              onSearchChanged: (val) => setState(() => _searchQuery = val),
              isAutomaticEnabled: _isAutomaticEnabled,
              onAutomaticToggleChanged: (val) {
                setState(() => _isAutomaticEnabled = val);
                if (_isAutomaticEnabled) {
                  _isPerformingAuto = true;
                  _runAutomaticOvertimeAllocation(data, config);
                  _isPerformingAuto = false;
                }
              },
              categoryFilter: _categoryFilter,
              onCategoryFilterChanged: (cat) => setState(() => _categoryFilter = cat),
              searchFocusNode: _searchFocusNode,
            ),
            const SizedBox(height: 20),
            Expanded(
              child: TaskManagementTable(
                tasks: filteredTasks,
                scrollController: _scrollController,
                sortColumn: _sortColumn,
                sortAscending: _sortAscending,
                onSort: _handleSort,
                config: config,
                data: data,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
