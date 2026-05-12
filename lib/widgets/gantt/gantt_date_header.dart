import 'package:flutter/material.dart';
import '../../models/planner_models.dart';

class GanttDateHeader extends StatelessWidget {
  final DateTime date;
  final int rowIndex;
  final Map<DateTime, DayCapacityModifiers> modifiers;
  final bool isHovered;
  final VoidCallback? onAction;

  const GanttDateHeader({
    super.key,
    required this.date,
    required this.rowIndex,
    required this.modifiers,
    required this.isHovered,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final dayNames = ["LUN", "MAR", "MER", "GIO", "VEN", "SAB", "DOM"];
    final isWeekend = date.weekday >= 6;
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final mod = modifiers[normalizedDate];
    final hasOvertime = mod?.straordinario != null;
    final isClosed = mod?.chiusuraAziendale ?? false;

    Color textColor = Colors.grey[700]!;
    Color bgColor = rowIndex.isEven ? const Color(0xFFF8F8F8) : Colors.white;

    if ((isWeekend || isClosed) && !hasOvertime) {
      textColor = Colors.grey[400]!;
      bgColor = const Color(0xFFEEEEEE);
    }

    if (isHovered) {
      bgColor = Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5);
    }

    return GestureDetector(
      onDoubleTap: onAction,
      onLongPress: onAction,
      child: Tooltip(
        message: hasOvertime ? "Straordinario Attivo" : "Doppio click per gestire",
        child: Container(
          alignment: Alignment.center,
          color: bgColor,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    date.day.toString().padLeft(2, '0'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  if (hasOvertime) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.amber,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        "${mod!.straordinario!.numTecnici}t${mod.straordinario!.mezzaGiornata ? '½' : ''}",
                        style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: Colors.black),
                      ),
                    ),
                  ],
                ],
              ),
              Text(
                dayNames[date.weekday - 1],
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                  color: textColor.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
