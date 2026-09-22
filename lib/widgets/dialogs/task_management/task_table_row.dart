import 'package:flutter/material.dart';
import '../../../models/planner_models.dart';
import '../../../models/task_validation_model.dart';
import '../../../state/app_config_state.dart';
import '../../../state/data_state.dart';
import '../../shared/dialog_frame.dart';
import 'hours_cell.dart';
import 'vector_cell.dart';

class TaskTableRow extends StatelessWidget {
  final TaskModel task;
  final int index;
  final AppConfigState config;
  final DataState data;
  final ColorScheme colorScheme;

  const TaskTableRow({
    super.key,
    required this.task,
    required this.index,
    required this.config,
    required this.data,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    final isSplit = task.id.endsWith('_A') || task.id.endsWith('_B');
    final isPartA = task.id.endsWith('_A');
    final baseId = isSplit ? task.id.substring(0, task.id.length - 2) : task.id;

    // Validazione avanzata a 2 livelli (Hard/Soft)
    final status = data.validateTaskDetailed(task, config);
    final hasError = status.isHardError;
    final hasWarning = status.isSoftWarning;
    final errorMsg = status.message;

    Color rowTextColor = colorScheme.onSurface;
    FontWeight rowFontWeight = FontWeight.normal;
    IconData? indicatorIcon;
    Color? indicatorColor;

    if (hasError) {
      rowTextColor = colorScheme.error;
      rowFontWeight = FontWeight.bold;
      indicatorIcon = Icons.error_outline_rounded;
      indicatorColor = colorScheme.error;
    } else if (hasWarning) {
      indicatorIcon = Icons.warning_amber_rounded;
      indicatorColor = Colors.amber.shade800;
    } else if (task.isManualModification) {
      rowTextColor = colorScheme.onSurface;
      rowFontWeight = FontWeight.normal;
      indicatorIcon = Icons.check_circle_outline_rounded;
      indicatorColor = colorScheme.secondary;
    }

    final canBeSplit = task.canBeSplit(
      config.nMax,
      config.hMax,
      config.overtimeLimit,
      data.tasks,
      data.modifiers,
    );

    final isEven = index % 2 == 0;
    final rowBgColor = isSplit
        ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.1)
        : hasError
        ? colorScheme.errorContainer.withValues(alpha: 0.08)
        : canBeSplit
        ? Colors.amber.withValues(alpha: 0.15)
        : hasWarning
        ? Colors.amber.withValues(alpha: 0.05)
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
              status,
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
    TaskValidationStatus status,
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
          Tooltip(
            message: status.isOk
                ? "Modificato manualmente"
                : (status.message ?? ""),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: status.isOk
                  ? null
                  : () => _showDiagnosticsPopover(context, task, status, data),
              child: Padding(
                padding: const EdgeInsets.all(2.0),
                child: Icon(indicatorIcon, color: indicatorColor, size: 16),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      task.id,
                      style: TextStyle(
                        fontWeight: rowFontWeight,
                        color: rowTextColor,
                        fontSize: 15,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                  if (task.isFixed || task.preemptionLock) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: task.isFixed
                          ? "Data fissa"
                          : "Cantiere bloccato",
                      child: Icon(
                        Icons.lock_rounded,
                        size: 13,
                        color: colorScheme.primary,
                      ),
                    ),
                  ],
                ],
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
              if (hasError && errorMsg != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    errorMsg,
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

  void _showDiagnosticsPopover(
    BuildContext context,
    TaskModel task,
    TaskValidationStatus status,
    DataState data,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final isHard = status.isHardError;

    AppDialog.show(
      context: context,
      child: BaseDialogFrame(
        width: 480,
        onClose: () => Navigator.pop(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isHard
                      ? Icons.error_outline_rounded
                      : Icons.warning_amber_rounded,
                  color: isHard ? colorScheme.error : Colors.amber.shade800,
                  size: 24,
                ),
                const SizedBox(width: 10),
                Text(
                  isHard
                      ? "Errore Bloccante Cantiere"
                      : "Avviso di Frammentazione",
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                    color: isHard ? colorScheme.error : colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (isHard ? colorScheme.error : Colors.amber).withValues(
                  alpha: 0.08,
                ),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: (isHard ? colorScheme.error : Colors.amber).withValues(
                    alpha: 0.3,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Cantiere ${task.id}",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    status.message ?? "Nessun dettaglio disponibile.",
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ],
              ),
            ),
            if (status.conflictingTaskIds.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                "Cantieri concorrenti nello stesso giorno (${status.dateString ?? ''}):",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: status.conflictingTaskIds.map((id) {
                  final isSelf = id == task.id;
                  return Chip(
                    labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    backgroundColor: isSelf
                        ? colorScheme.primaryContainer
                        : colorScheme.surfaceContainerHighest,
                    label: Text(
                      id,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelf
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (task.startDateUserJ != null)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.error,
                    ),
                    icon: const Icon(Icons.clear_rounded, size: 16),
                    label: const Text("Rimuovi Data Forzata"),
                    onPressed: () {
                      data.updateTaskProperty(
                        task.id,
                        (t) => t.copyWith(
                          clearStartDateUserJ: true,
                          isFixed: false,
                          isManualModification: true,
                        ),
                      );
                      Navigator.pop(context);
                    },
                  ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Chiudi"),
                ),
              ],
            ),
          ],
        ),
      ),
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
    final double maxTechs = task.effectiveNMaxLocal(config.hMax).toDouble();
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

                if (isStart && (task.isTrasferta ?? false)) {
                  final int durationDays = task
                      .calculateRequiredWorkforceVector(hMax: config.hMax)
                      .length;
                  final int availableDays = selected.weekday >= 6
                      ? 0
                      : 6 - selected.weekday;
                  if (durationDays > availableDays) {
                    final int remaining = durationDays - availableDays;
                    AppDialog.show(
                      // ignore: use_build_context_synchronously
                      context: context,
                      child: BaseDialogFrame(
                        width: 450,
                        onClose: () => Navigator.pop(context),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "Azione non consentita",
                              style: TextStyle(
                                color: Colors.red,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              "Il cantiere ${task.id} non può iniziare il $formattedStr, in quanto essendo in trasferta e durando $durationDays giorni lavorativi sforerebbe. Rimarrebbero quindi $remaining giorni lavorativi fuori dalla trasferta.",
                              style: const TextStyle(fontSize: 14, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                    );
                    return;
                  }
                }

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
                    _formatDateString(dateStr),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: _isWeekend(dateStr)
                          ? Colors.deepOrange
                          : colorScheme.primary,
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
        if (dateStr != null)
          IconButton(
            icon: const Icon(Icons.clear_rounded, size: 14),
            onPressed: () {
              data.updateTaskProperty(
                task.id,
                (t) => isStart
                    ? t.copyWith(
                        clearStartDateUserJ: true,
                        isFixed: false,
                        isManualModification: true,
                      )
                    : t.copyWith(
                        clearDueDate: true,
                        clearDeadlineJ: true,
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
    final int currentVal = task.effectiveNMaxLocal(config.hMax);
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
          if (val == true) {
            final int durationDays = task
                .calculateRequiredWorkforceVector(hMax: config.hMax)
                .length;

            if (durationDays > 5) {
              AppDialog.show(
                context: context,
                child: BaseDialogFrame(
                  width: 450,
                  onClose: () => Navigator.pop(context),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "Azione non consentita",
                        style: TextStyle(
                          color: Colors.red,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        "Il cantiere ${task.id} non può essere inserito in trasferta in quanto dura $durationDays giorni. La massima durata per un cantiere in trasferta è di 5 giorni lavorativi.",
                        style: const TextStyle(fontSize: 14, height: 1.4),
                      ),
                    ],
                  ),
                ),
              );
              return;
            }

            if (task.startDateUserJ != null) {
              final dt = DateTime.tryParse(task.startDateUserJ!.split('T')[0]);
              if (dt != null) {
                final int availableDays = dt.weekday >= 6 ? 0 : 6 - dt.weekday;
                if (durationDays > availableDays) {
                  final int remaining = durationDays - availableDays;
                  AppDialog.show(
                    context: context,
                    child: BaseDialogFrame(
                      width: 450,
                      onClose: () => Navigator.pop(context),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "Azione non consentita",
                            style: TextStyle(
                              color: Colors.red,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            "Il cantiere ${task.id} non può andare in trasferta in quanto iniziando il ${task.startDateUserJ}, ci saranno dopo solo $availableDays giorni lavorativi. Rimarrebbero quindi $remaining giorni lavorativi fuori dalla trasferta.",
                            style: const TextStyle(fontSize: 14, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  );
                  return;
                }
              }
            }
          }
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

  static const _dayNames = ['Lun', 'Mar', 'Mer', 'Gio', 'Ven', 'Sab', 'Dom'];

  String _formatDateString(String isoStr) {
    try {
      final dt = DateTime.parse(isoStr.split('T')[0]);
      final dayName = _dayNames[dt.weekday - 1];
      return "${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} ($dayName)";
    } catch (_) {
      return isoStr;
    }
  }

  bool _isWeekend(String isoStr) {
    try {
      final dt = DateTime.parse(isoStr.split('T')[0]);
      return dt.weekday >= 6;
    } catch (_) {
      return false;
    }
  }
}
