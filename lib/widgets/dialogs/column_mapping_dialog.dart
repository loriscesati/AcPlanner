import 'package:flutter/material.dart';
import '../shared/dialog_frame.dart';

class ColumnMappingDialog extends StatefulWidget {
  final List<String> headers;
  final ValueChanged<Map<String, String>> onConfirm;
  final VoidCallback onCancel;

  const ColumnMappingDialog({
    super.key,
    required this.headers,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  State<ColumnMappingDialog> createState() => _ColumnMappingDialogState();
}

class _ColumnMappingDialogState extends State<ColumnMappingDialog> {
  String? _selectedIdHeader;
  String? _selectedWjHeader;

  @override
  void initState() {
    super.initState();
    // Prova ad auto-selezionare se c'è corrispondenza parziale
    for (final h in widget.headers) {
      final lower = h.toLowerCase();
      if (lower.contains('id') ||
          lower.contains('cantiere') ||
          lower.contains('task')) {
        _selectedIdHeader ??= h;
      }
      if (lower.contains('ore') ||
          lower.contains('wj') ||
          lower.contains('lavoro') ||
          lower.contains('work')) {
        _selectedWjHeader ??= h;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bool canConfirm =
        _selectedIdHeader != null && _selectedWjHeader != null;

    return BaseDialogFrame(
      width: 480,
      onClose: widget.onCancel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.view_column_rounded, color: Colors.orange, size: 28),
              SizedBox(width: 12),
              Text(
                "Mappatura Colonne Excel",
                style: TextStyle(fontFamily: 'Neuropol', fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            "Non è stato possibile identificare automaticamente le colonne necessarie nel file caricato. "
            "Associa manualmente le colonne corrette per procedere con l'importazione:",
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 24),

          // Dropdown per ID Task
          const Text(
            "Colonna identificativa del Cantiere (ID Task / Codice):",
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _selectedIdHeader,
            isExpanded: true,
            hint: const Text("Seleziona colonna ID"),
            items: widget.headers.map((h) {
              return DropdownMenuItem<String>(
                value: h,
                child: Text(
                  h,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              );
            }).toList(),
            onChanged: (val) => setState(() => _selectedIdHeader = val),
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Dropdown per Ore WJ
          const Text(
            "Colonna con le ore di lavoro stimate (Ore WJ):",
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _selectedWjHeader,
            isExpanded: true,
            hint: const Text("Seleziona colonna Ore"),
            items: widget.headers.map((h) {
              return DropdownMenuItem<String>(
                value: h,
                child: Text(
                  h,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              );
            }).toList(),
            onChanged: (val) => setState(() => _selectedWjHeader = val),
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: widget.onCancel, child: const Text("ANNULLA")),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: canConfirm
                    ? () {
                        widget.onConfirm({
                          'ID_Task': _selectedIdHeader!,
                          'W_j': _selectedWjHeader!,
                        });
                      }
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: colorScheme.outlineVariant.withValues(
                    alpha: 0.3,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text("CONFERMA"),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
