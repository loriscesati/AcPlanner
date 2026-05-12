import 'package:flutter/material.dart';

class EmptyStateView extends StatelessWidget {
  final VoidCallback onPickFile;
  
  const EmptyStateView({
    super.key,
    required this.onPickFile,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.upload_file_rounded, size: 80, color: colorScheme.primary.withValues(alpha: 0.2)),
          const SizedBox(height: 24),
          Text(
            "Benvenuto in AcPlanner",
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "Carica un file Excel per iniziare la pianificazione",
            style: TextStyle(
              fontSize: 14,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 32),
          ElevatedButton.icon(
            onPressed: onPickFile,
            icon: const Icon(Icons.file_upload_outlined),
            label: const Text("SELEZIONA FILE EXCEL"),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }
}
