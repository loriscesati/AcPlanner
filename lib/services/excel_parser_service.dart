import 'dart:io';
import 'package:excel/excel.dart';
import '../models/planner_models.dart';

class ExcelParserService {
  /// Mappatura delle colonne Excel ai campi del modello
  static const Map<String, String> _columnMapping = {
    'Testo16': 'ID_Task',
    'Testo43': 'W_j',
    'Testo37': 'Due_Date',
  };

  /// Carica e parsa un file Excel localmente
  static List<Map<String, dynamic>> readExcelRows(String filePath) {
    final bytes = File(filePath).readAsBytesSync();
    final excel = Excel.decodeBytes(bytes);
    final List<Map<String, dynamic>> rows = [];

    // Assumiamo che i dati siano nel primo foglio
    final sheetName = excel.tables.keys.first;
    final table = excel.tables[sheetName]!;

    if (table.maxRows <= 1) return [];

    final headers = table.rows.first.map((cell) => cell?.value?.toString() ?? '').toList();

    for (int i = 1; i < table.maxRows; i++) {
      final row = table.rows[i];
      if (row.isEmpty || row.every((c) => c?.value == null)) continue;
      
      final Map<String, dynamic> rowData = {};
      for (int j = 0; j < headers.length; j++) {
        if (j < row.length) {
          rowData[headers[j]] = row[j]?.value;
        }
      }
      rows.add(rowData);
    }
    return rows;
  }

  /// Converte i dati grezzi in una lista di TaskModel
  static List<TaskModel> parseTasks(List<Map<String, dynamic>> rawRows, String? Function(dynamic) dueDateFormatter) {
    return rawRows.map((row) {
      final mappedRow = _applyMapping(row);
      
      // Formattazione data di scadenza
      if (mappedRow.containsKey('Due_Date')) {
        mappedRow['Due_Date'] = dueDateFormatter(mappedRow['Due_Date']);
      }
      
      return TaskModel.fromMap(mappedRow);
    }).toList();
  }

  static Map<String, dynamic> _applyMapping(Map<String, dynamic> row) {
    final Map<String, dynamic> mapped = Map<String, dynamic>.from(row);
    _columnMapping.forEach((oldKey, newKey) {
      if (mapped.containsKey(oldKey)) {
        mapped[newKey] = mapped.remove(oldKey);
      }
    });
    return mapped;
  }
}
