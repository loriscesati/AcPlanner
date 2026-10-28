import 'package:flutter_test/flutter_test.dart';
import 'package:ac_planner/state/data_state.dart';
import 'package:ac_planner/models/planner_models.dart';
import 'package:ac_planner/state/drafting_state.dart';

void main() {
  late DataState dataState;

  setUp(() {
    dataState = DataState();
  });

  group('DataState.replaceTwoTasksAtomically', () {
    test(
      'caso valido: entrambi i task aggiornati, ordine preservato, una sola notifica con entrambi i task visibili nel listener',
      () {
        final task1 = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
          isManualModification: false,
        );
        final task2 = TaskModel(
          id: 'T2',
          wJ: 8.0,
          startDateUserJ: '2026-05-02',
          isManualModification: false,
        );
        final task3 = TaskModel(
          id: 'T3',
          wJ: 4.0,
          startDateUserJ: '2026-05-03',
          isManualModification: false,
        );

        dataState.loadTasks(['ID_Task', 'W_j'], [task1, task2, task3]);

        final updatedTask1 = task1.copyWith(
          startDateUserJ: '2026-05-02',
          isManualModification: true,
        );
        final updatedTask2 = task2.copyWith(
          startDateUserJ: '2026-05-01',
          isManualModification: true,
        );

        int notificationCount = 0;
        List<TaskModel>? tasksAtNotificationTime;

        dataState.addListener(() {
          notificationCount++;
          tasksAtNotificationTime = List.from(dataState.tasks);
        });

        final result = dataState.replaceTwoTasksAtomically(
          updatedTask1,
          updatedTask2,
        );

        expect(result, isTrue);
        expect(notificationCount, equals(1));
        expect(tasksAtNotificationTime, isNotNull);
        expect(tasksAtNotificationTime!.length, equals(3));

        // Durante il callback devono essere già visibili ENTRAMBI i task aggiornati
        expect(tasksAtNotificationTime![0].id, equals('T1'));
        expect(
          tasksAtNotificationTime![0].startDateUserJ,
          equals('2026-05-02'),
        );
        expect(tasksAtNotificationTime![0].isManualModification, isTrue);

        expect(tasksAtNotificationTime![1].id, equals('T2'));
        expect(
          tasksAtNotificationTime![1].startDateUserJ,
          equals('2026-05-01'),
        );
        expect(tasksAtNotificationTime![1].isManualModification, isTrue);

        expect(tasksAtNotificationTime![2].id, equals('T3'));
        expect(
          tasksAtNotificationTime![2].startDateUserJ,
          equals('2026-05-03'),
        );
        expect(tasksAtNotificationTime![2].isManualModification, isFalse);

        // Ordine degli indici rigorosamente preservato nello stato finale
        expect(
          dataState.tasks.map((t) => t.id).toList(),
          equals(['T1', 'T2', 'T3']),
        );
      },
    );

    test('ID mancante: nessun task cambiato, zero notifiche', () {
      final task1 = TaskModel(id: 'T1', wJ: 6.0, startDateUserJ: '2026-05-01');
      final task2 = TaskModel(id: 'T2', wJ: 8.0, startDateUserJ: '2026-05-02');
      dataState.loadTasks(['ID_Task', 'W_j'], [task1, task2]);

      final updatedTask1 = task1.copyWith(startDateUserJ: '2026-05-02');
      final nonExistent = TaskModel(id: 'T_MISSING', wJ: 4.0);

      int notificationCount = 0;
      dataState.addListener(() => notificationCount++);

      final result = dataState.replaceTwoTasksAtomically(
        updatedTask1,
        nonExistent,
      );

      expect(result, isFalse);
      expect(notificationCount, equals(0));
      expect(dataState.tasks[0].startDateUserJ, equals('2026-05-01'));
      expect(dataState.tasks[1].startDateUserJ, equals('2026-05-02'));
    });

    test(
      'ID duplicati forniti (stesso ID per entrambi i candidati): nessun task cambiato, zero notifiche',
      () {
        final task1 = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
        );
        final task2 = TaskModel(
          id: 'T2',
          wJ: 8.0,
          startDateUserJ: '2026-05-02',
        );
        dataState.loadTasks(['ID_Task', 'W_j'], [task1, task2]);

        final updatedTask1 = task1.copyWith(startDateUserJ: '2026-05-02');

        int notificationCount = 0;
        dataState.addListener(() => notificationCount++);

        final result = dataState.replaceTwoTasksAtomically(
          updatedTask1,
          updatedTask1,
        );

        expect(result, isFalse);
        expect(notificationCount, equals(0));
        expect(dataState.tasks[0].startDateUserJ, equals('2026-05-01'));
        expect(dataState.tasks[1].startDateUserJ, equals('2026-05-02'));
      },
    );

    test(
      'ID duplicato nella collezione di stato: rifiuta la sostituzione e zero notifiche',
      () {
        final task1A = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
        );
        final task1B = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
        );
        final task2 = TaskModel(
          id: 'T2',
          wJ: 8.0,
          startDateUserJ: '2026-05-02',
        );
        dataState.loadTasks(['ID_Task', 'W_j'], [task1A, task1B, task2]);

        final updatedTask1 = task1A.copyWith(startDateUserJ: '2026-05-02');
        final updatedTask2 = task2.copyWith(startDateUserJ: '2026-05-01');

        int notificationCount = 0;
        dataState.addListener(() => notificationCount++);

        final result = dataState.replaceTwoTasksAtomically(
          updatedTask1,
          updatedTask2,
        );

        expect(result, isFalse);
        expect(notificationCount, equals(0));
        expect(dataState.tasks[0].startDateUserJ, equals('2026-05-01'));
        expect(dataState.tasks[1].startDateUserJ, equals('2026-05-01'));
        expect(dataState.tasks[2].startDateUserJ, equals('2026-05-02'));
      },
    );

    test('ID vuoto: rifiuta la sostituzione e zero notifiche', () {
      final task1 = TaskModel(id: 'T1', wJ: 6.0, startDateUserJ: '2026-05-01');
      final task2 = TaskModel(id: 'T2', wJ: 8.0, startDateUserJ: '2026-05-02');
      dataState.loadTasks(['ID_Task', 'W_j'], [task1, task2]);

      final emptyIdTask = TaskModel(id: '', wJ: 4.0);
      final updatedTask2 = task2.copyWith(startDateUserJ: '2026-05-01');

      int notificationCount = 0;
      dataState.addListener(() => notificationCount++);

      final result = dataState.replaceTwoTasksAtomically(
        emptyIdTask,
        updatedTask2,
      );

      expect(result, isFalse);
      expect(notificationCount, equals(0));
    });
  });

  group('DataState.applyDraftOverrides', () {
    test(
      'calcola nuova data da minDate + deltaDays lavorativi, imposta isFixed e isManualModification',
      () {
        final task1 = TaskModel(
          id: 'T1',
          wJ: 6.0,
          startDateUserJ: '2026-05-01',
          isFixed: false,
          isManualModification: false,
        );
        dataState.loadTasks(['ID_Task', 'W_j'], [task1]);

        int notifyCount = 0;
        dataState.addListener(() => notifyCount++);

        final override = DraftOverride(
          taskId: 'T1',
          originalDays: {
            DateTime(2026, 5, 11), // Lunedì
          },
          deltaDays: 2, // +2 giorni lavorativi -> Mercoledì 13 Maggio
          deltaLanes: 0,
        );

        dataState.applyDraftOverrides([override]);

        expect(notifyCount, equals(1));
        final updated = dataState.tasks.firstWhere((t) => t.id == 'T1');
        expect(updated.startDateUserJ, equals('2026-05-13'));
        expect(updated.isFixed, isTrue);
        expect(updated.isManualModification, isTrue);
      },
    );

    test('auto-clamping salta il weekend verso il primo giorno lavorativo utile', () {
      final task = TaskModel(id: 'T_WEEKEND', wJ: 8.0, isFixed: false);
      dataState.loadTasks(['ID_Task', 'W_j'], [task]);

      final override = DraftOverride(
        taskId: 'T_WEEKEND',
        originalDays: {DateTime(2026, 5, 8)}, // Venerdì
        deltaDays: 1, // +1 giorno lavorativo -> Lunedì 11 Maggio (salta Sab 9 e Dom 10)
        deltaLanes: 0,
      );

      dataState.applyDraftOverrides([override]);

      final updated = dataState.tasks.firstWhere((t) => t.id == 'T_WEEKEND');
      expect(updated.startDateUserJ, equals('2026-05-11'));
      expect(updated.isFixed, isTrue);
    });

    test('auto-clamping salta chiusura aziendale', () {
      final task = TaskModel(id: 'T_CLOSURE', wJ: 8.0, isFixed: false);
      dataState.loadTasks(['ID_Task', 'W_j'], [task]);

      // Lunedì 11 Maggio è chiusura aziendale
      dataState.loadModifiers({
        DateTime(2026, 5, 11): DayCapacityModifiers(
          chiusuraAziendale: true,
        ),
      });

      final override = DraftOverride(
        taskId: 'T_CLOSURE',
        originalDays: {DateTime(2026, 5, 8)}, // Venerdì
        deltaDays: 1, // +1 giorno lavorativo -> salta Sab 9, Dom 10 e Lun 11 -> Martedì 12 Maggio
        deltaLanes: 0,
      );

      dataState.applyDraftOverrides([override]);

      final updated = dataState.tasks.firstWhere((t) => t.id == 'T_CLOSURE');
      expect(updated.startDateUserJ, equals('2026-05-12'));
      expect(updated.isFixed, isTrue);
    });

    test('auto-clamping con delta negativi attraverso weekend', () {
      final task = TaskModel(id: 'T_BACK', wJ: 8.0, isFixed: false);
      dataState.loadTasks(['ID_Task', 'W_j'], [task]);

      final override = DraftOverride(
        taskId: 'T_BACK',
        originalDays: {DateTime(2026, 5, 11)}, // Lunedì
        deltaDays: -1, // -1 giorno lavorativo -> Venerdì 8 Maggio (salta Dom 10 e Sab 9)
        deltaLanes: 0,
      );

      dataState.applyDraftOverrides([override]);

      final updated = dataState.tasks.firstWhere((t) => t.id == 'T_BACK');
      expect(updated.startDateUserJ, equals('2026-05-08'));
      expect(updated.isFixed, isTrue);
    });

    test('gestisce cambio mese e anno con auto-clamping', () {
      final task = TaskModel(id: 'T_YEAR', wJ: 8.0, isFixed: false);
      dataState.loadTasks(['ID_Task', 'W_j'], [task]);

      final override = DraftOverride(
        taskId: 'T_YEAR',
        originalDays: {DateTime(2026, 12, 31)}, // Giovedì
        deltaDays: 2, // Day 1 = Ven 1 Gen 2027; weekend 2-3 Gen; Day 2 = Lun 4 Gen 2027
        deltaLanes: 0,
      );

      dataState.applyDraftOverrides([override]);

      final updated = dataState.tasks.firstWhere((t) => t.id == 'T_YEAR');
      expect(updated.startDateUserJ, equals('2027-01-04'));
      expect(updated.isFixed, isTrue);
    });

    test('split reale integrato: selezione parziale di cantiere multi-giorno genera _A e _B', () {
      // Cantiere da 26 ore (2 giorni da 13h)
      final taskMulti = TaskModel(
        id: 'T_SPLIT',
        wJ: 26.0,
        startDateUserJ: '2026-05-04', // Lunedì
        isFixed: false,
      );
      dataState.loadTasks(['ID_Task', 'W_j'], [taskMulti]);

      // L'utente seleziona 1 solo giorno (Shift+Click) sui 2 totali e lo sposta di +3 giorni lavorativi
      final override = DraftOverride(
        taskId: 'T_SPLIT',
        originalDays: {DateTime(2026, 5, 4)}, // 1 giorno su 2
        deltaDays: 3, // Giovedì 7 Maggio
        deltaLanes: 0,
      );

      dataState.applyDraftOverrides([override]);

      // Verifica che il task originario sia stato sostituito da _A e _B
      expect(dataState.tasks.any((t) => t.id == 'T_SPLIT'), isFalse);
      final partA = dataState.tasks.firstWhere((t) => t.id == 'T_SPLIT_A');
      final partB = dataState.tasks.firstWhere((t) => t.id == 'T_SPLIT_B');

      // Parte A resta inalterata nella data originale (la root resta in pace)
      expect(partA.wJ, equals(13.0));
      expect(partA.startDateUserJ, equals('2026-05-04'));
      expect(partA.isFixed, isFalse);

      // Parte B riceve il lock, la nuova data e viene tolta dallo standby
      expect(partB.wJ, equals(13.0));
      expect(partB.startDateUserJ, equals('2026-05-07'));
      expect(partB.isFixed, isTrue);
      expect(partB.isStandby, isFalse);
      expect(partB.isManualModification, isTrue);
    });

    test('lista vuota o task inesistente: nessuna notifica e nessuna modifica', () {
      final task = TaskModel(id: 'T1', wJ: 8.0, isFixed: false);
      dataState.loadTasks(['ID_Task', 'W_j'], [task]);

      int notifyCount = 0;
      dataState.addListener(() => notifyCount++);

      dataState.applyDraftOverrides([]);
      expect(notifyCount, equals(0));

      final overrideNonExistent = DraftOverride(
        taskId: 'T_UNKNOWN',
        originalDays: {DateTime(2026, 5, 1)},
        deltaDays: 2,
        deltaLanes: 0,
      );
      dataState.applyDraftOverrides([overrideNonExistent]);
      expect(notifyCount, equals(0));
    });

    test('applica multipli override con notifica finale', () {
      final task1 = TaskModel(id: 'T1', wJ: 4.0, isFixed: false);
      final task2 = TaskModel(id: 'T2', wJ: 8.0, isFixed: false);
      dataState.loadTasks(['ID_Task', 'W_j'], [task1, task2]);

      final override1 = DraftOverride(
        taskId: 'T1',
        originalDays: {DateTime(2026, 6, 1)}, // Lunedì
        deltaDays: 2, // Mercoledì 3 Giugno
        deltaLanes: 0,
      );
      final override2 = DraftOverride(
        taskId: 'T2',
        originalDays: {DateTime(2026, 6, 10)}, // Mercoledì
        deltaDays: -3, // Venerdì 5 Giugno
        deltaLanes: 0,
      );

      dataState.applyDraftOverrides([override1, override2]);

      expect(dataState.tasks[0].startDateUserJ, equals('2026-06-03'));
      expect(dataState.tasks[0].isFixed, isTrue);
      expect(dataState.tasks[1].startDateUserJ, equals('2026-06-05'));
      expect(dataState.tasks[1].isFixed, isTrue);
    });

    test('splitTask viene fisicamente invocato se selectedDaysCount < totalDays mentre non viene invocato se uguali', () {
      final taskMulti = TaskModel(
        id: 'TASK_INVOKE_SPLIT',
        wJ: 19.5, // 3 giorni da 6.5h
        customVector: [1, 1, 1],
        startDateUserJ: '2026-05-04',
        isFixed: false,
      );
      dataState.loadTasks(['ID_Task', 'W_j'], [taskMulti]);

      // Caso 1: selezione parziale (1 su 3) -> splitTask invocato
      final overridePartial = DraftOverride(
        taskId: 'TASK_INVOKE_SPLIT',
        originalDays: {DateTime(2026, 5, 4)},
        deltaDays: 2,
        deltaLanes: 0,
      );

      dataState.applyDraftOverrides([overridePartial]);

      // Verifica rimozione root e creazione rami _A e _B
      expect(dataState.tasks.any((t) => t.id == 'TASK_INVOKE_SPLIT'), isFalse);
      expect(dataState.tasks.any((t) => t.id == 'TASK_INVOKE_SPLIT_A'), isTrue);
      expect(dataState.tasks.any((t) => t.id == 'TASK_INVOKE_SPLIT_B'), isTrue);

      final partA = dataState.tasks.firstWhere((t) => t.id == 'TASK_INVOKE_SPLIT_A');
      final partB = dataState.tasks.firstWhere((t) => t.id == 'TASK_INVOKE_SPLIT_B');
      expect(partA.wJ, equals(13.0));
      expect(partB.wJ, equals(6.5));
      expect(partB.isFixed, isTrue);
      expect(partB.startDateUserJ, equals('2026-05-06'));

      // Caso 2: Task con selezione totale (tutti i giorni selezionati) -> splitTask NON invocato
      final taskFull = TaskModel(
        id: 'TASK_FULL_SELECTION',
        wJ: 13.0, // 2 giorni da 6.5h
        customVector: [1, 1],
        startDateUserJ: '2026-05-04',
        isFixed: false,
      );
      dataState.loadTasks(['ID_Task', 'W_j'], [taskFull]);

      final overrideFull = DraftOverride(
        taskId: 'TASK_FULL_SELECTION',
        originalDays: {DateTime(2026, 5, 4), DateTime(2026, 5, 5)},
        deltaDays: 1,
        deltaLanes: 0,
      );

      dataState.applyDraftOverrides([overrideFull]);

      // Verifica che non sia stato generato nessuno split _A o _B
      expect(dataState.tasks.any((t) => t.id == 'TASK_FULL_SELECTION_A'), isFalse);
      expect(dataState.tasks.any((t) => t.id == 'TASK_FULL_SELECTION_B'), isFalse);
      final updatedFull = dataState.tasks.firstWhere((t) => t.id == 'TASK_FULL_SELECTION');
      expect(updatedFull.startDateUserJ, equals('2026-05-05'));
      expect(updatedFull.isFixed, isTrue);
    });
  });

  group('DataState._advanceWorkableDays test parametrici e boundary cases', () {
    test('boundary cases: salto weekend, chiusure aziendali, delta negativi, inizio/fine mese/anno e trasferta', () {
      final cases = <({
        DateTime start,
        int delta,
        bool isTrasferta,
        Map<DateTime, DayCapacityModifiers>? modifiers,
        DateTime expected,
        String description,
      })>[
        // 1. Salto del weekend (venerdì + 1 = lunedì)
        (
          start: DateTime(2026, 5, 8), // Venerdì
          delta: 1,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 5, 11), // Lunedì
          description: 'Venerdì + 1 lavorativo salta Sab e Dom -> Lunedì',
        ),
        (
          start: DateTime(2026, 5, 8), // Venerdì
          delta: 2,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 5, 12), // Martedì
          description: 'Venerdì + 2 lavorativi salta Sab e Dom -> Martedì',
        ),
        (
          start: DateTime(2026, 5, 7), // Giovedì
          delta: 2,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 5, 11), // Lunedì
          description: 'Giovedì + 2 lavorativi (Ven, poi Lun) -> Lunedì',
        ),
        // 2. Clamping all'indietro (delta negativo)
        (
          start: DateTime(2026, 5, 11), // Lunedì
          delta: -1,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 5, 8), // Venerdì
          description: 'Lunedì - 1 lavorativo salta Dom e Sab -> Venerdì precedente',
        ),
        (
          start: DateTime(2026, 5, 11), // Lunedì
          delta: -2,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 5, 7), // Giovedì
          description: 'Lunedì - 2 lavorativi -> Giovedì precedente',
        ),
        // 3. Clamping a inizio / fine mese
        (
          start: DateTime(2026, 4, 30), // Giovedì (fine Aprile)
          delta: 1,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 5, 1), // Venerdì (inizio Maggio)
          description: 'Fine mese (Giovedì 30 Apr) + 1 -> Venerdì 1 Maggio',
        ),
        (
          start: DateTime(2026, 10, 30), // Venerdì (fine Ottobre)
          delta: 1,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 11, 2), // Lunedì (inizio Novembre, saltando Sab 31 Ott e Dom 1 Nov)
          description: 'Fine mese di venerdì + 1 lavorativo salta weekend a cavallo di mese -> Lunedì 2 Nov',
        ),
        (
          start: DateTime(2026, 11, 2), // Lunedì (inizio Novembre)
          delta: -1,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 10, 30), // Venerdì (fine Ottobre)
          description: 'Inizio mese di lunedì - 1 lavorativo salta weekend all\'indietro -> Venerdì 30 Ott',
        ),
        // 4. Clamping a cavallo di capodanno (fine/inizio anno)
        (
          start: DateTime(2026, 12, 31), // Giovedì
          delta: 1,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2027, 1, 1), // Venerdì
          description: 'Giovedì 31 Dic + 1 lavorativo -> Venerdì 1 Gen 2027',
        ),
        (
          start: DateTime(2027, 1, 4), // Lunedì
          delta: -1,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2027, 1, 1), // Venerdì
          description: 'Lunedì 4 Gen 2027 - 1 lavorativo salta weekend -> Venerdì 1 Gen 2027',
        ),
        // 5. Salto chiusure aziendali (modifiers)
        (
          start: DateTime(2026, 5, 8), // Venerdì
          delta: 1,
          isTrasferta: false,
          modifiers: {
            DateTime(2026, 5, 11): DayCapacityModifiers(chiusuraAziendale: true), // Lunedì chiuso
          },
          expected: DateTime(2026, 5, 12), // Martedì
          description: 'Venerdì + 1 lavorativo con Lunedì chiuso aziendalmente -> Martedì',
        ),
        (
          start: DateTime(2026, 5, 8), // Venerdì
          delta: 1,
          isTrasferta: false,
          modifiers: {
            DateTime(2026, 5, 11): DayCapacityModifiers(chiusuraAziendale: true),
            DateTime(2026, 5, 12): DayCapacityModifiers(chiusuraAziendale: true),
          },
          expected: DateTime(2026, 5, 13), // Mercoledì
          description: 'Venerdì + 1 lavorativo con Lunedì e Martedì chiusi -> Mercoledì',
        ),
        (
          start: DateTime(2026, 5, 12), // Martedì
          delta: -1,
          isTrasferta: false,
          modifiers: {
            DateTime(2026, 5, 11): DayCapacityModifiers(chiusuraAziendale: true), // Lunedì chiuso
          },
          expected: DateTime(2026, 5, 8), // Venerdì
          description: 'Martedì - 1 lavorativo con Lunedì chiuso salta Lun, Dom e Sab -> Venerdì',
        ),
        // 6. Delta 0: clamping se giorno iniziale non lavorativo
        (
          start: DateTime(2026, 5, 9), // Sabato
          delta: 0,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 5, 11), // Lunedì
          description: 'Delta 0 su Sabato clampa al primo giorno lavorativo utile (Lunedì)',
        ),
        (
          start: DateTime(2026, 5, 11), // Lunedì lavorativo
          delta: 0,
          isTrasferta: false,
          modifiers: null,
          expected: DateTime(2026, 5, 11), // Invariato
          description: 'Delta 0 su giorno lavorativo resta invariato',
        ),
        // 7. Trasferta (lavora anche nel weekend)
        (
          start: DateTime(2026, 5, 8), // Venerdì
          delta: 1,
          isTrasferta: true,
          modifiers: null,
          expected: DateTime(2026, 5, 9), // Sabato
          description: 'In trasferta (isTrasferta=true) i weekend sono lavorabili: Venerdì + 1 -> Sabato',
        ),
      ];

      for (final tc in cases) {
        dataState.loadModifiers(tc.modifiers ?? const {});
        final actual = dataState.advanceWorkableDays(
          tc.start,
          tc.delta,
          isTrasferta: tc.isTrasferta,
        );
        expect(
          actual,
          equals(tc.expected),
          reason: 'Fallito caso parametrico: ${tc.description}',
        );
      }
    });
  });

  group('DataState.executeInteractiveSwap', () {
    test('scambio 1-a-1 completo tra due task senza split', () {
      final taskA = TaskModel(
        id: 'T1',
        wJ: 6.0,
        startDateUserJ: '2026-10-01',
        isFixed: false,
      );
      final taskB = TaskModel(
        id: 'T2',
        wJ: 6.0,
        startDateUserJ: '2026-10-05',
        isFixed: false,
      );
      dataState.loadTasks(['ID_Task', 'W_j'], [taskA, taskB]);

      final source = DraftSelection(
        taskId: 'T1',
        selectedDays: {DateTime(2026, 10, 1)},
      );
      final targets = [
        DraftSelection(
          taskId: 'T2',
          selectedDays: {DateTime(2026, 10, 5)},
        ),
      ];

      dataState.executeInteractiveSwap(source, targets);

      final updatedA = dataState.tasks.firstWhere((t) => t.id == 'T1');
      final updatedB = dataState.tasks.firstWhere((t) => t.id == 'T2');

      expect(updatedA.startDateUserJ, equals('2026-10-05'));
      expect(updatedA.isFixed, isTrue);
      expect(updatedA.isManualModification, isTrue);

      expect(updatedB.startDateUserJ, equals('2026-10-01'));
      expect(updatedB.isFixed, isTrue);
      expect(updatedB.isManualModification, isTrue);
    });

    test('scambio con split parziale della sorgente (1 giorno su 2)', () {
      final taskA = TaskModel(
        id: 'T1',
        wJ: 13.0, // 2 giorni a 6.5h con 1 tecnico
        nMaxLocalJ: 1,
        startDateUserJ: '2026-10-01',
        isFixed: false,
      );
      final taskB = TaskModel(
        id: 'T2',
        wJ: 6.5, // 1 giorno
        startDateUserJ: '2026-10-10',
        isFixed: false,
      );
      dataState.loadTasks(['ID_Task', 'W_j'], [taskA, taskB]);

      // Sorgente seleziona solo 1 giorno
      final source = DraftSelection(
        taskId: 'T1',
        selectedDays: {DateTime(2026, 10, 1)},
      );
      final targets = [
        DraftSelection(
          taskId: 'T2',
          selectedDays: {DateTime(2026, 10, 10)},
        ),
      ];

      dataState.executeInteractiveSwap(source, targets);

      // Task A diviso in T1_A e T1_B
      expect(dataState.tasks.any((t) => t.id == 'T1_A'), isTrue);
      expect(dataState.tasks.any((t) => t.id == 'T1_B'), isTrue);

      final partB = dataState.tasks.firstWhere((t) => t.id == 'T1_B');
      expect(partB.startDateUserJ, equals('2026-10-10'));
      expect(partB.isFixed, isTrue);
      expect(partB.isManualModification, isTrue);
      expect(partB.wJ, equals(6.5));

      final updatedT2 = dataState.tasks.firstWhere((t) => t.id == 'T2');
      expect(updatedT2.startDateUserJ, equals('2026-10-01'));
      expect(updatedT2.isFixed, isTrue);
      expect(updatedT2.isManualModification, isTrue);
    });
  });
}
