import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/planner_models.dart';
import '../state/app_config_state.dart';
import '../state/data_state.dart';

class ResourceManagementDialog extends StatefulWidget {
  const ResourceManagementDialog({super.key});

  @override
  State<ResourceManagementDialog> createState() =>
      _ResourceManagementDialogState();
}

class _ResourceManagementDialogState extends State<ResourceManagementDialog> {
  CalendarTag? _activeTag;

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigState>();
    final data = context.watch<DataState>();
    final colorScheme = Theme.of(context).colorScheme;
    final referenceMonth = config.referenceMonth;

    return Dialog(
      backgroundColor: colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Container(
        width: 800,
        height: 700,
        padding: const EdgeInsets.all(32),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Calcolo altezza disponibile per il calendario
            // Stima altezze fisse: Header(60) + SizedBox(16) + TagBar(48) + SizedBox(32) + Footer(80)
            const double fixedVerticalSpace = 60 + 16 + 48 + 32 + 80;
            // Altezze interne calendario: HeaderMese(60) + HeaderGiorni(20) + Spaziature(30)
            const double calendarFixedSpace = 60 + 20 + 30;
            
            final double availableHeight = constraints.maxHeight - fixedVerticalSpace - calendarFixedSpace;
            final double cellHeight = (availableHeight / 6).clamp(48.0, 80.0);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "GESTIONE RISORSE E CALENDARIO",
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -0.5,
                            color: colorScheme.primary,
                          ),
                        ),
                        Text(
                          "Seleziona i giorni per definire le indisponibilità",
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildTagSelectionBar(context),
                const SizedBox(height: 32),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Left side: Calendar
                      Expanded(
                        flex: 3,
                        child: _buildCalendar(context, referenceMonth, config, data, cellHeight),
                      ),
                      const SizedBox(width: 32),
                      // Right side: Saturday Settings only
                      Expanded(
                        flex: 1,
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Right side: Actions
                          const SizedBox(height: 8),
                              const SizedBox(height: 32),
                              const Divider(),
                              const SizedBox(height: 16),
                              TextButton.icon(
                                onPressed: () {
                                  data.clearModifiers();
                                },
                                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                                label: const Text("Pulisci tutto"),
                                style: TextButton.styleFrom(foregroundColor: colorScheme.error),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text("ANNULLA"),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text("SALVA E CHIUDI"),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCalendar(
    BuildContext context,
    DateTime month,
    AppConfigState config,
    DataState data,
    double cellHeight,
  ) {
    final colorScheme = Theme.of(context).colorScheme;

    // Giorni della settimana (Lunedì -> Domenica)
    final weekDays = ["LUN", "MAR", "MER", "GIO", "VEN", "SAB", "DOM"];

    // Calcolo giorni del mese
    final firstDay = DateTime(month.year, month.month, 1);
    final lastDay = DateTime(month.year, month.month + 1, 0);

    // Offset per il primo giorno (Dart weekday: 1=Lun, 7=Dom)
    final offset = firstDay.weekday - 1;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => config.setReferenceMonth(
                  DateTime(month.year, month.month - 1, 1),
                ),
              ),
              const SizedBox(width: 16),
              Text(
                "${_getMonthName(month.month).toUpperCase()} ${month.year}",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(width: 16),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () => config.setReferenceMonth(
                  DateTime(month.year, month.month + 1, 1),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: weekDays
              .map(
                (d) => Expanded(
                  child: Center(
                    child: Text(
                      d,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(), // Disabilita scroll
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              mainAxisExtent: cellHeight, // Altezza dinamica
            ),
            itemCount: 42, // 6 weeks max
            itemBuilder: (context, index) {
              final dayIndex = index - offset;
              if (dayIndex < 0 || dayIndex >= lastDay.day) {
                return const SizedBox.shrink();
              }

              final currentDay = DateTime(
                month.year,
                month.month,
                dayIndex + 1,
              );
              final modifier = data.modifiers[currentDay];

              return _buildDayTile(context, currentDay, modifier, data, cellHeight);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTagSelectionBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 12,
      children: [
        _buildTagChip(CalendarTag.tecnicoIndisponibile, "Tecnico Indisponibile", Colors.red, colorScheme),
        _buildTagChip(CalendarTag.chiusuraAziendale, "Chiusura Aziendale", Colors.green, colorScheme),
        _buildTagChip(CalendarTag.meccanico, "Meccanico", Colors.grey, colorScheme),
        _buildTagChip(CalendarTag.demo, "DEMO", Colors.blue, colorScheme),
        _buildTagChip(CalendarTag.straordinario, "Straordinario", Colors.amber, colorScheme),
      ],
    );
  }

  Widget _buildTagChip(CalendarTag tag, String label, Color color, ColorScheme colorScheme) {
    final isSelected = _activeTag == tag;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (v) => setState(() => _activeTag = v ? tag : null),
      selectedColor: color.withValues(alpha: 0.2),
      labelStyle: TextStyle(
        color: isSelected ? color : colorScheme.onSurface,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      side: BorderSide(color: isSelected ? color : colorScheme.outlineVariant),
    );
  }

  Widget _buildDayTile(
    BuildContext context,
    DateTime day,
    DayCapacityModifiers? modifier,
    DataState data,
    double cellHeight,
  ) {
    return _CalendarDayTile(
      day: day,
      modifier: modifier,
      data: data,
      activeTag: _activeTag,
      cellHeight: cellHeight,
    );
  }




  String _getMonthName(int month) {
    const names = [
      "Gennaio",
      "Febbraio",
      "Marzo",
      "Aprile",
      "Maggio",
      "Giugno",
      "Luglio",
      "Agosto",
      "Settembre",
      "Ottobre",
      "Novembre",
      "Dicembre",
    ];
    return names[month - 1];
  }
}

class _CalendarDayTile extends StatefulWidget {
  final DateTime day;
  final DayCapacityModifiers? modifier;
  final DataState data;
  final CalendarTag? activeTag;
  final double cellHeight;

  const _CalendarDayTile({
    required this.day,
    this.modifier,
    required this.data,
    this.activeTag,
    required this.cellHeight,
  });

  @override
  State<_CalendarDayTile> createState() => _CalendarDayTileState();
}

class _CalendarDayTileState extends State<_CalendarDayTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isToday = DateUtils.isSameDay(widget.day, DateTime.now());
    final isWeekend = widget.day.weekday >= 6;

    Color? textColor = colorScheme.onSurface;
    Color? bgColor = Colors.transparent;

    // Bordo base richiesto: 1px solid, colore neutro semi-trasparente
    Color borderColor = Colors.grey.withValues(alpha: _isHovered ? 0.6 : 0.25);
    BoxBorder border = Border.all(color: borderColor, width: 1);

    if (widget.modifier != null && widget.modifier!.chiusuraAziendale) {
      bgColor = Colors.green.withValues(alpha: 0.1);
      border = Border.all(
        color: Colors.green.withValues(alpha: _isHovered ? 0.6 : 0.3),
        width: 1,
      );
    } else if (isWeekend) {
      bgColor = colorScheme.surfaceContainerHighest.withValues(alpha: 0.1);
    } else if (isToday) {
      // Effetto per il giorno corrente
      border = Border.all(
        color: colorScheme.primary.withValues(alpha: _isHovered ? 0.8 : 0.5),
        width: 1.5,
      );
    }

    // Font e puntini scalati
    final double fontSize = (widget.cellHeight * 0.35).clamp(13.0, 20.0);
    final double dotSize = (widget.cellHeight * 0.12).clamp(5.0, 8.0);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: Listener(
        onPointerDown: (event) {
          if (widget.activeTag == null) {
            if (event.buttons == 1) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Seleziona prima un tipo di risorsa"),
                  duration: Duration(seconds: 1),
                ),
              );
            }
            return;
          }

          if (event.buttons == 1) {
            // Click SINISTRO -> Incrementa
            if (widget.activeTag == CalendarTag.straordinario) {
              final isEligible = isWeekend || (widget.modifier?.chiusuraAziendale ?? false);
              if (!isEligible) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("Lo straordinario è disponibile solo nei giorni di chiusura o nel weekend."),
                    duration: Duration(seconds: 2),
                  ),
                );
                return;
              }
              _showOvertimeDialog(context);
            } else {
              widget.data.updateModifier(widget.day, widget.activeTag!, true);
            }
          } else if (event.buttons == 2) {
            // Click DESTRO -> Decrementa / Rimuovi Straordinario
            if (widget.activeTag == CalendarTag.straordinario) {
              if (widget.modifier?.straordinario != null) {
                widget.data.updateOvertime(widget.day, null);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Straordinario rimosso"), duration: Duration(seconds: 1)),
                );
              }
            } else {
              widget.data.updateModifier(widget.day, widget.activeTag!, false);
            }
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(4), // Padding ridotto a 4px
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(6),
            border: border,
          ),
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Center(
                  child: Text(
                    widget.day.day.toString(),
                    style: TextStyle(
                      fontFamily: 'Neuropol',
                      fontSize: fontSize, // Font scalato
                      fontWeight: FontWeight.normal,
                      color: isWeekend &&
                              (widget.modifier == null ||
                                  !widget.modifier!.chiusuraAziendale)
                          ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5)
                          : textColor,
                    ),
                  ),
                ),
              ),
              if (widget.modifier != null)
                Positioned(
                  bottom: 2,
                  left: 0,
                  right: 0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.modifier!.straordinario != null)
                        _buildOvertimeBadge(widget.modifier!.straordinario!, dotSize),
                      const SizedBox(height: 2),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 2,
                        runSpacing: 2,
                        children: _buildDots(widget.modifier!, dotSize),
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

  List<Widget> _buildDots(DayCapacityModifiers mod, double dotSize) {
    final List<Widget> dots = [];

    void addDots(int count, Color color) {
      for (int i = 0; i < count; i++) {
        if (dots.length >= 6) {
          dots.add(Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text("×${count - i}",
                style: TextStyle(fontSize: dotSize * 0.9, fontWeight: FontWeight.bold)),
          ));
          return;
        }
        dots.add(_buildMiniDot(color, dotSize));
      }
    }

    addDots(mod.tecnicoIndisponibile, Colors.red);
    if (mod.chiusuraAziendale) dots.add(_buildMiniDot(Colors.green, dotSize));
    addDots(mod.meccanico, Colors.grey);
    addDots(mod.demo, Colors.blue);

    return dots;
  }

  Widget _buildMiniDot(Color color, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
      ),
    );
  }

  Widget _buildOvertimeBadge(OvertimeConfig config, double dotSize) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.amber, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: dotSize * 0.8,
            height: dotSize * 0.8,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.amber),
          ),
          const SizedBox(width: 4),
          Text(
            "${config.numTecnici}t${config.mezzaGiornata ? ' ½' : ''}",
            style: TextStyle(
              fontSize: dotSize * 1.1,
              fontWeight: FontWeight.bold,
              color: Colors.amber[900],
            ),
          ),
        ],
      ),
    );
  }

  void _showOvertimeDialog(BuildContext context) {
    final currentConfig = widget.modifier?.straordinario ?? OvertimeConfig();
    int numTecnici = currentConfig.numTecnici;
    bool mezzaGiornata = currentConfig.mezzaGiornata;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text("Configura Straordinario", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile(
                    title: const Text("Mezza giornata"),
                    value: mezzaGiornata,
                    onChanged: (v) => setDialogState(() => mezzaGiornata = v),
                  ),
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text("Numero tecnici:"),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: numTecnici > 1 ? () => setDialogState(() => numTecnici--) : null,
                          ),
                          Text(numTecnici.toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () => setDialogState(() => numTecnici++),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text("Annulla")),
                ElevatedButton(
                  onPressed: () {
                    widget.data.updateOvertime(widget.day, OvertimeConfig(numTecnici: numTecnici, mezzaGiornata: mezzaGiornata));
                    Navigator.pop(context);
                  },
                  child: const Text("Conferma"),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
