import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../core/constants.dart';
import '../core/app_logger.dart';

class BackendManager {
  Process? _process;
  Completer<int>? _portCompleter;

  Future<int?> startBackend() async {
    if (_process != null) return _portCompleter?.future;

    _portCompleter = Completer<int>();
    
    try {
      String execPath;
      String? workingDir;
      List<String> args = [];

      if (kDebugMode) {
        AppLogger.info('BACKEND', 'Ricerca cartella backend in modalità DEBUG...');
        Directory? backendDir;
        
        // Euristiche di ricerca per trovare la root del progetto
        List<Directory> searchStarts = [];
        
        // 1. Dallo script corrente (spesso lib/main.dart in debug)
        try {
          searchStarts.add(File(Platform.script.toFilePath()).parent);
        } catch (_) {}
        
        // 2. Dalla Current Working Directory
        searchStarts.add(Directory.current);
        
        // 3. Dall'eseguibile (utile se lanciato da IDE/Debugger)
        try {
          searchStarts.add(File(Platform.resolvedExecutable).parent);
        } catch (_) {}

        final List<String> attemptedPaths = [];
        for (var start in searchStarts) {
          Directory current = start;
          while (true) {
            attemptedPaths.add(current.path);
            final candidate = Directory('${current.path}${Platform.pathSeparator}backend');
            if (candidate.existsSync()) {
              backendDir = candidate;
              break;
            }
            final parent = current.parent;
            if (parent.path == current.path) break; // Root del disco
            current = parent;
          }
          if (backendDir != null) break;
        }
        if (backendDir == null) {
          final errorMsg = "CARTELLA BACKEND NON TROVATA!\n\n"
              "L'applicazione non riesce a trovare la cartella 'backend' necessaria per il calcolo.\n"
              "Percorsi analizzati (risalendo alla root):\n"
              "${attemptedPaths.take(5).join('\n')}\n...\n\n"
              "Assicurati che la cartella 'backend' sia presente nella root del progetto.";
          AppLogger.error('BACKEND', errorMsg);
          throw Exception(errorMsg);
        }
        
        execPath = AppConstants.pythonCommand;
        args = ['main.py'];
        workingDir = backendDir!.path;
        AppLogger.info('BACKEND', 'Path trovato: ${backendDir!.path}');
        AppLogger.info('BACKEND', 'Comando: $execPath ${args.join(' ')}');
      } else {
        // MODALITÀ RELEASE: Estraiamo l'eseguibile dagli asset e lo lanciamo
        AppLogger.info('BACKEND', 'Avvio in modalità RELEASE...');
        final appDir = await getApplicationSupportDirectory();
        final exeFile = File('${appDir.path}${Platform.pathSeparator}ac_backend.exe');

        final byteData = await rootBundle.load('assets/bin/ac_backend.exe');
        final assetLength = byteData.lengthInBytes;

        if (!await exeFile.exists() || await exeFile.length() != assetLength) {
          AppLogger.info('BACKEND', 'Aggiornamento/Estrazione backend standalone dagli asset (Dimensione: $assetLength bytes)...');
          await exeFile.writeAsBytes(
            byteData.buffer.asUint8List(byteData.offsetInBytes, byteData.lengthInBytes),
            flush: true,
          );
          AppLogger.info('BACKEND', 'Aggiornamento completato: ${exeFile.path}');
        }

        execPath = exeFile.path;
        args = [];
        workingDir = appDir.path;
        AppLogger.info('BACKEND', 'Path: $execPath');
      }

      _process = await Process.start(
        execPath,
        args,
        workingDirectory: workingDir,
        runInShell: true,
      );

      // Usiamo LineSplitter per leggere l'output riga per riga in modo robusto
      _process!.stdout.transform(utf8.decoder).transform(LineSplitter()).listen((line) {
        if (line.isNotEmpty) AppLogger.trace('BACKEND', 'Backend Log: $line');
        
        // Handshake della porta
        if (line.contains("ACPLANNER_PORT:")) {
          final portStr = line.split("ACPLANNER_PORT:").last.trim();
          final port = int.tryParse(portStr);
          if (port != null && !(_portCompleter?.isCompleted ?? true)) {
            _portCompleter!.complete(port);
          }
        }
      });

      _process!.stderr.transform(utf8.decoder).transform(LineSplitter()).listen((line) {
        if (line.isNotEmpty) AppLogger.warn('BACKEND', 'Backend Error: $line');
      });

      _process!.exitCode.then((code) {
        AppLogger.info('BACKEND', 'Backend terminato con codice: $code');
        _process = null;
        if (!(_portCompleter?.isCompleted ?? true)) {
          _portCompleter!.completeError("Backend terminato con codice $code");
        }
      });

      // Timeout per il handshake (se dopo 10s non abbiamo la porta, falliamo)
      return _portCompleter!.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () {
          if (!(_portCompleter?.isCompleted ?? true)) {
            _portCompleter!.completeError("Timeout durante il handshake della porta del backend");
          }
          throw Exception("Backend startup timeout");
        },
      );

    } catch (e) {
      AppLogger.error('BACKEND', 'Eccezione durante l\'avvio del backend: $e');
      _process = null;
      rethrow;
    }
  }

  void stopBackend() {
    if (_process != null) {
      _process!.kill();
      _process = null;
      // Su Windows, kill() a volte non basta per sotto-processi python/uvicorn
      if (Platform.isWindows) {
        killBackendProcesses();
      }
    }
  }

  Future<void> killBackendProcesses() async {
    try {
      final port = AppConstants.backendPort;
      if (Platform.isWindows) {
        // 1. Trova i PID associati alla porta tramite netstat
        final result = await Process.run('netstat', ['-ano']);
        final lines = result.stdout.toString().split('\n');
        
        final pids = <String>{};
        final portPattern = ':$port '; // Spazio finale per evitare match parziali (es :8000 vs :80001)
        
        for (var line in lines) {
          if (line.contains(portPattern) && line.contains('LISTENING')) {
            final parts = line.trim().split(RegExp(r'\s+'));
            if (parts.length >= 5) {
              pids.add(parts.last);
            }
          }
        }

        if (pids.isEmpty) {
          AppLogger.info('BACKEND', "Nessun processo trovato sulla porta $port.");
          return;
        }

        // 2. Kill dei PID trovati
        for (var pid in pids) {
          AppLogger.info('BACKEND', "Tentativo chiusura forzata processo PID: $pid");
          await Process.run('taskkill', ['/F', '/T', '/PID', pid]);
        }
        
        // 3. Piccolo delay per rilascio socket
        await Future.delayed(const Duration(seconds: 1));
        AppLogger.info('BACKEND', "Pulizia porta $port completata.");
      } else {
        await Process.run('fuser', ['-k', '$port/tcp']);
      }
    } catch (e) {
      AppLogger.error('BACKEND', "Errore durante la pulizia dei processi: $e");
    }
  }
}
