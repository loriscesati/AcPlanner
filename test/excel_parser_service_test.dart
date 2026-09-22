import 'dart:io';
import 'dart:convert';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ac_planner/models/planner_models.dart';
import 'package:ac_planner/services/excel_parser_service.dart';
import 'package:ac_planner/core/app_logger.dart';

void main() {
  group('ExcelParserService.buildExportablePayload - Test Unitari', () {
    
    test('Verifica generazione degli header corretti e conformi per la tabella Tasks', () {
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [
          TaskModel(
            id: 'Task1',
            wJ: 8.0, // 8 ore
            dueDate: '2026-05-30',
            priorita: 3,
            isFixed: true,
            nMaxLocalJ: 2,
            startDateUserJ: '2026-05-22',
            deadlineJ: '2026-05-28',
            idCommessa: 'Commessa1',
            idLavorazione: 'Lav1',
            nTecnici: 2,
            preemptionLock: true,
            maxDeviationJ: 5,
            workingDaysNeeded: 3,
            workingDaysPlanned: 2,
            isStarted: true,
            isCompletedReal: false,
            isCompletedSolver: true,
            progressReal: 0.75,
          )
        ],
        schedule: [],
        saturationPercentage: 0.85,
        completionPercentage: 0.90,
        completedProjectsCount: 1,
        totalProjectsCount: 2,
        totalNeededDays: 10,
        totalPlannedDays: 8,
        projects: [],
        modifiers: {},
      );

      final tasksTable = payload['Tasks'];
      expect(tasksTable, isNotNull, reason: 'La tabella Tasks non deve essere null');
      
      final expectedHeaders = [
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

      expect(tasksTable!.headers, equals(expectedHeaders), 
          reason: 'Gli header della tabella Tasks non corrispondono a quelli attesi');

      // Verifica dimensionale su tutte le righe di Tasks
      for (int i = 0; i < tasksTable.rows.length; i++) {
        final row = tasksTable.rows[i];
        if (row.length != tasksTable.headers.length) {
          fail(
            "MISMATCH COLONNE in Tasks - RIGA INDEX: $i ha ${row.length} colonne, "
            "mentre gli header ne indicano ${tasksTable.headers.length}.\n"
            "Header: ${tasksTable.headers}\n"
            "Riga: $row"
          );
        }
      }
    });

    test('Verifica generazione righe coerenti per la tabella Schedule', () {
      final now = DateTime(2026, 5, 22);
      final scheduleEntry = ScheduleEntry(
        date: now,
        technicianId: 'TechA',
        taskId: 'Task1',
        hours: 6.5,
        workingDaysNeeded: 4,
        workingDaysPlanned: 3,
        isCompletedReal: true,
        isCompletedSolver: false,
        progressReal: 0.9,
      );

      final payload = ExcelParserService.buildExportablePayload(
        tasks: [],
        schedule: [scheduleEntry],
        saturationPercentage: 0.5,
        completionPercentage: 0.5,
        completedProjectsCount: 0,
        totalProjectsCount: 0,
        totalNeededDays: 0,
        totalPlannedDays: 0,
        projects: [],
        modifiers: {},
      );

      final scheduleTable = payload['Schedule'];
      expect(scheduleTable, isNotNull, reason: 'La tabella Schedule non deve essere null');
      expect(scheduleTable!.rows.length, equals(1), reason: 'La tabella Schedule deve contenere esattamente 1 riga');

      final row = scheduleTable.rows.first;
      expect(row[0], equals('2026-05-22'), reason: 'Data dell\'entry pianificata coerente');
      expect(row[1], equals('TechA'), reason: 'ID Tecnico coerente con l\'entry');
      expect(row[2], equals('Task1'), reason: 'ID Task coerente con l\'entry');
      expect(row[3], equals(6.5), reason: 'Ore Lavorate pianificate coerenti con l\'entry');
      expect(row[4], equals(4), reason: 'Giorni Necessari coerenti con l\'entry');
      expect(row[5], equals(3), reason: 'Giorni Pianificati coerenti con l\'entry');
      expect(row[6], equals(true), reason: 'Stato Completato Reale coerente');
      expect(row[7], equals(false), reason: 'Stato Completato Solver coerente');
      expect(row[8], equals(0.9), reason: 'Percentuale Avanzamento coerente');

      // Verifica dimensionale su tutte le righe di Schedule
      for (int i = 0; i < scheduleTable.rows.length; i++) {
        final r = scheduleTable.rows[i];
        if (r.length != scheduleTable.headers.length) {
          fail(
            "MISMATCH COLONNE in Schedule - RIGA INDEX: $i ha ${r.length} colonne, "
            "mentre gli header ne indicano ${scheduleTable.headers.length}.\n"
            "Header: ${scheduleTable.headers}\n"
            "Riga: $r"
          );
        }
      }
    });

    test('Verifica gestione KPI vuoti senza generare crash', () {
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [],
        schedule: [],
        saturationPercentage: 0.0,
        completionPercentage: 0.0,
        completedProjectsCount: 0,
        totalProjectsCount: 0,
        totalNeededDays: 0,
        totalPlannedDays: 0,
        projects: [], // Lista dei progetti vuota
        modifiers: {},
      );

      final kpiTable = payload['KPI'];
      expect(kpiTable, isNotNull, reason: 'La tabella KPI non deve essere null');
      expect(kpiTable!.rows.isNotEmpty, isTrue, reason: 'Le righe delle metriche globali predefinite devono essere presenti anche senza progetti');

      // Verifica dimensionale su tutte le righe di KPI
      for (int i = 0; i < kpiTable.rows.length; i++) {
        final r = kpiTable.rows[i];
        if (r.length != kpiTable.headers.length) {
          fail(
            "MISMATCH COLONNE in KPI - RIGA INDEX: $i ha ${r.length} colonne, "
            "mentre gli header ne indicano ${kpiTable.headers.length}.\n"
            "Header: ${kpiTable.headers}\n"
            "Riga: $r"
          );
        }
      }
    });

    test('Verifica gestione CapacityModifiers vuoti', () {
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [],
        schedule: [],
        saturationPercentage: 0.0,
        completionPercentage: 0.0,
        completedProjectsCount: 0,
        totalProjectsCount: 0,
        totalNeededDays: 0,
        totalPlannedDays: 0,
        projects: [],
        modifiers: {}, // Modifiers vuoti
      );

      final modTable = payload['CapacityModifiers'];
      expect(modTable, isNotNull, reason: 'La tabella CapacityModifiers non deve essere null');
      expect(modTable!.rows.isEmpty, isTrue, reason: 'Le righe dei modificatori devono essere vuote');
      expect(modTable.headers.isNotEmpty, isTrue, reason: 'Gli header di CapacityModifiers devono essere presenti anche se vuota');
    });

    test('Verifica rigorosa che ogni riga di ogni tabella abbia la stessa identica lunghezza dell\'header correlato (Prevenzione disallineamenti)', () {
      final now = DateTime(2026, 5, 22);
      
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [
          TaskModel(id: 'T1', wJ: 120.0),
          TaskModel(id: 'T2', wJ: 240.0),
        ],
        schedule: [
          ScheduleEntry(date: now, technicianId: 'TechA', taskId: 'T1', hours: 4.0),
          ScheduleEntry(date: now, technicianId: 'TechB', taskId: 'T2', hours: 8.0),
        ],
        saturationPercentage: 0.75,
        completionPercentage: 0.80,
        completedProjectsCount: 1,
        totalProjectsCount: 2,
        totalNeededDays: 5,
        totalPlannedDays: 4,
        projects: [
          ProjectDetail(
            id: 'P1',
            plannedHours: 4.0,
            totalHours: 4.0,
            isStarted: true,
            isCompletedReal: true,
            isCompletedSolver: true,
            progressReal: 1.0,
            dueDate: '2026-05-25',
            workingDaysNeeded: 1,
            workingDaysPlanned: 1,
          ),
          ProjectDetail(
            id: 'P2',
            plannedHours: 8.0,
            totalHours: 10.0,
            isStarted: true,
            isCompletedReal: false,
            isCompletedSolver: false,
            progressReal: 0.8,
            dueDate: '2026-05-26',
            workingDaysNeeded: 2,
            workingDaysPlanned: 2,
          ),
        ],
        modifiers: {
          now: DayCapacityModifiers(
            tecnicoIndisponibile: 1,
            chiusuraAziendale: false,
            meccanico: 0,
            demo: 1,
            straordinario: OvertimeConfig(numTecnici: 2, mezzaGiornata: true),
          ),
          now.add(const Duration(days: 1)): DayCapacityModifiers(
            tecnicoIndisponibile: 0,
            chiusuraAziendale: true,
            meccanico: 1,
            demo: 0,
            straordinario: null,
          ),
        },
      );

      // Iteriamo su tutte le tabelle ed eseguiamo la verifica dimensionale
      payload.forEach((tableName, table) {
        for (int i = 0; i < table.rows.length; i++) {
          final row = table.rows[i];
          if (row.length != table.headers.length) {
            fail(
              "MISMATCH COLONNE RILEVATO! TABELLA: '$tableName', RIGA INDEX: $i ha ${row.length} colonne, "
              "mentre gli header indicano ${table.headers.length} colonne.\n"
              "Header della tabella: ${table.headers}\n"
              "Contenuto della riga: $row"
            );
          }
        }
      });
    });

    test('Verifica export CSV: creazione file, presenza header, encoding leggibile ed escaping corretto', () async {
      final tempDir = Directory.systemTemp.createTempSync('acplanner_csv_test_');
      AppLogger.info('TEST_CSV_EXPORT', 'Path temporaneo usato nei test CSV: ${tempDir.path}');
      
      final baseFilePath = '${tempDir.path}/test_export';
      
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [
          TaskModel(
            id: 'Task_Con_Virgola_E_Apici',
            wJ: 1.0,
            idCommessa: 'Commessa, con, virgole',
            idLavorazione: 'Lav "con apici"',
          )
        ],
        schedule: [],
        saturationPercentage: 0.0,
        completionPercentage: 0.0,
        completedProjectsCount: 0,
        totalProjectsCount: 0,
        totalNeededDays: 0,
        totalPlannedDays: 0,
        projects: [],
        modifiers: {},
      );

      final resultPaths = await ExcelParserService.exportToCSV(payload, baseFilePath);
      AppLogger.info('TEST_CSV_EXPORT', 'Nomi file creati: $resultPaths');

      // 1. Verifica creazione file (Tasks, Schedule, KPI, CapacityModifiers, Gantt)
      expect(resultPaths.length, equals(5), reason: 'Dovrebbero essere stati generati esattamente 5 file CSV');
      for (var path in resultPaths) {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: 'Il file CSV $path dovrebbe esistere sul disco');
        expect(file.lengthSync(), greaterThan(0), reason: 'Il file CSV $path deve avere dimensione > 0 immediatamente (flushed)');
      }

      // Verifica presenza del file capacity (CapacityModifiers)
      final capacityFilePath = resultPaths.firstWhere((p) => p.toLowerCase().contains('capacity'));
      expect(File(capacityFilePath).existsSync(), isTrue, reason: 'Il file CSV CapacityModifiers dovrebbe esistere');

      // 2. Verifica presenza header & encoding/testo leggibile
      final tasksFilePath = resultPaths.firstWhere((p) => p.toLowerCase().contains('tasks'));
      final tasksFile = File(tasksFilePath);
      final lines = tasksFile.readAsLinesSync(encoding: utf8);
      
      expect(lines.isNotEmpty, isTrue, reason: 'Il file Tasks CSV non dovrebbe essere vuoto');
      expect(lines.first, contains('ID Task,Ore WJ,Due Date'), reason: 'La prima riga deve contenere gli header attesi');

      // 3. Verifica escaping di celle con virgole e doppi apici
      final taskLine = lines[1];
      expect(taskLine, contains('"Commessa, con, virgole"'), reason: 'Il campo con virgole deve essere racchiuso tra doppi apici');
      expect(taskLine, contains('"Lav ""con apici"""'), reason: 'I doppi apici all\'interno della cella devono essere escaped come doppi doppi apici e la cella quotata');

      // Pulizia directory temporanea
      tempDir.deleteSync(recursive: true);
    });

    test('Verifica export XLSX: creazione workbook, numero sheet e corrispondenza nomi sheet previsti', () async {
      final tempDir = Directory.systemTemp.createTempSync('acplanner_xlsx_test_');
      AppLogger.info('TEST_XLSX_EXPORT', 'Path temporaneo usato nei test XLSX: ${tempDir.path}');
      
      final filePath = '${tempDir.path}/test_export.xlsx';
      
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [],
        schedule: [],
        saturationPercentage: 0.0,
        completionPercentage: 0.0,
        completedProjectsCount: 0,
        totalProjectsCount: 0,
        totalNeededDays: 0,
        totalPlannedDays: 0,
        projects: [],
        modifiers: {},
      );

      final resultPath = await ExcelParserService.exportToXLSX(payload, filePath);
      AppLogger.info('TEST_XLSX_EXPORT', 'File Excel creato: $resultPath');

      // 1. Verifica creazione workbook
      final file = File(resultPath);
      expect(file.existsSync(), isTrue, reason: 'Il file XLSX generato deve esistere');

      // 2. Verifica numero e nomi degli sheet leggendo il file generato
      final bytes = file.readAsBytesSync();
      final excel = Excel.decodeBytes(bytes);

      expect(excel.tables.length, equals(5), reason: 'Il workbook deve contenere esattamente i 5 fogli di lavoro attesi');

      final expectedSheets = ['Tasks', 'Schedule', 'KPI', 'CapacityModifiers', 'Gantt'];
      for (var name in expectedSheets) {
        expect(excel.tables.containsKey(name), isTrue, reason: 'Il foglio di lavoro $name deve essere presente nel workbook');
      }

      // Pulizia directory temporanea
      tempDir.deleteSync(recursive: true);
    });

    test('Verifica gestione errore per percorso non valido (lancio di ExportException)', () async {
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [],
        schedule: [],
        saturationPercentage: 0.0,
        completionPercentage: 0.0,
        completedProjectsCount: 0,
        totalProjectsCount: 0,
        totalNeededDays: 0,
        totalPlannedDays: 0,
        projects: [],
        modifiers: {},
      );

      // Percorso non valido con caratteri non consentiti
      final invalidPath = 'C:\\invalid_dir_???\\invalid_file_***.xlsx';

      expect(
        () async => await ExcelParserService.exportToXLSX(payload, invalidPath),
        throwsA(isA<ExportException>()),
      );
    });

    test('Verifica retry su nome alternativo per file XLSX bloccato', () async {
      final tempDir = Directory.systemTemp.createTempSync('acplanner_xlsx_lock_test_');
      final filePath = '${tempDir.path}/test_export.xlsx';
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [],
        schedule: [],
        saturationPercentage: 0.0,
        completionPercentage: 0.0,
        completedProjectsCount: 0,
        totalProjectsCount: 0,
        totalNeededDays: 0,
        totalPlannedDays: 0,
        projects: [],
        modifiers: {},
      );

      // 1. Primo export normale
      final firstPath = await ExcelParserService.exportToXLSX(payload, filePath);
      expect(File(firstPath).existsSync(), isTrue);

      // 2. Blocca il file aprendolo con lock esclusivo simulando Excel su Windows
      final lockedFile = File(firstPath);
      final raf = lockedFile.openSync(mode: FileMode.write);
      raf.lockSync(FileLock.exclusive);

      try {
        // 3. Secondo export: deve rilevare il blocco e salvare su _(1).xlsx
        final secondPath = await ExcelParserService.exportToXLSX(payload, filePath);
        expect(secondPath, contains('_(1).xlsx'));
        expect(File(secondPath).existsSync(), isTrue);
        expect(File(secondPath).lengthSync(), greaterThan(0));
      } finally {
        raf.closeSync();
        tempDir.deleteSync(recursive: true);
      }
    });

    test('Verifica retry sincronizzato e atomico su tutti i CSV se un file è bloccato', () async {
      final tempDir = Directory.systemTemp.createTempSync('acplanner_csv_lock_test_');
      final baseFilePath = '${tempDir.path}/test_export';
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [],
        schedule: [],
        saturationPercentage: 0.0,
        completionPercentage: 0.0,
        completedProjectsCount: 0,
        totalProjectsCount: 0,
        totalNeededDays: 0,
        totalPlannedDays: 0,
        projects: [],
        modifiers: {},
      );

      // 1. Primo export normale (tutti senza suffisso)
      final firstPaths = await ExcelParserService.exportToCSV(payload, baseFilePath);
      expect(firstPaths.length, 5);

      // 2. Blocca solo uno dei file (es. il primo, tasks)
      final fileToLock = File(firstPaths.first);
      final raf = fileToLock.openSync(mode: FileMode.write);
      raf.lockSync(FileLock.exclusive);

      try {
        // 3. Secondo export: deve rilevare il blocco su quel file e salvare TUTTI i 5 CSV con suffisso _(1)
        final secondPaths = await ExcelParserService.exportToCSV(payload, baseFilePath);
        expect(secondPaths.length, 5);
        for (final p in secondPaths) {
          expect(p, contains('_(1).csv'), reason: 'Tutti i file CSV devono avere suffisso consistente _(1)');
          expect(File(p).existsSync(), isTrue);
          expect(File(p).lengthSync(), greaterThan(0));
        }
      } finally {
        raf.closeSync();
        tempDir.deleteSync(recursive: true);
      }
    });

    test('Verifica fallimento con messaggio esplicativo se tutti i tentativi alternativi sono bloccati', () async {
      final tempDir = Directory.systemTemp.createTempSync('acplanner_xlsx_all_locked_');
      final filePath = '${tempDir.path}/test_export.xlsx';
      final payload = ExcelParserService.buildExportablePayload(
        tasks: [],
        schedule: [],
        saturationPercentage: 0.0,
        completionPercentage: 0.0,
        completedProjectsCount: 0,
        totalProjectsCount: 0,
        totalNeededDays: 0,
        totalPlannedDays: 0,
        projects: [],
        modifiers: {},
      );

      // Blocca il file base e tutti i 5 candidati _(1) ... _(5)
      final List<RandomAccessFile> lockedHandles = [];
      try {
        final firstPath = await ExcelParserService.exportToXLSX(payload, filePath);
        final cleanPath = firstPath.replaceAll('\\', '/');
        final base = cleanPath.substring(0, cleanPath.length - '.xlsx'.length);

        final raf0 = File(firstPath).openSync(mode: FileMode.write);
        raf0.lockSync(FileLock.exclusive);
        lockedHandles.add(raf0);

        for (int i = 1; i <= 5; i++) {
          final altFile = File('${base}_($i).xlsx');
          altFile.writeAsStringSync('busy');
          final raf = altFile.openSync(mode: FileMode.write);
          raf.lockSync(FileLock.exclusive);
          lockedHandles.add(raf);
        }

        expect(
          () async => await ExcelParserService.exportToXLSX(payload, filePath),
          throwsA(predicate((e) =>
              e is ExportException &&
              (e.message.contains('Excel') || e.message.contains('bloccato')))),
        );
      } finally {
        for (final h in lockedHandles) {
          try {
            h.closeSync();
          } catch (_) {}
        }
        tempDir.deleteSync(recursive: true);
      }
    });

    test('Verifica blocco importazione se dimensione file supera 25 MB', () {
      final tempDir = Directory.systemTemp.createTempSync('acplanner_size_test_');
      final bigFile = File('${tempDir.path}/huge_file.xlsx');
      final raf = bigFile.openSync(mode: FileMode.write);
      raf.truncateSync(ExcelParserService.MAX_IMPORT_FILE_BYTES + 1024);
      raf.closeSync();

      try {
        expect(
          () => ExcelParserService.readExcelRows(bigFile.path),
          throwsA(predicate((e) =>
              e is FormatException &&
              e.message.contains("File troppo grande per l'importazione (max 25 MB)"))),
        );
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });
  });
}


