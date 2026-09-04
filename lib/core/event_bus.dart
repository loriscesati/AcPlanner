import 'dart:async';
import '../state/app_config_state.dart';
import '../state/data_state.dart';
import '../state/solver_state.dart';
import '../state/scenario_state.dart';

class AppEventBus {
  static final AppEventBus _instance = AppEventBus._internal();
  factory AppEventBus() => _instance;
  AppEventBus._internal();

  final _controller = StreamController<dynamic>.broadcast(sync: true);

  Stream<T> on<T>() => _controller.stream.where((event) => event is T).cast<T>();

  void fire(dynamic event) {
    _controller.add(event);
  }
}

// Eventi di sistema
class AppConfigUpdatedEvent {
  final AppConfigState config;
  AppConfigUpdatedEvent(this.config);
}

class DataStateUpdatedEvent {
  final DataState data;
  DataStateUpdatedEvent(this.data);
}

class OptimizationStartedEvent {
  final AppConfigState config;
  final DataState data;
  OptimizationStartedEvent({required this.config, required this.data});
}

class SolverResultsUpdatedEvent {
  final SolverState solver;
  SolverResultsUpdatedEvent(this.solver);
}

class ScenarioUpdatedEvent {
  final ScenarioState scenario;
  ScenarioUpdatedEvent(this.scenario);
}

class InfeasibilityDetectedEvent {
  final List<String> hints;
  final List<String>? availableTaskIds;
  InfeasibilityDetectedEvent({required this.hints, this.availableTaskIds});
}
