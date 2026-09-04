enum TaskValidationErrorType {
  none,
  softFragmentation,
  hardTechniciansExceeded,
  hardVansExceeded,
  hardInvalidDates,
  hardIncoherentVector,
}

class TaskValidationStatus {
  final TaskValidationErrorType type;
  final String? message;
  final String? dateString;
  final int requiredResource;
  final int availableResource;
  final List<String> conflictingTaskIds;

  const TaskValidationStatus({
    required this.type,
    this.message,
    this.dateString,
    this.requiredResource = 0,
    this.availableResource = 0,
    this.conflictingTaskIds = const [],
  });

  static const TaskValidationStatus ok = TaskValidationStatus(
    type: TaskValidationErrorType.none,
  );

  bool get isOk => type == TaskValidationErrorType.none;
  bool get isSoftWarning => type == TaskValidationErrorType.softFragmentation;
  bool get isHardError => !isOk && !isSoftWarning;
}
