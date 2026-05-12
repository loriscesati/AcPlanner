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
