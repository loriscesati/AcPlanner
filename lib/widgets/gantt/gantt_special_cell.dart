import 'package:flutter/material.dart';
import '../../services/gantt_layout_engine.dart';

class GanttSpecialCell extends StatelessWidget {
  final GanttCellLayout layout;
  final bool isAlternate;
  final bool isHovered;

  const GanttSpecialCell({
    super.key,
    required this.layout,
    required this.isAlternate,
    required this.isHovered,
  });

  @override
  Widget build(BuildContext context) {
    Color color;
    switch (layout.type) {
      case GanttCellType.holiday:
        color = Colors.green[100]!;
        break;
      case GanttCellType.absence:
        color = Colors.orange[100]!;
        break;
      case GanttCellType.demo:
        color = Colors.blue[100]!;
        break;
      case GanttCellType.companyClose:
        color = Colors.red[100]!;
        break;
      default:
        color = Colors.grey[100]!;
    }

    final label = layout.absenceLabel ?? layout.type.name.toUpperCase();

    return Tooltip(
      message: "$label ${layout.techId != null ? '- Tec: ${layout.techId}' : ''}",
      child: Container(
        decoration: BoxDecoration(
          color: isHovered
              ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.2)
              : (isAlternate ? const Color(0xFFF8F8F8) : const Color(0xFFF2F2F2)),
        ),
        child: Container(
          margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(4),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              color: Colors.black54,
              fontWeight: FontWeight.bold,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}
