import 'package:flutter_test/flutter_test.dart';
import 'package:ac_planner/state/data_state.dart';
import 'package:ac_planner/models/planner_models.dart';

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
}
