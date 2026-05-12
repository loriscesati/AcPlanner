import 'package:flutter/material.dart';
import 'package:ac_planner/theme.dart';

/// Calcola la nuova data sommando giorni lavorativi (esclude Domenica).
DateTime addWorkingDays(DateTime start, int offset) {
  DateTime result = start;
  int step = offset > 0 ? 1 : -1;
  int remaining = offset.abs();

  while (remaining > 0) {
    result = result.add(Duration(days: step));
    // Escludi Domenica (weekday == 7)
    if (result.weekday != 7) {
      remaining--;
    }
  }
  return result;
}

/// Restituisce un colore ad alto contrasto per il taskId basato sull'hash.
Color taskColorFromId(String taskId, ColorScheme colorScheme) {
  final normalized = taskId.normalizedTaskId;
  final index = normalized.hashCode.abs() % PlanningColors.highContrastPalette.length;
  return PlanningColors.highContrastPalette[index];
}

extension TaskIdExtension on String {
  /// Formatta l'ID per la UI (es. _A -> [1/2])
  String get formattedTaskId {
    if (endsWith('_A')) return "${substring(0, length - 2)} [1/2]";
    if (endsWith('_B')) return "${substring(0, length - 2)} [2/2]";
    return this;
  }

  /// Rimuove i suffissi di split (_A, _B)
  String get normalizedTaskId {
    if (endsWith('_A') || endsWith('_B')) {
      return substring(0, length - 2);
    }
    return this;
  }
}

/// Converte un valore grezzo (stringa o data) in formato YYYY-MM-DD.
/// Supporta il formato compatto YYMM (es. 2405 -> 2024-05-31).
String? formatDueDate(dynamic rawValue) {
  if (rawValue == null) return null;
  String strValue = rawValue.toString().trim().replaceAll('\'', '').replaceAll('"', '');
  if (strValue.length == 4 && int.tryParse(strValue) != null) {
    try {
      int yy = int.parse(strValue.substring(0, 2));
      int mm = int.parse(strValue.substring(2, 4));
      if (mm < 1 || mm > 12) return strValue;
      int year = 2000 + yy;
      DateTime firstOfNextMonth = (mm == 12) ? DateTime(year + 1, 1, 1) : DateTime(year, mm + 1, 1);
      DateTime lastDay = firstOfNextMonth.subtract(const Duration(days: 1));
      return lastDay.toIso8601String().split('T')[0];
    } catch (e) { return strValue; }
  }
  try {
    final date = DateTime.parse(strValue);
    return date.toIso8601String().split('T')[0];
  } catch (_) { return strValue; }
}
