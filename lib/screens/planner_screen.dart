import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import '../core/app_logger.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../state/data_state.dart';
import '../state/solver_state.dart';
import '../state/app_config_state.dart';
import '../core/constants.dart';
import '../widgets/app_header.dart';
import '../widgets/status_widgets.dart';
import '../widgets/left_sidebar.dart';
import '../widgets/gantt_chart.dart';
import '../widgets/details_panel.dart';
import '../widgets/loading_text_bar.dart';
import '../state/layout_state.dart';
import '../models/planner_models.dart';
import '../theme.dart';
import '../widgets/projects_panel.dart';

enum DrawerType { projects }

class PlannerScreen extends StatefulWidget {
  const PlannerScreen({super.key});

  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends State<PlannerScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  Timer? _healthTimer;
  DrawerType? _activeDrawer;

  @override
  void initState() {
    super.initState();
    _initBackend();
    _startHealthCheck();
  }

  Future<void> _initBackend() async {
    try {
      await context.read<SolverState>().initBackend();
    } catch (e) {
      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.error_outline, color: Colors.red),
                SizedBox(width: 12),
                Text("Errore Critico Backend"),
              ],
            ),
            content: SingleChildScrollView(
              child: Text(e.toString().replaceFirst("Exception: ", "")),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("HO CAPITO"),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  _initBackend();
                },
                child: const Text("RIPROVA"),
              ),
            ],
          ),
        );
      }
    }
  }

  void _startHealthCheck() {
    _healthTimer?.cancel();
    _healthTimer = Timer.periodic(AppConstants.healthCheckInterval, (_) {
      if (mounted) context.read<SolverState>().checkBackendHealth();
    });
  }

  @override
  void dispose() {
    _healthTimer?.cancel();
    if (mounted) {
      context.read<SolverState>().stopBackend();
    }
    super.dispose();
  }

  Future<void> _pickFile() async {
    final data = context.read<DataState>();
    try {
      FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls'],
      );

      if (result != null && result.files.single.path != null) {
        final path = result.files.single.path!;
        final success = await data.loadFile(path, (rawDate) {
          if (rawDate == null) return null;
          return _formatDueDate(rawDate);
        });

        if (success && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Dati caricati correttamente")));
        } else if (mounted && data.lastError != null) {
          _showErrorSnackBar(data.lastError!.message);
        }
      }
    } catch (e) {
      if (mounted) _showErrorSnackBar("Errore durante l'apertura del file: $e");
    }
  }

  String? _formatDueDate(dynamic rawValue) {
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

  Future<void> _generatePlanning() async {
    try {
      AppLogger.info('PLANNER', "Avvio ottimizzazione agenda...");
      final solver = context.read<SolverState>();
      final success = await solver.optimize();
      if (success && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Agenda ottimizzata con successo!")));
      } else if (mounted && solver.lastError != null) {
        final errorMsg = solver.lastError!.message;
        
        // Determiniamo suggerimenti extra in base al contenuto dell'errore
        String tips = "";
        if (errorMsg.contains("tempo limite")) {
          tips = "\n\nSuggerimenti:\n• Aumenta il tempo limite nei Settings\n• Riduci i task con 'Preemption Lock'\n• Riduci il numero di task con data fissa\n• Aumenta la capacità (tecnici/straordinari)";
        } else if (errorMsg.contains("infeasible")) {
          tips = "\n\nSuggerimenti:\n• Verifica conflitti tra task fissi e assenze\n• Controlla se le chiusure aziendali bloccano task urgenti\n• Assicurati che ci siano abbastanza furgoni disponibili";
        }

        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.red),
                SizedBox(width: 12),
                Text("Esito Ottimizzazione"),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(errorMsg),
                  if (tips.isNotEmpty)
                    Text(
                      tips,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("CHIUDI"),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context);
                  _generatePlanning();
                },
                child: const Text("RIPROVA"),
              ),
            ],
          ),
        );
      }
    } catch (e, stack) {
      AppLogger.error('PLANNER', "CRITICAL ERROR durante ottimizzazione: $e");
      AppLogger.error('PLANNER', stack.toString());
      if (mounted) _showErrorSnackBar("Errore interno durante il calcolo: $e");
    }
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Theme.of(context).colorScheme.error)
    );
  }

  @override
  Widget build(BuildContext context) {
    final solver = context.watch<SolverState>();
    final data = context.watch<DataState>();
    
    return Scaffold(
      key: _scaffoldKey,
      endDrawer: _activeDrawer == DrawerType.projects ? const ProjectsPanel() : const DetailsPanel(),
      onEndDrawerChanged: (isOpen) { 
        if (!isOpen) {
          context.read<SolverState>().setSelectedTask(null);
          _activeDrawer = null;
        }
      },
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      _ResponsiveAppHeader(
                        onPickFile: _pickFile,
                        onOptimize: _generatePlanning,
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: HeaderStatsRow(
                            onShowProjects: () {
                              setState(() { _activeDrawer = DrawerType.projects; });
                              _scaffoldKey.currentState?.openEndDrawer();
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (solver.lastError != null) 
                  Padding(padding: const EdgeInsets.all(16.0), child: ErrorCard(errorMessage: solver.lastError!.message)),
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
                                return _buildEmptyState(context);
                              }
                              
                              final layout = layoutState.ganttLayout;
                              if (layout == null) {
                                return Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.calendar_month_outlined, size: 80, color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.2)),
                                      const SizedBox(height: 16),
                                      const Text(
                                        "Nessun piano calcolato",
                                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                      ),
                                      const SizedBox(height: 8),
                                      const Text("Avvia l'ottimizzazione per visualizzare il piano di lavoro."),
                                    ],
                                  ),
                                );
                              }
                              
                              return GanttChart(layout: layout);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (solver.isOptimizing || solver.jobStatus == JobStatus.processing)
              OptimizationOverlay(solver: solver),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.upload_file_rounded, size: 80, color: colorScheme.primary.withValues(alpha: 0.2)),
          const SizedBox(height: 24),
          Text(
            "Benvenuto in AcPlanner",
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "Carica un file Excel per iniziare la pianificazione",
            style: TextStyle(
              fontSize: 14,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 32),
          ElevatedButton.icon(
            onPressed: _pickFile,
            icon: const Icon(Icons.file_upload_outlined),
            label: const Text("SELEZIONA FILE EXCEL"),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final double progress;
  final String subtitle;
  final String tooltip;

  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.progress,
    required this.subtitle,
    required this.tooltip,
    this.onTap,
  });

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 210,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: onTap != null ? color.withValues(alpha: 0.3) : color.withValues(alpha: 0.1)),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: onTap != null ? 0.08 : 0.04),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
        children: [
          TweenAnimationBuilder<double>(
            duration: const Duration(milliseconds: 800),
            curve: Curves.easeOutCubic,
            tween: Tween(begin: 0, end: progress),
            builder: (context, val, _) {
              return Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 52,
                    height: 52,
                    child: CircularProgressIndicator(
                      value: val.clamp(0.01, 1.0),
                      strokeWidth: 6,
                      backgroundColor: color.withValues(alpha: 0.1),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                      strokeCap: StrokeCap.round,
                    ),
                  ),
                  Text(
                    title.contains("CHIUDI") ? value : "${(val * 100).toInt()}%",
                    style: TextStyle(
                      fontSize: (title.contains("CHIUDI") && value.length > 2) ? 12 : 14, 
                      fontWeight: FontWeight.w900,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 12, color: color),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.2,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    _InfoIcon(tooltip: tooltip),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
        ],
          ),
        ),
      ),
    );
  }
}

class _InfoIcon extends StatelessWidget {
  final String tooltip;
  const _InfoIcon({required this.tooltip});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (tooltip.isEmpty) return const SizedBox.shrink();
    return Tooltip(
      message: tooltip,
      textStyle: TextStyle(fontSize: 12, color: colorScheme.onSurface),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(color: colorScheme.onSurface.withValues(alpha: 0.1), blurRadius: 8, offset: const Offset(0, 4)),
        ],
      ),
      child: Icon(
        Icons.info_outline_rounded,
        size: 14,
        color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );
  }
}
class HeaderStatsRow extends StatelessWidget {
  final VoidCallback onShowProjects;
  const HeaderStatsRow({super.key, required this.onShowProjects});

  @override
  Widget build(BuildContext context) {
    final solver = context.watch<SolverState>();
    final layout = context.watch<LayoutState>();
    final colorScheme = Theme.of(context).colorScheme;
    
    return Row(
      children: [
        _StatCard(
          title: "SATURAZIONE",
          value: layout.saturationText,
          icon: Icons.speed_rounded,
          color: colorScheme.secondary,
          progress: layout.saturationPercentage,
          subtitle: "Carico lavoro tecnici",
          tooltip: "Indica quanto tempo lavorativo dei tecnici è occupato rispetto alla capacità totale.",
        ),
        const SizedBox(width: 16),
        _StatCard(
          title: "FURGONI",
          value: solver.vansText,
          icon: Icons.local_shipping_outlined,
          color: _vansColor(solver.vansRatio),
          progress: solver.vansUtilization,
          subtitle: "Furgoni liberi oggi",
          tooltip: "Percentuale di furgoni non impegnati oggi da Demo o in manutenzione.",
        ),
        const SizedBox(width: 16),
        _StatCard(
          title: "AVANZAMENTO",
          value: layout.completionText,
          icon: Icons.trending_up_rounded,
          color: colorScheme.tertiary,
          progress: layout.completionPercentage,
          subtitle: "Ore fatte vs richieste",
          tooltip: "Rapporto tra ore pianificate e ore totali richieste dai task.",
        ),
        const SizedBox(width: 16),
        _StatCard(
          title: "CANTIERI CHIUSI",
          value: "${layout.completedProjectsCount}",
          icon: Icons.task_alt_rounded,
          color: PlanningColors.highContrastPalette[40], 
          progress: layout.totalProjectsCount > 0 ? layout.completedProjectsCount / layout.totalProjectsCount : 0,
          subtitle: "Su ${layout.totalProjectsCount} totali",
          tooltip: layout.ganttLayout == null ? "Esegui prima un'ottimizzazione." : "Numero di cantieri completati (almeno Task A chiusa) rispetto al totale.",
          onTap: layout.ganttLayout == null ? null : onShowProjects,
        ),
        const SizedBox(width: 16),
        _StatCard(
          title: "EFFICIENZA LOG.",
          value: solver.logisticEfficiencyText,
          icon: Icons.local_shipping_rounded,
          color: PlanningColors.highContrastPalette[30], 
          progress: solver.logisticEfficiency,
          subtitle: "Rapporto Lavoro/Viaggio",
          tooltip: "Qualità logistica dell'agenda basata sui tempi di spostamento.",
        ),
      ],
    );
  }

  Color _vansColor(double ratio) {
    if (ratio >= 0.5) return Colors.green;
    if (ratio >= 0.2) return Colors.orange;
    return Colors.red;
  }
}

class _ResponsiveAppHeader extends StatelessWidget {
  final VoidCallback onPickFile;
  final VoidCallback onOptimize;

  const _ResponsiveAppHeader({
    required this.onPickFile,
    required this.onOptimize,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer3<SolverState, DataState, AppConfigState>(
      builder: (context, solver, data, config, child) {
        final canOptimize = solver.lastError == null && data.isDataLoaded;
        return AppHeader(
          isBackendRunning: solver.isBackendRunning,
          isOptimizing: solver.isOptimizing,
          optimizationProgress: solver.rawProgress.value,
          onPickFile: onPickFile,
          onOptimize: canOptimize ? onOptimize : null,
        );
      },
    );
  }
}

class OptimizationOverlay extends StatefulWidget {
  final SolverState solver;
  const OptimizationOverlay({super.key, required this.solver});

  @override
  State<OptimizationOverlay> createState() => _OptimizationOverlayState();
}

class _OptimizationOverlayState extends State<OptimizationOverlay> {
  Timer? _timer;
  int _textIndex = 0;
  final List<String> _processingTexts = [
    "Analizzando i cantieri...",
    "Applicando i vincoli...",
    "Ottimizzando le assegnazioni...",
    "Finalizzando il piano...",
  ];

  @override
  void initState() {
    super.initState();
    AppLogger.trace('PLANNER', '[OPTIMIZATION_OVERLAY_OPEN] jobId=${widget.solver.jobId ?? "null"} progress=${widget.solver.displayProgress.value}');
    if (widget.solver.jobStatus == JobStatus.processing) {
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _textIndex = 0;
    _timer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (mounted && widget.solver.jobStatus == JobStatus.processing) {
        setState(() {
          _textIndex = (_textIndex + 1) % _processingTexts.length;
        });
      }
    });
  }

  @override
  void didUpdateWidget(OptimizationOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.solver.jobStatus != oldWidget.solver.jobStatus) {
      if (widget.solver.jobStatus == JobStatus.processing) {
        _startTimer();
      } else {
        _timer?.cancel();
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _getStatusLabel() {
    switch (widget.solver.jobStatus) {
      case JobStatus.queued:
        return "In attesa di avvio...";
      case JobStatus.processing:
        return _processingTexts[_textIndex];
      case JobStatus.completed:
        return "Piano calcolato!";
      case JobStatus.failed:
        return "Errore durante il calcolo";
      default:
        return "Ottimizzazione in corso...";
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final status = widget.solver.jobStatus;
    
    return Container(
      color: colorScheme.surface.withValues(alpha: 0.96),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Messaggio di stato testuale ciclico o fisso
            Text(
              _getStatusLabel(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.5,
                color: status == JobStatus.failed 
                    ? Colors.red[900] 
                    : colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
            const SizedBox(height: 48),
            // La nuova loading bar con effetto clip sul testo
            ValueListenableBuilder<double>(
              valueListenable: widget.solver.displayProgress,
              builder: (context, progress, child) {
                return LoadingTextBar(
                  progress: progress,
                  status: status,
                  error: status == JobStatus.failed ? widget.solver.lastError?.message : null,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
