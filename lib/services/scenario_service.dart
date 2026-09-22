import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/scenario_model.dart';
import '../core/app_logger.dart';

class ScenarioService {
  Directory? _scenariosDirectory;

  ScenarioService({Directory? testDirectory}) : _scenariosDirectory = testDirectory;

  Future<void> _initDirectory() async {
    if (_scenariosDirectory != null) return;
    try {
      final appSupportDir = await getApplicationSupportDirectory();
      final scenariosPath = '${appSupportDir.path}/scenarios';
      _scenariosDirectory = Directory(scenariosPath);
      if (!await _scenariosDirectory!.exists()) {
        await _scenariosDirectory!.create(recursive: true);
        AppLogger.info('SCENARIO_SERVICE', "Creata directory scenari locale: $scenariosPath");
      }
    } catch (e) {
      AppLogger.error('SCENARIO_SERVICE', "Impossibile inizializzare la directory degli scenari: $e");
      rethrow;
    }
  }

  Future<bool> saveScenario(ScenarioModel scenario) async {
    await _initDirectory();
    final file = File('${_scenariosDirectory!.path}/${scenario.id}.json');
    final tempFile = File('${file.path}.tmp');
    try {
      final jsonString = jsonEncode(scenario.toMap());
      await tempFile.writeAsString(jsonString, flush: true);
      final byteSize = utf8.encode(jsonString).length;
      await tempFile.rename(file.path);
      debugPrint('[SCENARIO_SERVICE] saveScenario: ${file.path}, bytes: $byteSize, rename: OK');
      AppLogger.info('SCENARIO_SERVICE', "Scenario salvato con successo: ${scenario.name} (${scenario.id})");
      return true;
    } catch (e) {
      debugPrint('[SCENARIO_SERVICE] saveScenario failed for ${file.path}: $e');
      AppLogger.error('SCENARIO_SERVICE', "Errore durante il salvataggio dello scenario: $e");
      return false;
    }
  }

  Future<List<ScenarioModel>> listScenarios() async {
    await _initDirectory();
    final List<ScenarioModel> list = [];
    try {
      final entities = _scenariosDirectory!.listSync();
      for (final entity in entities) {
        if (entity is File &&
            entity.path.endsWith('.json') &&
            !entity.path.endsWith('.tmp')) {
          try {
            final content = await entity.readAsString();
            final map = jsonDecode(content) as Map<String, dynamic>;
            list.add(ScenarioModel.fromMap(map));
          } catch (fileError) {
            AppLogger.error('SCENARIO_SERVICE', "Impossibile leggere lo scenario in ${entity.path}: $fileError");
          }
        }
      }
      // Ordina gli scenari per data di creazione decrescente (più recenti prima)
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (e) {
      AppLogger.error('SCENARIO_SERVICE', "Errore durante la lettura della lista scenari: $e");
    }
    return list;
  }

  Future<ScenarioModel?> loadScenarioDetails(String id) async {
    await _initDirectory();
    try {
      final file = File('${_scenariosDirectory!.path}/$id.json');
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        return ScenarioModel.fromMap(map);
      }
      AppLogger.warn('SCENARIO_SERVICE', "Scenario non trovato per ID: $id");
      return null;
    } catch (e) {
      AppLogger.error('SCENARIO_SERVICE', "Errore durante il caricamento dello scenario $id: $e");
      return null;
    }
  }

  Future<bool> deleteScenario(String id) async {
    await _initDirectory();
    try {
      final file = File('${_scenariosDirectory!.path}/$id.json');
      if (await file.exists()) {
        await file.delete();
        AppLogger.info('SCENARIO_SERVICE', "Scenario eliminato con successo: $id");
        return true;
      }
      return false;
    } catch (e) {
      AppLogger.error('SCENARIO_SERVICE', "Errore durante l'eliminazione dello scenario $id: $e");
      return false;
    }
  }

  Future<bool> scenarioExists(String id) async {
    await _initDirectory();
    try {
      final file = File('${_scenariosDirectory!.path}/$id.json');
      return await file.exists();
    } catch (e) {
      AppLogger.error('SCENARIO_SERVICE', "Errore durante la verifica esistenza scenario $id: $e");
      return false;
    }
  }
}
