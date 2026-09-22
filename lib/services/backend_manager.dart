import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../core/constants.dart';
import '../core/app_logger.dart';
import 'api_service.dart';

class BackendManager {
  static const int _maxStderrLines = 500;
  bool _stderrBufferCappedLogged = false;
  Process? _process;
  Completer<int>? _portCompleter;

  final List<String> _stderrBuffer = [];

  Future<void> initBackend(ApiService apiService) async {
    try {
      final port = await startBackend();
      if (port != null) {
        apiService.updatePort(port);
        await Future.delayed(const Duration(milliseconds: 800));
      }
    } catch (e) {
      AppLogger.error('BACKEND', "Errore inizializzazione backend: $e");
      rethrow;
    }
  }

  Future<int?> startBackend() async {
    if (_process != null) return _portCompleter?.future;

    _portCompleter = Completer<int>();
    _stderrBuffer.clear();
    _stderrBufferCappedLogged = false;
    
    try {
      // Pulizia difensiva pre-avvio: verifica e liberazione porta
      await _ensurePortAvailable(AppConstants.backendPort);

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
          if (Platform.script.isScheme('file')) {
            searchStarts.add(File(Platform.script.toFilePath()).parent);
          }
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
        workingDir = backendDir.path;
        AppLogger.info('BACKEND', 'Path trovato: ${backendDir.path}');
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

      try {
        _process = await Process.start(
          execPath,
          args,
          workingDirectory: workingDir,
          environment: {'PYTHONIOENCODING': 'utf-8', 'PYTHONUTF8': '1'},
          runInShell: true,
        );
      } on ProcessException catch (pe) {
        AppLogger.error('BACKEND', 'ProcessException all\'avvio del backend: $pe');
        String errorCode = 'ERR_102';
        String errorMsg = 'Impossibile avviare il backend di calcolo. L\'esecuzione potrebbe essere bloccata dall\'antivirus, Windows Defender o Smart App Control.';
        
        if (pe.message.contains('cannot find the file') || pe.message.contains('impossibile trovare il file')) {
          errorCode = 'ERR_103';
          errorMsg = 'Eseguibile del backend non trovato o danneggiato.';
        } else if (pe.message.contains('Access is denied') || pe.message.contains('negato') || pe.message.contains('Control policy')) {
          errorCode = 'ERR_102';
          errorMsg = 'Avvio del backend bloccato dai controlli di sicurezza di Windows (Smart App Control, Windows Defender o Antivirus).';
        }
        
        throw BackendException(
          code: errorCode,
          message: errorMsg,
          details: 'Comando: ${pe.executable} ${pe.arguments.join(' ')}\nErrore OS: ${pe.message} (Codice: ${pe.errorCode})',
        );
      }

      // Usiamo LineSplitter per leggere l'output riga per riga in modo robusto
      _process!.stdout.transform(utf8.decoder).transform(LineSplitter()).listen((line) {
        if (line.isNotEmpty) AppLogger.backendLine(line);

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
        if (line.isNotEmpty) {
          AppLogger.warn('BACKEND', 'Backend Error: $line');
          _stderrBuffer.add(line);
          if (_stderrBuffer.length > _maxStderrLines) {
            if (!_stderrBufferCappedLogged) {
              _stderrBufferCappedLogged = true;
              debugPrint('[BACKEND_MANAGER] _stderrBuffer ha raggiunto la capienza massima ($_maxStderrLines righe), attivato ring buffer.');
            }
            _stderrBuffer.removeRange(0, _stderrBuffer.length - _maxStderrLines);
          }
        }
      });

      _process!.exitCode.then((code) {
        AppLogger.info('BACKEND', 'Backend terminato con codice: $code');
        _process = null;
        if (!(_portCompleter?.isCompleted ?? true)) {
          final stderrTrace = _stderrBuffer.join('\n');
          String errorCode = 'ERR_105';
          String errorMsg = 'Il backend si è arrestato improvvisamente.';
          
          if (stderrTrace.contains('ImportError: DLL load failed') || stderrTrace.contains('cp_model_helper')) {
            errorCode = 'ERR_101';
            errorMsg = 'Componente di sistema mancante: Microsoft Visual C++ Redistributable (x64) non installato sul PC.';
          } else if (code == 1 && stderrTrace.isEmpty) {
            errorCode = 'ERR_102';
            errorMsg = 'Il processo del backend è stato arrestato in modo anomalo (possibile blocco silenzioso dell\'antivirus o Smart App Control).';
          }
          
          _portCompleter!.completeError(BackendException(
            code: errorCode,
            message: errorMsg,
            details: stderrTrace.isNotEmpty ? stderrTrace : 'Nessun dettaglio diagnostico nello stderr. Codice di uscita: $code',
          ));
        }
      });

      // Timeout per il handshake (se dopo 30s non abbiamo la porta, falliamo)
      return _portCompleter!.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () {
          if (!(_portCompleter?.isCompleted ?? true)) {
            _portCompleter!.completeError(BackendException(
              code: 'ERR_104',
              message: 'Timeout durante l\'avvio e il collegamento con il backend di ottimizzazione.',
              details: 'Il processo è rimasto attivo ma non ha inviato l\'handshake della porta sulla console entro 30 secondi. Verificare i criteri del firewall locale.',
            ));
          }
          throw Exception("Backend startup timeout");
        },
      );

    } catch (e) {
      AppLogger.error('BACKEND', 'Eccezione durante l\'avvio del backend: $e');
      _process = null;
      if (!(_portCompleter?.isCompleted ?? true)) {
        _portCompleter!.completeError(e);
      }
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

  Future<bool> _isPortOccupied(int port) async {
    if (!Platform.isWindows) return false;
    try {
      final result = await Process.run('netstat', ['-ano']);
      final lines = result.stdout.toString().split('\n');
      final portPattern = ':$port ';
      for (var line in lines) {
        if (line.contains(portPattern) && line.contains('LISTENING')) {
          return true;
        }
      }
    } catch (e) {
      debugPrint('[PORT_CHECK] Errore verifica netstat porta $port: $e');
    }
    return false;
  }

  Future<void> _ensurePortAvailable(int port) async {
    if (!Platform.isWindows) return;

    final initialOccupied = await _isPortOccupied(port);
    if (!initialOccupied) {
      debugPrint(
        '[PORT_CHECK] porta=$port check=LIBERA taskkill=NON_ESEGUITO attesa=0.0s',
      );
      return;
    }

    String taskkillOutcome = 'FALLITO';
    try {
      final killResult =
          await Process.run('taskkill', ['/F', '/T', '/IM', 'ac_backend.exe']);
      taskkillOutcome = (killResult.exitCode == 0)
          ? 'SUCCESSO'
          : 'EXIT_${killResult.exitCode}';
    } catch (e) {
      taskkillOutcome = 'ECCEZIONE_$e';
    }

    final stopwatch = Stopwatch()..start();
    bool stillOccupied = true;
    while (stopwatch.elapsedMilliseconds < 3000) {
      await Future.delayed(const Duration(milliseconds: 300));
      if (!await _isPortOccupied(port)) {
        stillOccupied = false;
        break;
      }
    }

    final double secondsWaited = stopwatch.elapsedMilliseconds / 1000.0;
    debugPrint(
      '[PORT_CHECK] porta=$port check=OCCUPATA taskkill=$taskkillOutcome attesa=${secondsWaited.toStringAsFixed(1)}s esito_finale=${stillOccupied ? "BLOCCATA" : "LIBERATA"}',
    );

    if (stillOccupied) {
      throw BackendException(
        code: 'ERR_PORT_OCCUPIED',
        message:
            "Impossibile avviare il motore di calcolo: la porta locale è occupata da un processo precedente. Chiudere AcPlanner dal Task Manager (ac_backend.exe) e riavviare.",
      );
    }
  }
}

class BackendException implements Exception {
  final String code;
  final String message;
  final String? details;

  BackendException({
    required this.code,
    required this.message,
    this.details,
  });

  @override
  String toString() {
    if (details != null && details!.isNotEmpty) {
      return '[$code] $message\n\nDettagli:\n$details';
    }
    return '[$code] $message';
  }
}

