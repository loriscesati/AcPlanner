import 'package:flutter/material.dart';

class GanttZoomControls extends StatelessWidget {
  final int visibleColumns;
  final int totalCols;
  final VoidCallback? onZoomIn;
  final VoidCallback? onZoomOut;

  const GanttZoomControls({
    super.key,
    required this.visibleColumns,
    required this.totalCols,
    this.onZoomIn,
    this.onZoomOut,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
          )
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.remove_circle_outline, size: 20),
            onPressed: visibleColumns < totalCols ? onZoomOut : null,
          ),
          Text(
            "$visibleColumns col",
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline, size: 20),
            onPressed: visibleColumns > 2 ? onZoomIn : null,
          ),
        ],
      ),
    );
  }
}
