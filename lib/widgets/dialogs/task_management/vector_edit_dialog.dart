import 'package:flutter/material.dart';
import '../../../models/planner_models.dart';
import '../../../state/data_state.dart';
import 'package:provider/provider.dart';
import '../../../state/app_config_state.dart';
import '../../shared/dialog_frame.dart';

class VectorEditDialog extends StatefulWidget {
  final TaskModel task;
  final List<int> defaultVector;
  final DataState data;
  final double hMax;
  final double overtimeLimit;
  final ColorScheme colorScheme;

  const VectorEditDialog({
    super.key,
    required this.task,
    required this.defaultVector,
    required this.data,
    required this.hMax,
    required this.overtimeLimit,
    required this.colorScheme,
  });

  @override
  State<VectorEditDialog> createState() => _VectorEditDialogState();
}

class _VectorEditDialogState extends State<VectorEditDialog> {
  late final TextEditingController _controller;
  List<int>? _parsedVector;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final initialText = widget.task.customVector != null
        ? widget.task.customVector!.join(', ')
        : widget.defaultVector.join(', ');
    _controller = TextEditingController(text: initialText);
    _parseInput(initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _parseInput(String input) {
    final text = input.trim();
    if (text.isEmpty) {
      setState(() {
        _parsedVector = null;
        _errorText = "Il vettore non può essere vuoto.";
      });
      return;
    }

    final int nMax = context.read<AppConfigState>().nMax;
    final parts = text.split(RegExp(r'[,\s]+'));
    final List<int> parsed = [];
    for (final p in parts) {
      if (p.isEmpty) continue;
      final val = int.tryParse(p);
      if (val == null || val <= 0) {
        setState(() {
          _parsedVector = null;
          _errorText =
              "Inserisci solo numeri interi positivi separati da virgole o spazi.";
        });
        return;
      }
      if (val > nMax) {
        setState(() {
          _parsedVector = null;
          _errorText =
              "Il numero di tecnici non può superare l'organico aziendale ($nMax).";
        });
        return;
      }
      parsed.add(val);
    }

    if (parsed.isEmpty) {
      setState(() {
        _parsedVector = null;
        _errorText = "Nessun valore valido inserito.";
      });
    } else {
      setState(() {
        _parsedVector = parsed;
        _errorText = null;
      });
    }
  }

  void _submit() {
    if (_parsedVector == null || _errorText != null) return;

    final config = context.read<AppConfigState>();
    final double hMax = config.hMax;
    final double overtimeLimit = config.overtimeLimit;
    final double targetHours = widget.task.hours;

    final int lastDayTechs = _parsedVector!.isNotEmpty
        ? _parsedVector!.last
        : 0;

    // Calcolo teorico per il confronto
    final List<int> rawTheoreticalVector = widget.task
        .calculateRequiredWorkforceVector(
          hMax: hMax,
          overtimeLimit: overtimeLimit,
          ignoreCustom: true,
          rawTheoretical: true,
        );
    final int rawSum = rawTheoreticalVector.fold(0, (a, b) => a + b);
    final int activeSum = _parsedVector!.fold(0, (a, b) => a + b);
    final int diffTechs = activeSum - rawSum;

    // Calcolo ore ultimo giorno
    final double priorDaysHours =
        (_parsedVector!.length > 1
            ? _parsedVector!
                  .sublist(0, _parsedVector!.length - 1)
                  .fold(0, (a, b) => a + b)
            : 0) *
        hMax;
    final double lastDayRemainingHours = targetHours - priorDaysHours;
    final double lastDayHoursPerTech = lastDayTechs > 0
        ? (lastDayRemainingHours / lastDayTechs)
        : 0.0;

    // Calcolo straordinario
    final double neededOvertimePerTech = lastDayHoursPerTech - hMax;
    final bool requiresOvertime = neededOvertimePerTech > 1e-5;
    final bool isOvertimeExtraLimit =
        neededOvertimePerTech > overtimeLimit + 1e-5;
    final double overtimePerTech = requiresOvertime
        ? neededOvertimePerTech
        : 0.0;
    final double totalOvertime = overtimePerTech * lastDayTechs;

    if (requiresOvertime || diffTechs > 0) {
      _showConfirmationDialog(
        diffTechs: diffTechs,
        lastDayHoursPerTech: lastDayHoursPerTech,
        requiresOvertime: requiresOvertime,
        isOvertimeExtraLimit: isOvertimeExtraLimit,
        overtimeLimit: overtimeLimit,
        overtimePerTech: overtimePerTech,
        totalOvertime: totalOvertime,
      );
    } else {
      _saveVector();
    }
  }

  void _showConfirmationDialog({
    required int diffTechs,
    required double lastDayHoursPerTech,
    required bool requiresOvertime,
    required bool isOvertimeExtraLimit,
    required double overtimeLimit,
    required double overtimePerTech,
    required double totalOvertime,
  }) {
    AppDialog.show<bool>(
      context: context,
      child: BaseDialogFrame(
        width: 450,
        height: requiresOvertime ? 400 : 310,
        onSave: () => Navigator.pop(context, true),
        onClose: () => Navigator.pop(context, false),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isOvertimeExtraLimit
                      ? Icons.error_outline_rounded
                      : (requiresOvertime
                            ? Icons.warning_amber_rounded
                            : Icons.info_outline_rounded),
                  color: isOvertimeExtraLimit
                      ? Colors.red[800]
                      : (requiresOvertime
                            ? Colors.amber[800]
                            : widget.colorScheme.primary),
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isOvertimeExtraLimit
                        ? "STRAORDINARIO FUORI LIMITE"
                        : (requiresOvertime
                              ? "CONFERMA STRAORDINARIO"
                              : "RIEPILOGO CONFIGURAZIONE"),
                    style: TextStyle(
                      fontFamily: 'Neuropol',
                      color: isOvertimeExtraLimit
                          ? Colors.red[800]
                          : (requiresOvertime
                                ? Colors.amber[800]
                                : widget.colorScheme.primary),
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Informazione Spesa/Guadagno Tecnici
            _buildInfoCard(
              title: "Impatto sulle Risorse",
              value: diffTechs == 0
                  ? "Nessuna variazione dei tecnici"
                  : (diffTechs > 0
                        ? "Spesa di +$diffTechs tecnici rispetto al teorico"
                        : "Risparmio di $diffTechs tecnici rispetto al teorico"),
              icon: Icons.people_rounded,
              color: diffTechs > 0
                  ? widget.colorScheme.primary
                  : (diffTechs < 0 ? Colors.green : Colors.grey),
            ),
            const SizedBox(height: 12),

            // Informazione Ore Ultimo Giorno
            _buildInfoCard(
              title: "Lavoro Ultimo Giorno",
              value:
                  "${_formatHours(lastDayHoursPerTech)} a tecnico (ultimo giorno)",
              icon: Icons.hourglass_bottom_rounded,
              color: widget.colorScheme.secondary,
            ),

            if (requiresOvertime) ...[
              const SizedBox(height: 12),
              // Informazione Straordinario
              _buildInfoCard(
                title: isOvertimeExtraLimit
                    ? "Straordinario Fuori Limite (Max: ${_formatHours(overtimeLimit)})"
                    : "Straordinario Richiesto",
                value:
                    "${_formatHours(overtimePerTech)} per tecnico (${_formatHours(totalOvertime)} totali)",
                icon: isOvertimeExtraLimit
                    ? Icons.report_problem_rounded
                    : Icons.bolt_rounded,
                color: isOvertimeExtraLimit
                    ? Colors.red[800]!
                    : Colors.amber[800]!,
              ),
            ],

            const Spacer(),
            Text(
              isOvertimeExtraLimit
                  ? "Attenzione: lo straordinario supera il limite. Confermare comunque?"
                  : "Confermi questa configurazione per la squadra?",
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    ).then((confirmed) {
      if (confirmed == true) {
        _saveVector();
      }
    });
  }

  String _formatHours(double hours) {
    if (hours <= 0.0) return "0:00";
    final int h = hours.floor();
    final int m = ((hours - h) * 60).round();
    if (m >= 60) {
      return "${h + 1}:00";
    }
    final String minutesStr = m.toString().padLeft(2, '0');
    return "$h:$minutesStr";
  }

  Widget _buildInfoCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: color,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _saveVector() {
    final maxTechs = _parsedVector!.reduce((a, b) => a > b ? a : b);
    widget.data.updateTaskProperty(
      widget.task.id,
      (t) => t.copyWith(
        customVector: _parsedVector,
        nMaxLocalJ: maxTechs,
        isManualModification: true,
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigState>();
    final int nMax = config.nMax;
    final targetHours = widget.task.hours;
    final baseHours = _parsedVector != null
        ? _parsedVector!.fold(0, (a, b) => a + b) * widget.hMax
        : 0.0;
    final lastDayTechs = _parsedVector != null && _parsedVector!.isNotEmpty
        ? _parsedVector!.last
        : 0;
    final overtimeHours = lastDayTechs * widget.overtimeLimit;
    final totalHoursWithOvertime = baseHours + overtimeHours;

    final isSufficient = totalHoursWithOvertime >= targetHours;
    final isSufficientWithoutOvertime = baseHours >= targetHours;
    final isValid = _errorText == null && _parsedVector != null;

    // Calcolo dimensioni barra progressi
    final double maxHours =
        (targetHours / 0.8) > (totalHoursWithOvertime * 1.15)
        ? (targetHours / 0.8)
        : (totalHoursWithOvertime * 1.15);

    final double redWidthFraction = maxHours > 0
        ? (baseHours / maxHours).clamp(0.0, 1.0)
        : 0.0;
    final double orangeWidthFraction = maxHours > 0
        ? (overtimeHours / maxHours).clamp(0.0, 1.0)
        : 0.0;
    final double targetLineFraction = maxHours > 0
        ? (targetHours / maxHours).clamp(0.0, 1.0)
        : 0.0;

    return BaseDialogFrame(
      width: 550,
      height: 550,
      onSave: isValid ? _submit : null,
      onClose: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Intestazione nello stile dell'app
          Row(
            children: [
              Icon(
                Icons.edit_note_rounded,
                color: widget.colorScheme.primary,
                size: 26,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.task.id,
                  style: TextStyle(
                    fontFamily: 'Neuropol',
                    color: widget.colorScheme.primary,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                    fontSize: 19,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Sezione centrale flessibile e scrollabile
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(right: 18),
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Istruzioni
                  const Text(
                    "Inserisci i tecnici da impiegare giorno per giorno, separati da spazi o virgole (es. '2 2 1' oppure '2, 2, 1'):",
                    style: TextStyle(
                      color: Colors.grey,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Campo di testo
                  TextField(
                    controller: _controller,
                    autofocus: true,
                    onChanged: _parseInput,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.defaultVector.join(', '),
                      errorText: _errorText,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.settings_backup_restore_rounded),
                        tooltip: "Ripristina automatico",
                        onPressed: () {
                          final defStr = widget.defaultVector.join(', ');
                          _controller.text = defStr;
                          _parseInput(defStr);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Progress bar e feedback ore
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        !isSufficient
                            ? "Ore insufficienti per completare il cantiere!"
                            : (isSufficientWithoutOvertime
                                  ? "Sufficiente senza straordinario"
                                  : "Sufficiente solo con straordinario"),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: !isSufficient
                              ? Colors.red
                              : (isSufficientWithoutOvertime
                                    ? Colors.green
                                    : Colors.orange),
                        ),
                      ),
                      Text(
                        "${baseHours.toStringAsFixed(1)}h / ${targetHours.toStringAsFixed(1)}h",
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Progress track
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final totalWidth = constraints.maxWidth;
                      final redWidth = redWidthFraction * totalWidth;
                      final orangeWidth = orangeWidthFraction * totalWidth;
                      final targetX = targetLineFraction * totalWidth;

                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // Base track
                          Container(
                            height: 22,
                            width: totalWidth,
                            decoration: BoxDecoration(
                              color: Colors.grey[200],
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          // Red segment (Standard Hours)
                          if (redWidth > 0)
                            Container(
                              height: 22,
                              width: redWidth,
                              decoration: BoxDecoration(
                                color: Colors.red,
                                borderRadius: BorderRadius.horizontal(
                                  left: const Radius.circular(11),
                                  right: Radius.circular(
                                    orangeWidth > 0 ? 0 : 11,
                                  ),
                                ),
                              ),
                            ),
                          // Amber segment (Overtime Hours on last day)
                          if (orangeWidth > 0 && redWidth > 0)
                            Positioned(
                              left: redWidth,
                              child: Container(
                                height: 22,
                                width: orangeWidth,
                                decoration: const BoxDecoration(
                                  color: Colors.amber,
                                  borderRadius: BorderRadius.horizontal(
                                    right: Radius.circular(11),
                                  ),
                                ),
                              ),
                            ),
                          // Target marker (Black vertical line)
                          Positioned(
                            left: targetX - 1.5,
                            child: Container(
                              height: 22,
                              width: 3,
                              color: Colors.black,
                            ),
                          ),
                          // Target bubble tooltip
                          Positioned(
                            left: targetX - 35,
                            top: -26,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                "Target: ${targetHours.toStringAsFixed(0)}h",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 14),

                  // Legenda colori della barra
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        "Ore standard",
                        style: TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                      const SizedBox(width: 16),
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Colors.amber,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        "Straordinario",
                        style: TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Istogramma grafico minimale dei tecnici giornalieri
                  _buildHistogram(
                    _parsedVector ?? [],
                    nMax,
                    widget.colorScheme,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildHistogram(List<int> vector, int nMax, ColorScheme colorScheme) {
    final int displayLength = vector.length > 5 ? vector.length : 5;
    // Fissiamo l'altezza massima Y a nMax + 1 per evitare overflow e distorsioni
    final double maxScale = (nMax > 0 ? nMax + 1 : 5).toDouble();

    return Container(
      height: 210,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(color: Colors.transparent),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final chartHeight = constraints.maxHeight - 20;
          // Riserviamo 45px di margine per le scritte sopra e sotto per evitare overflow
          final barMaxHeight = chartHeight - 45;

          return Stack(
            children: [
              // Colonne dei giorni
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: List.generate(displayLength, (index) {
                      final bool hasValue = index < vector.length;
                      final int val = hasValue ? vector[index] : 0;
                      // Clampiamp l'altezza fisica della barra a maxScale per evitare overflow
                      final double clampedVal = val.toDouble().clamp(
                        0.0,
                        maxScale,
                      );
                      final double barHeightFraction = maxScale > 0
                          ? (clampedVal / maxScale)
                          : 0.0;
                      final isOverLimit = val > nMax;

                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                val > 0 ? "$val" : "",
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: isOverLimit
                                      ? colorScheme.primary
                                      : colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 3),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                height: hasValue && val > 0
                                    ? (barHeightFraction * barMaxHeight).clamp(
                                        4.0,
                                        barMaxHeight,
                                      )
                                    : 2.0,
                                decoration: BoxDecoration(
                                  color: hasValue && val > 0
                                      ? (isOverLimit
                                            ? colorScheme.primary.withValues(
                                                alpha: 0.8,
                                              )
                                            : colorScheme.secondary.withValues(
                                                alpha: 0.7,
                                              ))
                                      : colorScheme.outlineVariant.withValues(
                                          alpha: 0.3,
                                        ),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(3),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                "G${index + 1}",
                                style: TextStyle(
                                  fontSize: 12,
                                  color: hasValue
                                      ? Colors.grey[700]
                                      : Colors.grey[400],
                                  fontWeight: hasValue
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
