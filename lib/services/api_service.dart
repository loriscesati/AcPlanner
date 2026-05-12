import 'dart:convert';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import '../core/failure.dart';
import '../core/constants.dart';
import '../core/app_logger.dart';

class ApiService {
  final http.Client _client;
  String _currentPort = AppConstants.backendPort.toString();
  String? _lastPayloadMd5;

  ApiService({http.Client? client}) : _client = client ?? http.Client();

  String get baseUrl => "http://${AppConstants.backendHost}:$_currentPort";
  final Duration timeout = AppConstants.apiTimeout;

  void updatePort(int port) {
    _currentPort = port.toString();
    AppLogger.info('API', "Base URL aggiornato a $baseUrl");
  }

  Future<Result<bool>> checkHealth() async {
    try {
      final response = await _client
          .get(Uri.parse('$baseUrl/health'))
          .timeout(const Duration(seconds: 2));
      return Result.success(response.statusCode == 200);
    } catch (e) {
      return Result.error('Backend non raggiungibile', e);
    }
  }

  Future<Result<Map<String, dynamic>>> optimizePlanning({
    required List<Map<String, dynamic>> tasks,
    required Map<String, dynamic> globalSettings,
    required List<Map<String, dynamic>> capacityModifiers,
    required String startDate,
    bool repairAfterDrop = false,
  }) async {
    final url = '$baseUrl/optimize';
    final body = json.encode({
      'settings': globalSettings,
      'tasks': tasks,
      'capacity_modifiers': capacityModifiers,
      'start_date': startDate,
      'repairAfterDrop': repairAfterDrop,
    });

    final currentMd5 = md5.convert(utf8.encode(body)).toString();
    final isDiff = currentMd5 != _lastPayloadMd5;
    AppLogger.trace('API', '[PAYLOAD_SENT] md5=$currentMd5 changed=$isDiff');
    _lastPayloadMd5 = currentMd5;

    _logRequest('POST', url, body);

    try {
      final payloadBytes = utf8.encode(body).length;
      final source = repairAfterDrop ? "drag_drop" : "manual";
      AppLogger.info(
        'API',
        '[OPTIMIZE_POST_START] source=$source taskCount=${tasks.length} payloadBytes=$payloadBytes',
      );

      final response = await _client
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(timeout);

      AppLogger.trace(
        'API',
        '[OPTIMIZE_POST_HTTP_RESPONSE] statusCode=${response.statusCode} bodyLength=${response.bodyBytes.length}',
      );
      _logResponse('POST', url, response);

      if (response.statusCode == 200 || response.statusCode == 202) {
        try {
          final decoded = json.decode(response.body);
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

  Future<Result<Map<String, dynamic>>> getJobStatus(
    String jobId, {
    Map<String, dynamic>? lastResponse,
  }) async {
    final url = '$baseUrl/status/$jobId';
    _logRequest('GET', url);
    try {
      final response = await _client.get(Uri.parse(url)).timeout(timeout);

      if (response.statusCode == 200) {
        final body = json.decode(response.body);
        final bool isChanged =
            lastResponse == null || !isSemanticEqual(lastResponse, body);
        _logResponse('GET', url, response, logBody: isChanged);
        return Result.success(body);
      } else {
        return Result.error(_parseError(response));
      }
    } catch (e, stack) {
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
          if (errors.isNotEmpty)
            return "Dati non validi rilevati dal motore:\n${errors.join('\n')}";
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
    if (body != null && body.length < 500)
      AppLogger.trace('API', 'Body: $body');
  }

  void _logResponse(
    String method,
    String url,
    http.Response response, {
    bool logBody = true,
  }) {
    AppLogger.trace('API', 'HTTP RES: ${response.statusCode} $method $url');
    if (logBody) {
      if (response.body.length < 1000)
        AppLogger.trace('API', 'Body: ${response.body}');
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
}
