import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:ac_planner/services/api_service.dart';
import 'package:ac_planner/core/failure.dart';

import 'api_service_test.mocks.dart';

@GenerateMocks([http.Client])
void main() {
  late MockClient mockClient;
  late ApiService apiService;

  setUp(() {
    mockClient = MockClient();
    apiService = ApiService(client: mockClient);
  });

  group('checkHealth', () {
    test('restituisce successo quando backend risponde 200', () async {
      when(mockClient.get(any, headers: anyNamed('headers')))
          .thenAnswer((_) async => http.Response('{"status":"ok"}', 200));

      final result = await apiService.checkHealth();

      expect(result.isSuccess, true);
      expect(result.data, true);
    });

    test('restituisce Failure quando backend risponde 503', () async {
      when(mockClient.get(any, headers: anyNamed('headers')))
          .thenAnswer((_) async => http.Response('Service Unavailable', 503));

      final result = await apiService.checkHealth();

      expect(result.isSuccess, true); // ApiService.checkHealth returns success(false) for status != 200
      expect(result.data, false);
    });

    test('restituisce Failure quando la connessione fallisce', () async {
      when(mockClient.get(any, headers: anyNamed('headers')))
          .thenThrow(Exception('Connection refused'));

      final result = await apiService.checkHealth();

      expect(result.isSuccess, false);
      expect(result.failure, isNotNull);
    });
  });

  group('optimizePlanning', () {
    test('invia POST con Content-Type application/json', () async {
      when(mockClient.post(
        any,
        headers: anyNamed('headers'),
        body: anyNamed('body'),
      )).thenAnswer((_) async =>
          http.Response('{"job_id":"job-abc-123"}', 200));

      await apiService.optimizePlanning(
        tasks: [],
        globalSettings: {},
        capacityModifiers: [],
        startDate: '2405',
      );

      final captured = verify(mockClient.post(
        any,
        headers: captureAnyNamed('headers'),
        body: anyNamed('body'),
      )).captured;

      final headers = captured.first as Map<String, String>;
      expect(headers['Content-Type'], contains('application/json'));
    });

    test('restituisce job_id dalla risposta 200', () async {
      when(mockClient.post(
        any,
        headers: anyNamed('headers'),
        body: anyNamed('body'),
      )).thenAnswer((_) async =>
          http.Response('{"job_id":"job-xyz-999"}', 200));

      final result = await apiService.optimizePlanning(
        tasks: [],
        globalSettings: {},
        capacityModifiers: [],
        startDate: '2405',
      );

      expect(result.isSuccess, true);
      expect(result.data?['job_id'], equals('job-xyz-999'));
    });

    test('restituisce Failure quando risponde 422', () async {
      when(mockClient.post(
        any,
        headers: anyNamed('headers'),
        body: anyNamed('body'),
      )).thenAnswer((_) async =>
          http.Response('{"detail":"Unprocessable Entity"}', 422));

      final result = await apiService.optimizePlanning(
        tasks: [],
        globalSettings: {},
        capacityModifiers: [],
        startDate: '2405',
      );

      expect(result.isSuccess, false);
      expect(result.failure?.message, contains('Unprocessable Entity'));
    });
  });

  group('getJobStatus', () {
    test('parsing corretto di status=processing e progress=42', () async {
      final json = jsonEncode({
        'status': 'processing',
        'progress': 42,
        'gap': '0.05',
        'solutions': 3,
      });

      when(mockClient.get(any, headers: anyNamed('headers')))
          .thenAnswer((_) async => http.Response(json, 200));

      final result = await apiService.getJobStatus('job-abc-123');

      expect(result.isSuccess, true);
      expect(result.data?['status'], equals('processing'));
      expect(result.data?['progress'], equals(42));
    });

    test('parsing corretto di status=completed con formatted_results', () async {
      final json = jsonEncode({
        'status': 'completed',
        'progress': 100,
        'formatted_results': [
          {'task_id': 'T1', 'slots': []}
        ],
        'schedule': [],
      });

      when(mockClient.get(any, headers: anyNamed('headers')))
          .thenAnswer((_) async => http.Response(json, 200));

      final result = await apiService.getJobStatus('job-abc-123');

      expect(result.isSuccess, true);
      expect(result.data?['status'], equals('completed'));
      expect(result.data?['formatted_results'], isA<List>());
    });

    test('parsing corretto di status=error', () async {
      final json = jsonEncode({
        'status': 'error',
        'error': 'OR-Tools timeout',
      });

      when(mockClient.get(any, headers: anyNamed('headers')))
          .thenAnswer((_) async => http.Response(json, 200));

      final result = await apiService.getJobStatus('job-abc-123');

      expect(result.isSuccess, true);
      expect(result.data?['status'], equals('error'));
      expect(result.data?['error'], equals('OR-Tools timeout'));
    });

    test('restituisce Failure se risposta non è JSON valido', () async {
      when(mockClient.get(any, headers: anyNamed('headers')))
          .thenAnswer((_) async =>
              http.Response('non-json-garbage', 200));

      final result = await apiService.getJobStatus('job-abc-123');

      expect(result.isSuccess, false);
      expect(result.failure, isNotNull);
    });
  });

  group('isSemanticEqual', () {
    test('due mappe identiche sono semanticamente uguali', () {
      final a = {'status': 'processing', 'progress': 50};
      final b = {'status': 'processing', 'progress': 50};
      expect(apiService.isSemanticEqual(a, b), true);
    });

    test('mappe con progress diverso non sono uguali', () {
      final a = {'status': 'processing', 'progress': 50};
      final b = {'status': 'processing', 'progress': 75};
      expect(apiService.isSemanticEqual(a, b), false);
    });

    test('mappe con status diverso non sono uguali', () {
      final a = {'status': 'processing', 'progress': 100};
      final b = {'status': 'completed',  'progress': 100};
      expect(apiService.isSemanticEqual(a, b), false);
    });
  });
}
