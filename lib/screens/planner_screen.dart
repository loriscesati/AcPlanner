// ignore_for_file: use_build_context_synchronously

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/data_state.dart';
import '../state/solver_state.dart';
import '../state/layout_state.dart';
import '../state/scenario_state.dart';
import '../state/app_config_state.dart';
import '../models/planner_models.dart';

import '../widgets/status_widgets.dart';
import '../widgets/sidebar/left_sidebar.dart';
import '../widgets/gantt/gantt_chart.dart';
import '../widgets/panels/details_panel.dart';
import '../widgets/panels/header_stats_row.dart'; // DashboardStrip (rinominato)
import '../widgets/empty_state_view.dart';
import '../widgets/app_header.dart';
import '../core/keys.dart';
import '../core/failure.dart';
import 'planner_orchestrator.dart';

class PlannerScreen extends StatefulWidget {
  const PlannerScreen({super.key});

  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends State<PlannerScreen> with PlannerOrchestratorMixin {
  @override
  void initState() {
    super.initState();
    initOrchestrator();
  }

  @override
  void dispose() {
    disposeOrchestrator();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final solver = context.watch<SolverState>();
    final data = context.watch<DataState>();

    return Scaffold(
      key: scaffoldKey,
      endDrawer: const DetailsPanel(),
      onEndDrawerChanged: (isOpen) {
        if (!isOpen) {
          context.read<SolverState>().setSelectedTask(null);
        }
      },
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                // Riga 1: Command Bar (Logo + Menu Azioni + OTTIMIZZA)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border(
                      bottom: BorderSide(
                        color: Theme.of(
                          context,
                        ).colorScheme.outlineVariant.withValues(alpha: 0.3),
                      ),
                    ),
                  ),
                  child: ResponsiveAppHeader(
                    onPickFile: pickFile,
                    onOptimize: generatePlanning,
                    onTuning:
                        context.watch<ScenarioState>().activeScenario != null
                        ? createTuningVariant
                        : null,
                    onNewCalculation: data.isDataLoaded
                        ? confirmNewCalculation
                        : null,
                  ),
                ),
                // Riga 2: Dashboard Strip (KPI Cards)
                if (context.watch<LayoutState>().showKpis && data.isDataLoaded)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      border: Border(
                        bottom: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                    child: const DashboardStrip(),
                  ),
                if (solver.isOptimizing || solver.jobStatus == JobStatus.processing)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Icon(
                          Icons.auto_awesome_rounded,
                          color: Theme.of(context).colorScheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                "Ottimizzazione OR-Tools in corso",
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                                ),
                              ),
                              Builder(
                                builder: (context) {
                                  final gap = solver.currentGap;
                                  final precisionStr = gap != null 
                                      ? '${(100.0 - gap).clamp(0.0, 100.0).toStringAsFixed(2)}%' 
                                      : '--%';
                                  return Text(
                                    "Tempo trascorso: ${solver.solveElapsedSeconds}s | Precisione dell'ottimizzazione: $precisionStr",
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context).colorScheme.onPrimaryContainer.withValues(alpha: 0.8),
                                    ),
                                  );
                                }
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Theme.of(context).colorScheme.errorContainer,
                            foregroundColor: Theme.of(context).colorScheme.onErrorContainer,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          onPressed: () {
                            context.read<SolverState>().stopOptimization();
                          },
                          icon: const Icon(Icons.stop_circle_outlined, size: 16),
                          label: const Text(
                            "Interrompi",
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (solver.lastError != null)
                  Builder(
                    builder: (context) {
                      final config = context.watch<AppConfigState>();
                      final failureKind = solver.lastError?.kind;
                      final bool isRecoverableTimeout =
                          solver.jobId != null &&
                          !solver.isOptimizing &&
                          failureKind == FailureKind.localPollingTimeout;

                      debugPrint('[JOB_RECOVERY_UI] classification=${failureKind?.name ?? "null"} visible=$isRecoverableTimeout');

                      return Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: ErrorCard(
                          errorMessage: solver.lastError!.message,
                          onRecoverResult: isRecoverableTimeout
                              ? () async {
                                  await solver.recoverCurrentJob(
                                    config: config,
                                    dataState: data,
                                  );
                                }
                              : null,
                        ),
                      );
                    },
                  ),
                Expanded(
                  child: Row(
                    children: [
                      const LeftSidebar(),
                      Expanded(
                        child: Container(
                          color: Theme.of(context).colorScheme.surface,
                          child: Consumer<LayoutState>(
                            builder: (context, layoutState, child) {
                              if (!data.isDataLoaded) {
                                return EmptyStateView(onPickFile: pickFile);
                              }

                              final layout = layoutState.ganttLayout;
                              if (layout == null) {
                                return Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.calendar_month_outlined,
                                        size: 80,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.2),
                                      ),
                                      const SizedBox(height: 16),
                                      const Text(
                                        "Nessun piano calcolato",
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      const Text(
                                        "Avvia l'ottimizzazione per visualizzare il piano di lavoro.",
                                      ),
                                    ],
                                  ),
                                );
                              }

                              if (context.watch<AppConfigState>().isSidebarAnimating) {
                                return Container(
                                  color: Theme.of(context).colorScheme.surface,
                                );
                              }

                              return RepaintBoundary(
                                child: GanttChart(layout: layout),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (data.isParsing)
              Container(
                color: Colors.black.withValues(alpha: 0.4),
                child: Center(
                  child: Card(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    margin: const EdgeInsets.all(32),
                    elevation: 12,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 40,
                        vertical: 32,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 20),
                          Text(
                            "Elaborazione file Excel...",
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            "Lettura e parsing dei dati in corso in background.",
                            style: TextStyle(color: Colors.grey, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
