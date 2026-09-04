import 'planner_models.dart';

enum TaskDiffStatus { newTasks, modified, removed, unchanged }

class TaskDiffItem {
  final TaskModel task;
  final TaskModel? previousTask;
  final TaskDiffStatus status;
  final List<String> changedFields;

  const TaskDiffItem({
    required this.task,
    this.previousTask,
    required this.status,
    this.changedFields = const [],
  });
}

class ImportDiffResult {
  final List<TaskDiffItem> items;
  final List<TaskModel> incomingTasks;

  const ImportDiffResult({
    required this.items,
    required this.incomingTasks,
  });

  List<TaskDiffItem> get newItems =>
      items.where((i) => i.status == TaskDiffStatus.newTasks).toList();

  List<TaskDiffItem> get modifiedItems =>
      items.where((i) => i.status == TaskDiffStatus.modified).toList();

  List<TaskDiffItem> get removedItems =>
      items.where((i) => i.status == TaskDiffStatus.removed).toList();

  List<TaskDiffItem> get unchangedItems =>
      items.where((i) => i.status == TaskDiffStatus.unchanged).toList();

  int get countNew => newItems.length;
  int get countModified => modifiedItems.length;
  int get countRemoved => removedItems.length;
  int get countUnchanged => unchangedItems.length;
  int get totalIncoming => incomingTasks.length;

  bool get hasChanges => countNew > 0 || countModified > 0 || countRemoved > 0;

  static ImportDiffResult compute({
    required List<TaskModel> currentTasks,
    required List<TaskModel> incomingTasks,
  }) {
    final List<TaskDiffItem> diffItems = [];
    final Map<String, TaskModel> currentMap = {
      for (final t in currentTasks) t.id: t
    };
    final Map<String, TaskModel> incomingMap = {
      for (final t in incomingTasks) t.id: t
    };

    // 1. Process incoming tasks (New, Modified, Unchanged)
    for (final inc in incomingTasks) {
      final curr = currentMap[inc.id];
      if (curr == null) {
        diffItems.add(TaskDiffItem(
          task: inc,
          status: TaskDiffStatus.newTasks,
        ));
      } else {
        final changes = _compareTaskFields(curr, inc);
        if (changes.isNotEmpty) {
          diffItems.add(TaskDiffItem(
            task: inc,
            previousTask: curr,
            status: TaskDiffStatus.modified,
            changedFields: changes,
          ));
        } else {
          diffItems.add(TaskDiffItem(
            task: inc,
            previousTask: curr,
            status: TaskDiffStatus.unchanged,
          ));
        }
      }
    }

    // 2. Process removed tasks (in current but not in incoming)
    for (final curr in currentTasks) {
      if (!incomingMap.containsKey(curr.id)) {
        diffItems.add(TaskDiffItem(
          task: curr,
          previousTask: curr,
          status: TaskDiffStatus.removed,
        ));
      }
    }

    return ImportDiffResult(
      items: diffItems,
      incomingTasks: incomingTasks,
    );
  }

  static List<String> _compareTaskFields(TaskModel oldTask, TaskModel newTask) {
    final List<String> changes = [];
    if ((oldTask.wJ - newTask.wJ).abs() > 0.01) {
      changes.add("Ore: ${oldTask.wJ.toStringAsFixed(1)}h ➔ ${newTask.wJ.toStringAsFixed(1)}h");
    }
    if (oldTask.priorita != newTask.priorita) {
      changes.add("Priorità: ${oldTask.priorita} ➔ ${newTask.priorita}");
    }
    if (oldTask.dueDate != newTask.dueDate) {
      changes.add("Scadenza: ${oldTask.dueDate ?? 'Nessuna'} ➔ ${newTask.dueDate ?? 'Nessuna'}");
    }
    if (oldTask.startDateUserJ != newTask.startDateUserJ) {
      changes.add("Avvio Forzato: ${oldTask.startDateUserJ ?? 'Libero'} ➔ ${newTask.startDateUserJ ?? 'Libero'}");
    }
    if (oldTask.isFixed != newTask.isFixed) {
      changes.add("Fissato: ${oldTask.isFixed ? 'Sì' : 'No'} ➔ ${newTask.isFixed ? 'Sì' : 'No'}");
    }
    if (oldTask.nMaxLocalJ != newTask.nMaxLocalJ) {
      changes.add("Max Tecnici: ${oldTask.nMaxLocalJ} ➔ ${newTask.nMaxLocalJ}");
    }
    return changes;
  }
}
