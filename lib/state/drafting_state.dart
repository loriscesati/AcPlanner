import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'data_state.dart';
import 'solver_state.dart';
import 'app_config_state.dart';

/// Rappresenta una selezione granulare di date per un task in modalità draft.
class DraftSelection {
  final String taskId;
  final Set<DateTime> selectedDays;

  const DraftSelection({
    required this.taskId,
    required this.selectedDays,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DraftSelection &&
          runtimeType == other.runtimeType &&
          taskId == other.taskId &&
          setEquals(selectedDays, other.selectedDays);

  @override
  int get hashCode => Object.hash(taskId, Object.hashAll(selectedDays));

  @override
  String toString() =>
      'DraftSelection(taskId: $taskId, selectedDays: ${selectedDays.length})';
}

/// Rappresenta una singola mutazione logica (override) applicata in Draft Mode.
class DraftOverride {
  final String taskId;
  final Set<DateTime> originalDays;
  final int deltaDays;
  final int deltaLanes;

  const DraftOverride({
    required this.taskId,
    required this.originalDays,
    required this.deltaDays,
    required this.deltaLanes,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DraftOverride &&
          runtimeType == other.runtimeType &&
          taskId == other.taskId &&
          setEquals(originalDays, other.originalDays) &&
          deltaDays == other.deltaDays &&
          deltaLanes == other.deltaLanes;

  @override
  int get hashCode => Object.hash(
        taskId,
        Object.hashAll(originalDays),
        deltaDays,
        deltaLanes,
      );

  @override
  String toString() =>
      'DraftOverride(taskId: $taskId, deltaDays: $deltaDays, deltaLanes: $deltaLanes)';
}

/// Gestore del transient state per la modalità di mutazione (Draft Mode),
/// isolato dal solver backend finché non viene eseguito il commit.
class DraftingState extends ChangeNotifier {
  bool _isDraftMode = false;
  DraftSelection? _sourceSelection;
  final List<DraftSelection> _targetSelections = [];
  final List<DraftOverride> _pendingOverrides = [];

  /// Indica se la modalità di mutazione (Draft Mode) è attualmente attiva.
  bool get isDraftMode => _isDraftMode;

  /// Imposta lo stato della modalità draft.
  set isDraftMode(bool value) {
    if (_isDraftMode != value) {
      _isDraftMode = value;
      if (!value) {
        _pendingOverrides.clear();
        cancelSelection();
        return;
      }
      notifyListeners();
    }
  }

  /// Selezione sorgente per l'operazione point-and-click in modalità draft.
  DraftSelection? get sourceSelection => _sourceSelection;

  /// Lista delle selezioni di destinazione (N-a-M Swap) in modalità draft.
  List<DraftSelection> get targetSelections =>
      List.unmodifiable(_targetSelections);

  /// Totale dei giorni selezionati tra tutti i target accumulati.
  int get targetDaysCount =>
      _targetSelections.fold(0, (sum, sel) => sum + sel.selectedDays.length);

  /// Indica se la transazione N-a-M è pronta per essere confermata.
  bool get isSwapReady =>
      sourceSelection != null &&
      targetDaysCount == sourceSelection!.selectedDays.length;

  /// Conferma la transazione di swap. Se viene passato un BuildContext valido,
  /// esegue il dispatch su DataState, resetta lo stato, disattiva la modalità bozza
  /// e rilancia l'ottimizzazione del solver.
  void confirmSwap([BuildContext? context]) {
    final dataState = context?.read<DataState?>();
    final solverState = context?.read<SolverState?>();
    final appConfigState = context?.read<AppConfigState?>();

    if (dataState != null && isSwapReady) {
      final source = sourceSelection!;
      final targets = List<DraftSelection>.from(targetSelections);
      dataState.executeInteractiveSwap(source, targets);
      cancelSelection();
      isDraftMode = false;
      if (solverState != null && appConfigState != null) {
        solverState.optimize(
          config: appConfigState,
          dataState: dataState,
        );
      }
      return;
    }

    debugPrint('SWAP CONFERMATO');
    cancelSelection();
  }

  /// Aggiunge un intervallo continuo di date alla selezione sorgente (Shift-selection).
  void addSourceDaysRange(String taskId, DateTime start, DateTime end) {
    _targetSelections.clear();
    final normalizedStart = DateTime(start.year, start.month, start.day);
    final normalizedEnd = DateTime(end.year, end.month, end.day);
    final minDate = normalizedStart.isBefore(normalizedEnd)
        ? normalizedStart
        : normalizedEnd;
    final maxDate = normalizedStart.isBefore(normalizedEnd)
        ? normalizedEnd
        : normalizedStart;

    final Set<DateTime> updatedDays = (_sourceSelection != null &&
            _sourceSelection!.taskId == taskId)
        ? Set<DateTime>.from(_sourceSelection!.selectedDays)
        : <DateTime>{};

    DateTime current = minDate;
    while (!current.isAfter(maxDate)) {
      updatedDays.add(DateTime(current.year, current.month, current.day));
      current = current.add(const Duration(days: 1));
    }

    _sourceSelection = DraftSelection(
      taskId: taskId,
      selectedDays: updatedDays,
    );
    notifyListeners();
  }

  /// Imposta la selezione sorgente e azzera le selezioni destinazione.
  void selectSource(DraftSelection selection) {
    _sourceSelection = selection;
    _targetSelections.clear();
    notifyListeners();
  }

  /// Alterna un singolo giorno nella selezione sorgente (modalità multiselect).
  void toggleSourceDay(String taskId, DateTime day) {
    final normalizedDay = DateTime(day.year, day.month, day.day);

    if (_sourceSelection == null || _sourceSelection!.taskId != taskId) {
      _sourceSelection = DraftSelection(
        taskId: taskId,
        selectedDays: {normalizedDay},
      );
      _targetSelections.clear();
      notifyListeners();
      return;
    }

    final existingDays = _sourceSelection!.selectedDays;
    final dayMatches = existingDays.where(
      (d) => d.year == day.year && d.month == day.month && d.day == day.day,
    );

    final Set<DateTime> updatedDays;
    if (dayMatches.isNotEmpty) {
      updatedDays = existingDays
          .where(
            (d) => !(d.year == day.year && d.month == day.month && d.day == day.day),
          )
          .toSet();
    } else {
      updatedDays = Set<DateTime>.from(existingDays)..add(normalizedDay);
    }

    if (updatedDays.isEmpty) {
      cancelSelection();
      return;
    }

    _sourceSelection = DraftSelection(
      taskId: taskId,
      selectedDays: updatedDays,
    );
    _targetSelections.clear();
    notifyListeners();
  }

  /// Alterna un singolo giorno nella selezione target accumulata (modalità multiselect N-a-M).
  void toggleTargetDay(String taskId, DateTime day, int maxAllowedDays) {
    final normalizedDay = DateTime(day.year, day.month, day.day);
    final targetIndex = _targetSelections.indexWhere((s) => s.taskId == taskId);

    if (targetIndex != -1) {
      final existing = _targetSelections[targetIndex];
      final dayMatches = existing.selectedDays.where(
        (d) => d.year == day.year && d.month == day.month && d.day == day.day,
      );

      if (dayMatches.isNotEmpty) {
        final updatedDays = existing.selectedDays
            .where(
              (d) => !(d.year == day.year && d.month == day.month && d.day == day.day),
            )
            .toSet();

        if (updatedDays.isEmpty) {
          _targetSelections.removeAt(targetIndex);
        } else {
          _targetSelections[targetIndex] = DraftSelection(
            taskId: taskId,
            selectedDays: updatedDays,
          );
        }
        notifyListeners();
        return;
      }
    }

    // Se il day NON è presente, verifica che targetDaysCount < maxAllowedDays
    if (targetDaysCount < maxAllowedDays) {
      if (targetIndex != -1) {
        final existing = _targetSelections[targetIndex];
        final updatedDays = Set<DateTime>.from(existing.selectedDays)
          ..add(normalizedDay);
        _targetSelections[targetIndex] = DraftSelection(
          taskId: taskId,
          selectedDays: updatedDays,
        );
      } else {
        _targetSelections.add(
          DraftSelection(
            taskId: taskId,
            selectedDays: {normalizedDay},
          ),
        );
      }
      notifyListeners();
    }
  }

  /// Imposta o sostituisce la selezione target per un task (click semplice).
  void setTarget(DraftSelection selection) {
    _targetSelections.removeWhere((s) => s.taskId == selection.taskId);
    _targetSelections.add(selection);
    notifyListeners();
  }

  /// Annulla sia la selezione sorgente che tutte le selezioni di destinazione.
  void cancelSelection() {
    _sourceSelection = null;
    _targetSelections.clear();
    notifyListeners();
  }

  /// Vista read-only della lista di override pendenti.
  List<DraftOverride> get pendingOverrides => List.unmodifiable(_pendingOverrides);

  /// Aggiunge un override alla lista dei pendenti.
  void addOverride(DraftOverride override) {
    _pendingOverrides.add(override);
    notifyListeners();
  }

  /// Rimuove un override per taskId dalla lista dei pendenti.
  void removeOverride(String taskId) {
    final int initialLength = _pendingOverrides.length;
    _pendingOverrides.removeWhere((override) => override.taskId == taskId);
    if (_pendingOverrides.length != initialLength) {
      notifyListeners();
    }
  }

  /// Svuota tutti gli override pendenti.
  void clearOverrides() {
    if (_pendingOverrides.isNotEmpty) {
      _pendingOverrides.clear();
      notifyListeners();
    }
  }

  /// Imposta esplicitamente la modalità draft.
  void setDraftMode(bool value) {
    isDraftMode = value;
  }

  /// Alterna lo stato della modalità draft.
  void toggleDraftMode() {
    isDraftMode = !_isDraftMode;
  }
}
