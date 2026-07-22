import 'package:flutter/material.dart';
import '../../models/planner_models.dart';
import '../shared/dialog_frame.dart';

class CalendarDayTile extends StatefulWidget {
  final DateTime day;
  final DayCapacityModifiers? modifier;
  final CalendarTag? activeTag;
  final double cellHeight;
  final Function(DateTime day, CalendarTag tag, bool isIncrement)
  onModifierChanged;
  final Function(DateTime day, OvertimeConfig? config) onOvertimeChanged;

  const CalendarDayTile({
    super.key,
    required this.day,
    this.modifier,
    this.activeTag,
    required this.cellHeight,
    required this.onModifierChanged,
    required this.onOvertimeChanged,
  });

  @override
  State<CalendarDayTile> createState() => _CalendarDayTileState();
}

class _CalendarDayTileState extends State<CalendarDayTile> {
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
              final isEligible =
                  isWeekend || (widget.modifier?.chiusuraAziendale ?? false);
              if (!isEligible) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      "Lo straordinario è disponibile solo nei giorni di chiusura o nel weekend.",
                    ),
                    duration: Duration(seconds: 2),
                  ),
                );
                return;
              }
              _showOvertimeDialog(context);
            } else {
              widget.onModifierChanged(widget.day, widget.activeTag!, true);
            }
          } else if (event.buttons == 2) {
            // Click DESTRO -> Decrementa / Rimuovi Straordinario
            if (widget.activeTag == CalendarTag.straordinario) {
              if (widget.modifier?.straordinario != null) {
                widget.onOvertimeChanged(widget.day, null);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("Straordinario rimosso"),
                    duration: Duration(seconds: 1),
                  ),
                );
              }
            } else {
              widget.onModifierChanged(widget.day, widget.activeTag!, false);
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
                      color:
                          isWeekend &&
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
                        _buildOvertimeBadge(
                          widget.modifier!.straordinario!,
                          dotSize,
                        ),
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
          dots.add(
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                "×${count - i}",
                style: TextStyle(
                  fontSize: dotSize * 0.9,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          );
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
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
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
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.amber,
            ),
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

    AppDialog.show(
      context: context,
      child: StatefulBuilder(
        builder: (context, setDialogState) {
          return BaseDialogFrame(
            width: 440,
            onClose: () => Navigator.pop(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Configura Straordinario",
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("Numero tecnici:"),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: numTecnici > 1
                              ? () => setDialogState(() => numTecnici--)
                              : null,
                        ),
                        Text(
                          numTecnici.toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: () => setDialogState(() => numTecnici++),
                        ),
                      ],
                    ),
                  ],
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
                    ElevatedButton(
                      onPressed: () {
                        widget.onOvertimeChanged(
                          widget.day,
                          OvertimeConfig(
                            numTecnici: numTecnici,
                            mezzaGiornata: false,
                          ),
                        );
                        Navigator.pop(context);
                      },
                      child: const Text("Conferma"),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
