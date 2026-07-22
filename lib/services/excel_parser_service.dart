import 'dart:io';
import 'dart:convert';
import 'package:excel/excel.dart';
import 'package:archive/archive.dart';
import '../models/planner_models.dart';
import '../core/app_logger.dart';
import '../state/layout_state.dart' show ProjectDetail;
import '../widgets/gantt/gantt_layout_engine.dart';
import 'package:collection/collection.dart';

/// Eccezione specifica per errori riscontrati durante l'esportazione dei dati.
class ExportException implements Exception {
  final String message;
  final String technicalDetails;

  ExportException(this.message, this.technicalDetails);

  @override
  String toString() => message;
}

/// Eccezione lanciata se mancano colonne necessarie durante l'ingestion Excel
class MissingColumnsException implements Exception {
  final List<String> headers;
  final String filePath;

  MissingColumnsException(this.headers, this.filePath);

  @override
  String toString() => "Colonne richieste non trovate nel file Excel.";
}

/// Rappresenta una tabella tabulare con intestazioni e righe per l'esportazione.
class TabularTable {
  final String name;
  final List<String> headers;
  final List<List<dynamic>> rows;

  TabularTable({
    required this.name,
    required this.headers,
    required this.rows,
  }) {
    assert(headers.isNotEmpty, 'Le intestazioni non possono essere vuote nella tabella $name');
    for (int i = 0; i < rows.length; i++) {
      assert(rows[i].length == headers.length,
          'La riga $i della tabella $name ha lunghezza ${rows[i].length}, attesa ${headers.length}');
    }
  }
}

class ExcelParserService {
  /// Mappatura delle colonne Excel ai campi del modello
  static const Map<String, String> _columnMapping = {
    'Testo16': 'ID_Task',
    'ID Task': 'ID_Task',
    'Testo43': 'W_j',
    'Ore WJ': 'W_j',
    'Testo37': 'Due_Date',
    'Due Date': 'Due_Date',
    'Is Fixed': 'IsFixed',
    'N Max Local': 'N_max_local_j',
    'Start Date User': 'StartDate_User_j',
    'Deadline': 'Deadline_j',
    'ID Commessa': 'ID_Commessa',
    'ID Lavorazione': 'ID_Lavorazione',
    'N Tecnici': 'N_Tecnici',
    'Preemption Lock': 'Preemption_Lock',
    'Max Deviation': 'Max_Deviation_j',
    'Working Days Needed': 'working_days_needed',
    'Working Days Planned': 'working_days_planned',
    'Is Started': 'is_started',
    'Is Completed Real': 'is_completed_real',
    'Is Completed Solver': 'is_completed_solver',
    'Progress Real': 'progress_real',
    'Testo41': 'venditore',
    'Venditore': 'venditore',
  };

  /// Carica e parsa un file Excel localmente
  /// Carica e parsa un file Excel, CSV o ODS localmente
  static List<Map<String, dynamic>> readExcelRows(String filePath) {
    final ext = filePath.split('.').last.toLowerCase();
    
    if (ext == 'csv') {
      return _readCsvRows(filePath);
    }
    if (ext == 'ods') {
      return _readOdsRows(filePath);
    }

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

  static List<Map<String, dynamic>> _readCsvRows(String filePath) {
    final file = File(filePath);
    final bytes = file.readAsBytesSync();
    
    // Tenta prima UTF-8, in caso di errore (invalid character) usa Latin-1 (ISO-8859-1)
    String content;
    try {
      content = const Utf8Codec(allowMalformed: false).decode(bytes);
    } catch (_) {
      content = latin1.decode(bytes);
    }
    
    final lines = content.split(RegExp(r'\r?\n'));
    if (lines.isEmpty) return [];
    
    // Rimuove righe vuote in fondo
    while (lines.isNotEmpty && lines.last.trim().isEmpty) {
      lines.removeLast();
    }
    if (lines.isEmpty) return [];

    // Rilevamento automatico del separatore basato sulla prima riga (intestazioni)
    final firstLine = lines.first;
    String sep = ';'; // Delimitatore predefinito per sistemi italiani
    int countSemicolon = ';'.allMatches(firstLine).length;
    int countComma = ','.allMatches(firstLine).length;
    int countTab = '\t'.allMatches(firstLine).length;
    
    if (countComma > countSemicolon && countComma > countTab) {
      sep = ',';
    } else if (countTab > countSemicolon && countTab > countComma) {
      sep = '\t';
    }

    AppLogger.info('DATA_IMPORT', 'CSV separatore rilevato: "$sep" (semicolon=$countSemicolon, comma=$countComma, tab=$countTab)');

    final headers = _parseCsvLine(firstLine, sep);
    final List<Map<String, dynamic>> rows = [];
    
    for (int i = 1; i < lines.length; i++) {
      final line = lines[i];
      if (line.trim().isEmpty) continue;
      
      final fields = _parseCsvLine(line, sep);
      final Map<String, dynamic> rowData = {};
      for (int j = 0; j < headers.length; j++) {
        if (j < fields.length) {
          rowData[headers[j]] = fields[j];
        }
      }
      rows.add(rowData);
    }
    
    return rows;
  }

  static List<String> _parseCsvLine(String line, String sep) {
    final List<String> result = [];
    final int len = line.length;
    
    int i = 0;
    while (i < len) {
      while (i < len && line[i] == ' ' && line[i] != sep) {
        i++;
      }
      
      if (i >= len) {
        result.add('');
        break;
      }
      
      if (line[i] == '"') {
        i++;
        final buffer = StringBuffer();
        bool inQuotes = true;
        while (i < len && inQuotes) {
          if (line[i] == '"') {
            if (i + 1 < len && line[i + 1] == '"') {
              buffer.write('"');
              i += 2;
            } else {
              inQuotes = false;
              i++;
            }
          } else {
            buffer.write(line[i]);
            i++;
          }
        }
        result.add(buffer.toString());
        
        while (i < len && line[i] != sep) {
          i++;
        }
        if (i < len) i++;
      } else {
        final start = i;
        while (i < len && line[i] != sep) {
          i++;
        }
        final val = line.substring(start, i).trim();
        result.add(val);
        if (i < len) i++;
      }
    }
    
    if (line.isNotEmpty && line[line.length - 1] == sep) {
      result.add('');
    }
    
    return result;
  }

  static List<Map<String, dynamic>> _readOdsRows(String filePath) {
    final bytes = File(filePath).readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);
    
    ArchiveFile? contentFile;
    for (final file in archive) {
      if (file.name == 'content.xml') {
        contentFile = file;
        break;
      }
    }
    
    if (contentFile == null) {
      throw Exception("Impossibile trovare content.xml nell'archivio ODS");
    }
    
    final contentXml = utf8.decode(contentFile.content as List<int>);
    final List<Map<String, dynamic>> rows = [];
    
    final tableRegExp = RegExp(r'<table:table\b[^>]*>(.*?)</table:table>', dotAll: true);
    final tableMatches = tableRegExp.allMatches(contentXml);
    if (tableMatches.isEmpty) return [];
    
    final firstTableXml = tableMatches.first.group(1) ?? '';
    
    final rowRegExp = RegExp(r'<table:table-row\b[^>]*>(.*?)</table:table-row>', dotAll: true);
    final rowMatches = rowRegExp.allMatches(firstTableXml);
    final List<List<String>> parsedGrid = [];
    
    final cellRegExp = RegExp(r'<table:table-cell\b([^>]*?)>(.*?)</table:table-cell>|<table:table-cell\b([^>]*?)\s*/>', dotAll: true);
    final textRegExp = RegExp(r'<text:p\b[^>]*>(.*?)</text:p>', dotAll: true);
    final repeatedRegExp = RegExp(r'table:number-columns-repeated="(\d+)"');
    final officeValueRegExp = RegExp(r'office:value="([^"]*)"');
    final officeStringValueRegExp = RegExp(r'office:string-value="([^"]*)"');

    for (final rowMatch in rowMatches) {
      final rowXml = rowMatch.group(1) ?? '';
      final List<String> parsedRow = [];
      
      final cellMatches = cellRegExp.allMatches(rowXml);
      for (final cellMatch in cellMatches) {
        final attrs = (cellMatch.group(1) ?? cellMatch.group(3) ?? '');
        final cellBody = cellMatch.group(2) ?? '';
        
        int repeated = 1;
        final repMatch = repeatedRegExp.firstMatch(attrs);
        if (repMatch != null) {
          repeated = int.tryParse(repMatch.group(1) ?? '1') ?? 1;
        }
        
        String val = '';
        final textMatch = textRegExp.firstMatch(cellBody);
        if (textMatch != null) {
          val = textMatch.group(1) ?? '';
          val = val.replaceAll(RegExp(r'<[^>]*>'), '');
        } else {
          final stringValMatch = officeStringValueRegExp.firstMatch(attrs);
          if (stringValMatch != null) {
            val = stringValMatch.group(1) ?? '';
          } else {
            final valMatch = officeValueRegExp.firstMatch(attrs);
            if (valMatch != null) {
              val = valMatch.group(1) ?? '';
            }
          }
        }
        
        val = val
            .replaceAll('&amp;', '&')
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>')
            .replaceAll('&quot;', '"')
            .replaceAll('&apos;', "'");

        for (int r = 0; r < repeated; r++) {
          parsedRow.add(val);
        }
      }
      
      if (parsedRow.isNotEmpty && parsedRow.any((c) => c.isNotEmpty)) {
        parsedGrid.add(parsedRow);
      }
    }
    
    if (parsedGrid.isEmpty) return [];
    
    final headers = parsedGrid.first;
    
    for (int i = 1; i < parsedGrid.length; i++) {
      final gridRow = parsedGrid[i];
      final Map<String, dynamic> rowData = {};
      for (int j = 0; j < headers.length; j++) {
        if (j < gridRow.length) {
          rowData[headers[j]] = gridRow[j];
        }
      }
      rows.add(rowData);
    }
    
    return rows;
  }

  /// Converte i dati grezzi in una lista di TaskModel
  static List<TaskModel> parseTasks(
    List<Map<String, dynamic>> rawRows,
    String? Function(dynamic) dueDateFormatter, {
    Map<String, String>? customMapping,
    String filePath = '',
  }) {
    if (rawRows.isEmpty) {
      throw const FormatException("Il file caricato è vuoto o non contiene righe di dati valide.");
    }

    final firstRow = rawRows.first;
    final mappedKeys = _applyMapping(firstRow, customMapping).keys.toList();
    
    final hasId = mappedKeys.contains('ID_Task');
    final hasWj = mappedKeys.contains('W_j');
    
    if (!hasId || !hasWj) {
      final headers = firstRow.keys.map((k) => k.toString()).toList();
      throw MissingColumnsException(headers, filePath);
    }

    return rawRows.map((row) {
      final mappedRow = _applyMapping(row, customMapping);
      
      // Formattazione data di scadenza
      if (mappedRow.containsKey('Due_Date')) {
        mappedRow['Due_Date'] = dueDateFormatter(mappedRow['Due_Date']);
      }
      
      // Converti W_j da minuti a ore (Excel -> App)
      if (mappedRow.containsKey('W_j')) {
        final double rawVal = TaskModel.parseAsDouble(mappedRow['W_j']);
        mappedRow['W_j'] = rawVal / 60.0;
      }
      
      return TaskModel.fromMap(mappedRow);
    }).toList();
  }

  static Map<String, dynamic> _applyMapping(Map<String, dynamic> row, [Map<String, String>? customMapping]) {
    final Map<String, dynamic> mapped = {};
    row.forEach((key, value) {
      mapped[key.trim()] = value;
    });

    if (customMapping != null) {
      customMapping.forEach((newKey, oldKey) {
        if (mapped.containsKey(oldKey)) {
          mapped[newKey] = mapped[oldKey];
        }
      });
    }

    _columnMapping.forEach((oldKey, newKey) {
      if (mapped.containsKey(oldKey) && !mapped.containsKey(newKey)) {
        mapped[newKey] = mapped[oldKey];
      }
    });
    return mapped;
  }

  // --- FUNZIONALITÀ DI ESPORTAZIONE (PROMPT 7, 8, 9) ---

  /// Costruisce una struttura tabellare intermedia esportabile a partire dai dati dell'applicazione.
  static Map<String, TabularTable> buildExportablePayload({
    required List<TaskModel> tasks,
    required List<ScheduleEntry>? schedule,
    required double saturationPercentage,
    required double completionPercentage,
    required int completedProjectsCount,
    required int totalProjectsCount,
    required int totalNeededDays,
    required int totalPlannedDays,
    required List<ProjectDetail> projects,
    required Map<DateTime, DayCapacityModifiers> modifiers,
    int nMax = 10,
  }) {
    final Map<String, TabularTable> tables = {};

    // 1. Tabella Tasks
    final taskHeaders = [
      'ID Task',
      'Ore WJ',
      'Due Date',
      'Priorita',
      'Is Fixed',
      'N Max Local',
      'Start Date User',
      'Deadline',
      'ID Commessa',
      'ID Lavorazione',
      'N Tecnici',
      'Preemption Lock',
      'Max Deviation',
      'Working Days Needed',
      'Working Days Planned',
      'Is Started',
      'Is Completed Real',
      'Is Completed Solver',
      'Progress Real'
    ];
    final List<List<dynamic>> taskRows = [];
    for (var t in tasks) {
      taskRows.add([
        t.id,
        t.hours,
        t.dueDate ?? '',
        t.priorita,
        t.isFixed,
        t.nMaxLocalJ ?? '',
        t.startDateUserJ ?? '',
        t.deadlineJ ?? '',
        t.idCommessa ?? '',
        t.idLavorazione ?? '',
        t.nTecnici,
        t.preemptionLock,
        t.maxDeviationJ ?? '',
        t.workingDaysNeeded,
        t.workingDaysPlanned,
        t.isStarted,
        t.isCompletedReal,
        t.isCompletedSolver,
        t.progressReal,
      ]);
    }
    tables['Tasks'] = TabularTable(name: 'Tasks', headers: taskHeaders, rows: taskRows);

    // 2. Tabella Schedule
    final scheduleHeaders = [
      'Data',
      'ID Tecnico',
      'ID Task',
      'Ore Lavorate',
      'Giorni Necessari',
      'Giorni Pianificati',
      'Completato Reale',
      'Completato Solver',
      'Avanzamento'
    ];
    final List<List<dynamic>> scheduleRows = [];
    if (schedule != null) {
      for (var s in schedule) {
        scheduleRows.add([
          s.date.toIso8601String().split('T')[0],
          s.technicianId,
          s.taskId,
          s.hours,
          s.workingDaysNeeded,
          s.workingDaysPlanned,
          s.isCompletedReal,
          s.isCompletedSolver,
          s.progressReal,
        ]);
      }
    }
    tables['Schedule'] = TabularTable(name: 'Schedule', headers: scheduleHeaders, rows: scheduleRows);

    // 3. Tabella KPI
    final kpiHeaders = [
      'ID Cantiere / Metrica',
      'Ore Pianificate / Valore',
      'Ore Totali',
      'Stato Avvio',
      'Completato Reale',
      'Completato Solver',
      'Progresso Reale',
      'Scadenza',
      'Giorni Necessari',
      'Giorni Pianificati'
    ];
    final List<List<dynamic>> kpiRows = [
      ['METRICHE GLOBALI', '', '', '', '', '', '', '', '', ''],
      ['Saturazione Giornate Tecnico', '${(saturationPercentage * 100).toStringAsFixed(1)}%', '', '', '', '', '', '', '', ''],
      ['Completamento Ore Task', '${(completionPercentage * 100).toStringAsFixed(1)}%', '', '', '', '', '', '', '', ''],
      ['Cantieri Completati', '$completedProjectsCount su $totalProjectsCount', '', '', '', '', '', '', '', ''],
      ['Giornate Totali Necessarie', totalNeededDays, '', '', '', '', '', '', '', ''],
      ['Giornate Totali Pianificate', totalPlannedDays, '', '', '', '', '', '', '', ''],
      ['', '', '', '', '', '', '', '', '', ''],
      ['DETTAGLIO CANTIERI', '', '', '', '', '', '', '', '', ''],
    ];
    for (var p in projects) {
      kpiRows.add([
        p.id,
        p.plannedHours,
        p.totalHours,
        p.isStarted ? 'SI' : 'NO',
        p.isCompletedReal ? 'SI' : 'NO',
        p.isCompletedSolver ? 'SI' : 'NO',
        p.progressReal,
        p.dueDate ?? '',
        p.workingDaysNeeded,
        p.workingDaysPlanned,
      ]);
    }
    tables['KPI'] = TabularTable(name: 'KPI', headers: kpiHeaders, rows: kpiRows);

    // 4. Tabella CapacityModifiers
    final modifierHeaders = [
      'Data',
      'Tecnici Indisponibili',
      'Chiusura Aziendale',
      'Meccanico',
      'Demo',
      'Straordinario Tecnici',
      'Straordinario Mezza Giornata'
    ];
    final List<List<dynamic>> modifierRows = [];
    final sortedDates = modifiers.keys.toList()..sort();
    for (var date in sortedDates) {
      final mod = modifiers[date]!;
      modifierRows.add([
        date.toIso8601String().split('T')[0],
        mod.tecnicoIndisponibile,
        mod.chiusuraAziendale ? 'SI' : 'NO',
        mod.meccanico,
        mod.demo,
        mod.straordinario?.numTecnici ?? 0,
        mod.straordinario != null ? (mod.straordinario!.mezzaGiornata ? 'SI' : 'NO') : 'NO',
      ]);
    }
    tables['CapacityModifiers'] = TabularTable(name: 'CapacityModifiers', headers: modifierHeaders, rows: modifierRows);

    // 5. Tabella Gantt (identica al layout grafico del Gantt)
    final List<String> ganttHeaders = ['Data'];
    for (int i = 1; i <= nMax; i++) {
      ganttHeaders.add('Tek. $i');
    }

    final List<List<dynamic>> ganttRows = [];
    final ganttLayout = GanttLayoutEngine.calculate(
      tasks: tasks,
      schedule: schedule,
      nMax: nMax,
      modifiers: modifiers,
    );

    for (final day in ganttLayout.days) {
      final List<dynamic> row = [];
      row.add(day.date.toIso8601String().split('T')[0]);
      
      for (int col = 0; col < nMax; col++) {
        final cell = day.cells.firstWhereOrNull((c) => c.colIndex == col);
        if (cell == null) {
          row.add('');
        } else {
          switch (cell.type) {
            case GanttCellType.task:
              row.add(cell.taskId ?? '');
              break;
            case GanttCellType.companyClose:
              row.add('Chiusura');
              break;
            case GanttCellType.absence:
              row.add('Assente');
              break;
            case GanttCellType.demo:
              row.add('Demo');
              break;
            case GanttCellType.holiday:
              row.add('Festa');
              break;
            case GanttCellType.error:
              row.add('Errore: ${cell.errorMsg ?? ''}');
              break;
            default:
              row.add('');
          }
        }
      }
      ganttRows.add(row);
    }
    tables['Gantt'] = TabularTable(name: 'Gantt', headers: ganttHeaders, rows: ganttRows);

    // Audit e Log dei Metadati Generati
    tables.forEach((name, table) {
      AppLogger.info('EXPORT_SERVICE', 'Tabella generata: $name');
      AppLogger.info('EXPORT_SERVICE', 'Colonne (${table.headers.length}): ${table.headers.join(", ")}');
      AppLogger.info('EXPORT_SERVICE', 'Numero righe: ${table.rows.length}');
      if (table.rows.isEmpty) {
        AppLogger.warn('EXPORT_SERVICE', 'WARNING: La tabella $name è vuota!');
      }
    });

    return tables;
  }

  /// Esporta le tabelle in più file CSV UTF-8.
  static List<String> exportToCSV(Map<String, TabularTable> payload, String baseFilePath) {
    try {
      final yyyyMm = _getYearMonth(payload);
      AppLogger.info('EXPORT_SERVICE', 'Avvio export CSV su path base: $baseFilePath con periodo $yyyyMm');
      final List<String> generatedPaths = [];
      
      final cleanPath = baseFilePath.replaceAll('\\', '/');
      final lastSlash = cleanPath.lastIndexOf('/');
      final String dirPath = lastSlash != -1 ? cleanPath.substring(0, lastSlash) : '.';

      payload.forEach((name, table) {
        String customName;
        if (name == 'Tasks') {
          customName = 'acplanner_tasks_$yyyyMm';
        } else if (name == 'Schedule') {
          customName = 'acplanner_schedule_$yyyyMm';
        } else if (name == 'KPI') {
          customName = 'acplanner_kpi_$yyyyMm';
        } else if (name == 'CapacityModifiers') {
          customName = 'acplanner_capacity_$yyyyMm';
        } else {
          customName = 'acplanner_${name.toLowerCase()}_$yyyyMm';
        }

        final filePath = '$dirPath/$customName.csv';
        final file = File(filePath);
        final buffer = StringBuffer();
        
        // Intestazioni
        final headerLine = table.headers.map((h) => _toCsvValue(h)).join(',');
        buffer.writeln(headerLine);
        
        // Righe
        for (var row in table.rows) {
          final rowLine = row.map((cell) => _toCsvValue(cell)).join(',');
          buffer.writeln(rowLine);
        }
        
        file.writeAsStringSync(buffer.toString(), encoding: utf8);
        
        // Sanity checks di correttezza e persistenza file
        assert(file.existsSync(), 'Il file CSV non è stato creato correttamente: $filePath');
        
        final lines = file.readAsLinesSync(encoding: utf8);
        final firstLine = lines.isNotEmpty ? lines.first : '';
        assert(firstLine == headerLine, 'La prima riga del file CSV generato non corrisponde agli header previsti!');
        
        AppLogger.info('EXPORT_SERVICE', '[CSV_WRITTEN] path=$filePath lines=${table.rows.length + 1}');
        AppLogger.info('EXPORT_SERVICE', '[CSV_HEADER] preview=$firstLine');
        AppLogger.info('EXPORT_SERVICE', 'Filename finale export: $customName.csv');
        
        generatedPaths.add(filePath);
      });
      
      return generatedPaths;
    } catch (e, stack) {
      _handleExportError(e, stack, baseFilePath, 'Export CSV');
    }
  }

  /// Esporta le tabelle in un unico file Excel (.xlsx).
  static String exportToXLSX(Map<String, TabularTable> payload, String filePath) {
    String finalFilePath = filePath;
    try {
      final yyyyMm = _getYearMonth(payload);
      AppLogger.info('EXPORT_SERVICE', 'Avvio export XLSX su path: $filePath con periodo $yyyyMm');
      
      final cleanPath = filePath.replaceAll('\\', '/');
      final lastSlash = cleanPath.lastIndexOf('/');
      final String dirPath = lastSlash != -1 ? cleanPath.substring(0, lastSlash) : '.';
      
      final customName = 'acplanner_export_$yyyyMm.xlsx';
      finalFilePath = '$dirPath/$customName';
      
      final excel = Excel.createExcel();
      
      payload.forEach((name, table) {
        final sheet = excel[name];
        
        // Scrive gli header
        sheet.appendRow(table.headers.map((h) => _toCellValue(h)).toList());
        
        // Scrive le righe
        for (var row in table.rows) {
          sheet.appendRow(row.map((c) => _toCellValue(c)).toList());
        }
        
        // Calcola larghezze e fa l'auto-fit delle colonne
        _autoFitColumns(sheet, table.headers, table.rows);
        
        AppLogger.info('EXPORT_SERVICE', '[SHEET_WRITTEN] name=$name rows=${table.rows.length}');
      });
      
      // Elimina il foglio di default 'Sheet1'
      if (excel.tables.containsKey('Sheet1')) {
        excel.delete('Sheet1');
      }
      
      final file = File(finalFilePath);
      final bytes = excel.encode();
      if (bytes != null) {
        file.writeAsBytesSync(bytes);
      }
      
      // Sanity checks
      assert(file.existsSync(), 'Il file Excel non è stato creato correttamente: $finalFilePath');
      assert(excel.tables.length == payload.length, 
          'Il numero di fogli nel workbook (${excel.tables.length}) non corrisponde a quello atteso (${payload.length})');
      
      AppLogger.info('EXPORT_SERVICE', '[XLSX_WRITTEN] path=$finalFilePath bytes=${file.lengthSync()} sheets=${excel.tables.keys.toList()}');
      AppLogger.info('EXPORT_SERVICE', 'Filename finale export: $customName');
      
      return finalFilePath;
    } catch (e, stack) {
      _handleExportError(e, stack, finalFilePath, 'Export XLSX');
    }
  }

  // --- HELPERS INTERNI ---

  static String _toCsvValue(dynamic value) {
    if (value == null) return '';
    
    String str;
    if (value is double) {
      str = value.toStringAsFixed(4).replaceAll(RegExp(r'\.?0+$'), '');
    } else {
      str = value.toString();
    }
    
    // Quoting sicuro per celle con virgole, punti e virgola, a-capo o doppi apici
    if (str.contains(',') || str.contains(';') || str.contains('\n') || str.contains('\r') || str.contains('"')) {
      str = '"${str.replaceAll('"', '""')}"';
    }
    
    return str;
  }

  static CellValue _toCellValue(dynamic value) {
    if (value == null) {
      return TextCellValue('');
    }
    if (value is String) {
      return TextCellValue(value);
    }
    if (value is int) {
      return IntCellValue(value);
    }
    if (value is double) {
      return DoubleCellValue(value);
    }
    if (value is bool) {
      return BoolCellValue(value);
    }
    return TextCellValue(value.toString());
  }

  static void _autoFitColumns(Sheet sheet, List<String> headers, List<List<dynamic>> rows) {
    for (int colIndex = 0; colIndex < headers.length; colIndex++) {
      int maxLen = headers[colIndex].length;
      for (var row in rows) {
        if (colIndex < row.length) {
          final valStr = row[colIndex]?.toString() ?? '';
          if (valStr.length > maxLen) {
            maxLen = valStr.length;
          }
        }
      }
      double calculatedWidth = (maxLen + 3).toDouble();
      // Applica un clamp per ragioni di leggibilità
      if (calculatedWidth < 10.0) calculatedWidth = 10.0;
      if (calculatedWidth > 45.0) calculatedWidth = 45.0;
      sheet.setColumnWidth(colIndex, calculatedWidth);
    }
  }

  static String _getYearMonth(Map<String, TabularTable> payload) {
    // 1. Cerca in CapacityModifiers
    final capModTable = payload['CapacityModifiers'];
    if (capModTable != null && capModTable.rows.isNotEmpty) {
      for (var row in capModTable.rows) {
        if (row.isNotEmpty && row[0] != null) {
          final dateStr = row[0].toString();
          final parts = dateStr.split('-');
          if (parts.length >= 2) {
            final year = parts[0];
            final month = parts[1].padLeft(2, '0');
            if (year.length == 4 && month.length == 2) {
              return '$year$month';
            }
          }
        }
      }
    }

    // 2. Cerca in Schedule
    final schedTable = payload['Schedule'];
    if (schedTable != null && schedTable.rows.isNotEmpty) {
      for (var row in schedTable.rows) {
        if (row.isNotEmpty && row[0] != null) {
          final dateStr = row[0].toString();
          final parts = dateStr.split('-');
          if (parts.length >= 2) {
            final year = parts[0];
            final month = parts[1].padLeft(2, '0');
            if (year.length == 4 && month.length == 2) {
              return '$year$month';
            }
          }
        }
      }
    }

    // 3. Fallback alla data odierna
    final now = DateTime.now();
    final year = now.year.toString();
    final month = now.month.toString().padLeft(2, '0');
    return '$year$month';
  }

  static Never _handleExportError(dynamic e, StackTrace stack, String targetPath, String operation) {
    AppLogger.error('EXPORT_SERVICE', 'OPERAZIONE FALLITA: $operation su path: $targetPath');
    AppLogger.error('EXPORT_SERVICE', 'Dettagli tecnici errore: $e');
    AppLogger.error('EXPORT_SERVICE', 'Stacktrace completo:\n$stack');

    String userMessage = "Si è verificato un errore imprevisto durante l'esportazione.";
    final techDetails = e.toString();

    if (e is FileSystemException) {
      final osError = e.osError;
      final errorCode = osError?.errorCode ?? -1;
      final errorMsg = '${e.message.toLowerCase()} ${osError?.message.toLowerCase() ?? ""}';

      if (errorCode == 32 || errorMsg.contains('being used by another process') || errorMsg.contains('sharing violation')) {
        userMessage = "Il file è attualmente aperto o bloccato da un altro programma (es. Excel). Chiudilo e riprova.";
      } else if (errorCode == 5 || errorCode == 13 || errorMsg.contains('permission denied') || errorMsg.contains('access is denied')) {
        userMessage = "Accesso negato o permessi insufficienti. Verifica che la cartella sia scrivibile e che il file non sia bloccato.";
      } else if (errorCode == 123 || errorMsg.contains('invalid argument') || errorMsg.contains('filename') || errorMsg.contains('invalid path') || errorMsg.contains('charset')) {
        userMessage = "Il percorso o il nome del file non è valido. Rimuovi eventuali caratteri speciali.";
      } else if (errorMsg.contains('no such file or directory') || errorCode == 2 || errorCode == 3) {
        userMessage = "La cartella di destinazione selezionata non esiste o il percorso è errato.";
      } else {
        userMessage = "Errore del sistema operativo durante la scrittura del file: ${e.message}";
      }
    } else {
      userMessage = "Errore durante la codifica o la scrittura dei dati dell'esportazione: $e";
    }

    throw ExportException(userMessage, techDetails);
  }
}
