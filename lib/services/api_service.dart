import 'dart:convert';
import 'dart:async';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import '../core/failure.dart';
import '../core/constants.dart';
import '../core/app_logger.dart';

/// Funzione pura per la decodifica JSON in un Isolate di background.
Map<String, dynamic> _parseRawJson(String jsonString) {
  final decoded = json.decode(jsonString);
  if (decoded is Map<String, dynamic>) {
    return decoded;
  } else if (decoded is Map) {
    return Map<String, dynamic>.from(decoded);
  }
  return <String, dynamic>{};
}

class ApiService {
  http.Client _client;
  String _currentPort = AppConstants.backendPort.toString();
  String? _lastPayloadMd5;

  ApiService({http.Client? client}) : _client = client ?? http.Client();

  String get baseUrl => "http://${AppConstants.backendHost}:$_currentPort";
  final Duration timeout = AppConstants.apiTimeout;

  void updatePort(int port) {
    try {
      _client.close();
    } catch (e) {
      AppLogger.warn('API', "Errore durante la chiusura del vecchio client HTTP: $e");
    }
    _client = http.Client();
    _currentPort = port.toString();
    AppLogger.info('API', "Base URL aggiornato a $baseUrl (Client HTTP ricreato)");
  }

  Future<Result<bool>> checkHealth() async {
    final url = '$baseUrl/health';
    try {
      final response = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 2));
      return Result.success(response.statusCode == 200);
    } catch (e) {
      return Result.error('Backend non raggiungibile', e);
    }
  }

  Future<Result<Map<String, dynamic>>> getSettingsSchema() async {
    final url = '$baseUrl/settings/schema';
    AppLogger.trace('API', '🌐 [HTTP REQUEST] - GET verso $url');
    try {
      final response = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 4));
      AppLogger.trace('API', '✅ [HTTP RESPONSE] - Status Code: ${response.statusCode}');
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body) as Map<String, dynamic>;
        return Result.success(decoded);
      } else {
        return Result.error('Errore caricamento schema settings: ${response.statusCode}');
      }
    } catch (e) {
      AppLogger.error('API', '🚨 [HTTP CRASH] - Errore durante il recupero dello schema dal backend: $e');
      return Result.error('Impossibile connettersi per recuperare lo schema', e);
    }
  }

  Future<Result<Map<String, dynamic>>> getSolverSettingsRegistry() async {
    final url = '$baseUrl/solver-settings-schema';
    AppLogger.trace('API', '🌐 [HTTP REQUEST] - GET verso $url');
    try {
      final response = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 4));
      AppLogger.trace('API', '✅ [HTTP RESPONSE] - Status Code: ${response.statusCode}');
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body) as Map<String, dynamic>;
        return Result.success(decoded);
      } else {
        return Result.error('Errore caricamento solver settings schema: ${response.statusCode}');
      }
    } catch (e) {
      AppLogger.error('API', '🚨 [HTTP CRASH] - Errore durante il recupero del registry dal backend: $e');
      return Result.error('Impossibile connettersi per recuperare il registry', e);
    }
  }

  Future<Result<List<Map<String, dynamic>>>> getSolverSettingsMetadata() async {
    final url = '$baseUrl/api/solver-settings-metadata';
    AppLogger.trace('API', '🌐 [HTTP REQUEST] - GET verso $url');
    try {
      final response = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 4));
      AppLogger.trace('API', '✅ [HTTP RESPONSE] - Status Code: ${response.statusCode}');
      if (response.statusCode == 200) {
        final List<dynamic> decoded = json.decode(response.body) as List<dynamic>;
        final list = decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        return Result.success(list);
      } else {
        return Result.error('Errore caricamento solver settings metadata: ${response.statusCode}');
      }
    } catch (e) {
      AppLogger.error('API', '🚨 [HTTP CRASH] - Errore durante il recupero dei metadati dal backend: $e');
      return Result.error('Impossibile connettersi per recuperare i metadati del solver', e);
    }
  }

  Future<Result<Map<String, dynamic>>> optimizePlanning({
    required List<Map<String, dynamic>> tasks,
    required Map<String, dynamic> globalSettings,
    required List<Map<String, dynamic>> capacityModifiers,
    required String startDate,
  }) async {
    final fixedStartCount =
        tasks.where((t) => t['IsFixed'] == true).length;
    if (fixedStartCount > 0) {
      AppLogger.trace(
        'SOLVER',
        'Payload: $fixedStartCount cantieri con data fissa su ${tasks.length}',
      );
    }

    final url = '$baseUrl/optimize';
    final body = json.encode({
      'settings': globalSettings,
      'tasks': tasks,
      'capacity_modifiers': capacityModifiers,
      'start_date': startDate,
    });

    final currentMd5 = md5.convert(utf8.encode(body)).toString();
    final isDiff = currentMd5 != _lastPayloadMd5;
    AppLogger.trace('API', '[PAYLOAD_SENT] md5=$currentMd5 changed=$isDiff');
    _lastPayloadMd5 = currentMd5;

    _logRequest('POST', url, body);
    AppLogger.trace('API', '🌐 [HTTP REQUEST] - POST verso $url');

    try {
      final payloadBytes = utf8.encode(body).length;
      AppLogger.info(
        'API',
        '[OPTIMIZE_POST_START] source=manual taskCount=${tasks.length} payloadBytes=$payloadBytes',
      );

      final response = await _client
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(timeout);

      AppLogger.trace('API', '✅ [HTTP RESPONSE] - Status Code: ${response.statusCode}');
      AppLogger.trace(
        'API',
        '[OPTIMIZE_POST_HTTP_RESPONSE] statusCode=${response.statusCode} bodyLength=${response.bodyBytes.length}',
      );
      _logResponse('POST', url, response);

      if (response.statusCode == 200 || response.statusCode == 202) {
        try {
          // Deserializzazione eseguita in un Isolate per non bloccare il thread UI (Azione 2)
          final decoded = await Isolate.run(() => _parseRawJson(response.body));
          final jobId = decoded['job_id'];
          if (jobId == null || jobId.toString().isEmpty) {
            AppLogger.error(
              'API',
              '[JOB_ID_INVALID] rawResponse=${response.body}',
            );
            return Result.error('ID Job non valido ricevuto dal backend');
          }
          AppLogger.info(
            'API',
            '[OPTIMIZE_POST_PARSED] ok=true jobId=$jobId error=null',
          );
          return Result.success(decoded);
        } catch (e, stack) {
          final stackTop = stack.toString().split('\n').first;
          AppLogger.error(
            'API',
            '[OPTIMIZE_EXCEPTION] phase=parse type=${e.runtimeType} message="$e" stackTop="$stackTop"',
          );
          return Result.error('Errore durante il parsing della risposta', e);
        }
      } else {
        final errorMsg = _parseError(response);
        AppLogger.warn(
          'API',
          '[OPTIMIZE_POST_PARSED] ok=false jobId=null error="$errorMsg"',
        );
        return Result.error(errorMsg);
      }
    } catch (e, stack) {
      AppLogger.error('API', '🚨 [HTTP CRASH] - Errore durante la comunicazione con FastAPI: $e');
      final stackTop = stack.toString().split('\n').first;
      AppLogger.error(
        'API',
        '[OPTIMIZE_EXCEPTION] phase=post type=${e.runtimeType} message="$e" stackTop="$stackTop"',
      );
      return Result.error(
        'Impossibile raggiungere il server backend. Verifica che sia avviato.',
        e,
      );
    }
  }

  Future<Result<Map<String, dynamic>>> recomputePlanning({
    required List<Map<String, dynamic>> tasks,
    required Map<String, dynamic> globalSettings,
    required List<Map<String, dynamic>> capacityModifiers,
    required String startDate,
    required List<Map<String, dynamic>> schedule,
  }) async {
    final url = '$baseUrl/recompute';
    final body = json.encode({
      'settings': globalSettings,
      'tasks': tasks,
      'capacity_modifiers': capacityModifiers,
      'start_date': startDate,
      'schedule': schedule,
    });

    _logRequest('POST', url, body);
    try {
      final response = await _client
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(timeout);

      if (response.statusCode == 200) {
        final decoded = await Isolate.run(() => _parseRawJson(response.body));
        return Result.success(decoded);
      } else {
        return Result.error(_parseError(response));
      }
    } catch (e) {
      return Result.error('Errore durante il ricalcolo dei dati sul backend', e);
    }
  }

  Future<Result<Map<String, dynamic>>> getJobStatus(
    String jobId, {
    Map<String, dynamic>? lastResponse,
  }) async {
    final url = '$baseUrl/status/$jobId';
    _logRequest('GET', url);
    AppLogger.trace('API', '🌐 [HTTP REQUEST] - GET verso $url');
    try {
      final response = await _client.get(Uri.parse(url)).timeout(timeout);
      AppLogger.trace('API', '✅ [HTTP RESPONSE] - Status Code: ${response.statusCode}');

      if (response.statusCode == 200) {
        // Deserializzazione eseguita in un Isolate per non bloccare il thread UI (Azione 2)
        final body = await Isolate.run(() => _parseRawJson(response.body));
        try {
          _validateJobStatusSchema(body);
        } catch (e) {
          AppLogger.error('API', '🚨 [SCHEMA CONVALIDATION FAILURE] - $e');
          return Result.error(e.toString());
        }
        final bool isChanged =
            lastResponse == null || !isSemanticEqual(lastResponse, body);
        _logResponse('GET', url, response, logBody: isChanged);
        return Result.success(body);
      } else {
        return Result.error(_parseError(response));
      }
    } catch (e, stack) {
      AppLogger.error('API', '🚨 [HTTP CRASH] - Errore durante la comunicazione con FastAPI: $e');
      final stackTop = stack.toString().split('\n').first;
      AppLogger.error(
        'API',
        '[OPTIMIZE_EXCEPTION] phase=poll type=${e.runtimeType} message="$e" stackTop="$stackTop"',
      );
      return Result.error(
        'Errore di comunicazione durante il controllo stato job',
        e,
      );
    }
  }

  Future<Result<bool>> stopOptimization(String jobId) async {
    final url = '$baseUrl/optimize/stop/$jobId';
    _logRequest('POST', url);
    AppLogger.trace('API', '🌐 [HTTP REQUEST] - POST verso $url');
    try {
      final response = await _client.post(Uri.parse(url)).timeout(timeout);
      AppLogger.trace('API', '✅ [HTTP RESPONSE] - Status Code: ${response.statusCode}');
      if (response.statusCode == 200) {
        return Result.success(true);
      } else {
        return Result.error(_parseError(response));
      }
    } catch (e) {
      AppLogger.error('API', '🚨 [HTTP CRASH] - Errore durante la richiesta di stop: $e');
      return Result.error('Errore di comunicazione durante la richiesta di interruzione', e);
    }
  }

  String _parseError(http.Response response) {
    try {
      final data = json.decode(response.body);
      if (data is Map && data.containsKey('detail')) {
        final detail = data['detail'];
        if (detail is List) {
          // Formato Pydantic (422 Unprocessable Entity)
          final List<String> errors = [];
          for (var err in detail) {
            if (err is Map) {
              final List locList = err['loc'] as List? ?? [];
              // Saltiamo il primo elemento ("body" o "query") per chiarezza
              final loc =
                  locList.isNotEmpty &&
                      (locList[0] == 'body' || locList[0] == 'query')
                  ? locList.skip(1).join(' > ')
                  : locList.join(' > ');

              final msg = err['msg'] ?? 'dato non valido';
              errors.add('$loc: $msg');
            }
          }
          if (errors.isNotEmpty) {
            return "Dati non validi rilevati dal motore:\n${errors.join('\n')}";
          }
        } else if (detail is String) {
          return detail;
        }
      }
    } catch (_) {}

    // Fallback se il body non è JSON o non ha 'detail'
    return "Errore del server (${response.statusCode}): ${response.body.isNotEmpty ? response.body : 'Nessuna risposta'}";
  }

  bool isSemanticEqual(Map<String, dynamic> a, Map<String, dynamic> b) {
    return a['status'] == b['status'] &&
        a['progress'] == b['progress'] &&
        a['error'] == b['error'] &&
        (a['schedule'] == null) == (b['schedule'] == null);
  }

  void _logRequest(String method, String url, [String? body]) {
    AppLogger.trace('API', 'HTTP REQ: $method $url');
    if (body != null && body.length < 500) {
      AppLogger.trace('API', 'Body: $body');
    }
  }

  void _logResponse(
    String method,
    String url,
    http.Response response, {
    bool logBody = true,
  }) {
    AppLogger.trace('API', 'HTTP RES: ${response.statusCode} $method $url');
    if (logBody) {
      if (response.body.length < 1000) {
        AppLogger.trace('API', 'Body: ${response.body}');
      }
    } else {
      // Log compatto se invariato
      try {
        final data = json.decode(response.body);
        AppLogger.trace(
          'API',
          'STATUS unchanged: ${data['status']} ${data['progress']}%',
        );
      } catch (_) {
        AppLogger.trace('API', 'STATUS unchanged (payload non decodificabile)');
      }
    }
  }

  void _validateJobStatusSchema(Map<String, dynamic> body) {
    final status = body['status']?.toString();
    if (status == 'done') {
      final schedule = body['schedule'];
      if (schedule is! List) {
        throw const FormatException("Lo schema di risposta non è valido: 'schedule' deve essere una lista.");
      }
      final tasks = body['tasks'];
      if (tasks is! List) {
        throw const FormatException("Lo schema di risposta non è valido: 'tasks' deve essere una lista.");
      }
      final formattedResults = body['formatted_results'];
      if (formattedResults is! List) {
        throw const FormatException("Lo schema di risposta non è valido: 'formatted_results' deve essere una lista.");
      }
      for (var day in formattedResults) {
        if (day is! Map) {
          throw const FormatException("Lo schema di risposta non è valido: ogni giorno in 'formatted_results' deve essere un oggetto.");
        }
        final slots = day['slots'];
        if (slots is! List) {
          throw const FormatException("Lo schema di risposta non è valido: 'slots' deve essere una lista.");
        }
        for (var slot in slots) {
          if (slot != null && slot is! Map) {
            throw const FormatException("Lo schema di risposta non è valido: ogni elemento in 'slots' deve essere null o un oggetto/mappa.");
          }
        }
      }
    }
  }

  void validateIncomingPayload(Map<String, dynamic> data) {
    final status = data['status']?.toString();
    if (status != 'done' && status != 'completed' && status != 'OPTIMAL' && status != 'FEASIBLE' && status != 'success') return;

    if (!data.containsKey('kpis') || data['kpis'] is! Map) {
      throw PayloadInconsistencyException(
        "Campo 'kpis' mancante o non valido",
        "Trovato: ${data['kpis']?.runtimeType}",
      );
    }
    if (!data.containsKey('gantt_grid') || data['gantt_grid'] is! List) {
      throw PayloadInconsistencyException(
        "Campo 'gantt_grid' mancante o non valido",
        "Trovato: ${data['gantt_grid']?.runtimeType}",
      );
    }
    if (!data.containsKey('schedule') || data['schedule'] is! List) {
      throw PayloadInconsistencyException(
        "Campo 'schedule' mancante o non valido",
        "Trovato: ${data['schedule']?.runtimeType}",
      );
    }

    final kpis = data['kpis'] as Map;
    final expectedKpis = [
      'plannedHours',
      'theoreticalCapacity',
      'saturationIndex',
      'completionRate',
      'completedTasks',
      'totalProjects',
      'vansAvailable',
      'vansTotal',
      'vansUtilization',
      'warningMezzi',
      'isCapacityZero',
      'isTaskTotalZero',
      'totalNeededDays',
      'totalPlannedDays',
      'tasksWithMultiBlock',
    ];
    for (final key in expectedKpis) {
      if (!kpis.containsKey(key)) {
        throw PayloadInconsistencyException("KPI '$key' mancante nei dati ricevuti dal backend");
      }
    }

    final schedule = data['schedule'] as List;
    for (var i = 0; i < schedule.length; i++) {
      final entry = schedule[i];
      if (entry is! Map) {
        throw PayloadInconsistencyException(
          "Elemento $i in 'schedule' non è un oggetto/mappa",
          "Trovato: ${entry.runtimeType}",
        );
      }
      if (entry['task_id'] is! String) {
        throw PayloadInconsistencyException(
          "Cantiere non valido all'indice $i dello schedule",
          "task_id non è una String: ${entry['task_id']?.runtimeType}",
        );
      }
      if (entry['hours'] is! num) {
        throw PayloadInconsistencyException(
          "Ore non valide all'indice $i dello schedule",
          "hours non è un num: ${entry['hours']?.runtimeType}",
        );
      }
    }

    final ganttGrid = data['gantt_grid'] as List;
    for (var i = 0; i < ganttGrid.length; i++) {
      final day = ganttGrid[i];
      if (day is! Map) {
        throw PayloadInconsistencyException(
          "Giorno $i in 'gantt_grid' non è un oggetto/mappa",
          "Trovato: ${day.runtimeType}",
        );
      }
      if (day['date'] is! String) {
        throw PayloadInconsistencyException(
          "Data non valida all'indice $i di gantt_grid",
          "date non è una String: ${day['date']?.runtimeType}",
        );
      }
      if (day['cells'] is! List) {
        throw PayloadInconsistencyException(
          "Celle non valide all'indice $i di gantt_grid",
          "cells non è una List: ${day['cells']?.runtimeType}",
        );
      }
    }
  }
}

class PayloadInconsistencyException implements Exception {
  final String message;
  final String details;

  PayloadInconsistencyException(this.message, [this.details = '']);

  @override
  String toString() => 'PayloadInconsistencyException: $message\nDetails: $details';
}
