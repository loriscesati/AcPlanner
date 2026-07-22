import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../state/solver_state.dart';
import '../state/data_state.dart';
import '../state/app_config_state.dart';
import '../state/layout_state.dart';
import '../state/scenario_state.dart';
import '../widgets/shared/dialog_frame.dart';
import '../core/app_logger.dart';

// Header dell'applicazione (non contiene riferimenti o testi relativi al drag & drop)
class AppHeader extends StatelessWidget {
  final bool isBackendRunning;
  final bool isOptimizing;
  final bool isParsing;
  final int optimizationProgress;
  final VoidCallback? onPickFile;
  final VoidCallback? onOptimize;
  final VoidCallback? onExport;
  final VoidCallback? onTuning;
  final VoidCallback? onNewCalculation;

  const AppHeader({
    super.key,
    required this.isBackendRunning,
    this.isOptimizing = false,
    this.isParsing = false,
    this.optimizationProgress = 0,
    this.onPickFile,
    this.onOptimize,
    this.onExport,
    this.onTuning,
    this.onNewCalculation,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bool actionsDisabled = isOptimizing || isParsing;
    
    final solver = context.watch<SolverState>();
    final data = context.watch<DataState>();
    final config = context.watch<AppConfigState>();
    
    final bool canOptimize = data.isDataLoaded && 
                             !solver.isSolverLocked && 
                             !data.hasValidationErrors(config);

    return Row(
      children: [
        // Logo
        Container(
          width: 42,
          height: 42,
          margin: const EdgeInsets.only(right: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset(
              'assets/logo.png',
              fit: BoxFit.contain,
            ),
          ),
        ),
        
        // Titolo e Status
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'AcPlanner',
              style: TextStyle(
                fontFamily: 'Neuropol',
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: colorScheme.primary,
                letterSpacing: -1,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isBackendRunning ? colorScheme.tertiary : colorScheme.error,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  isBackendRunning ? 'SISTEMA ATTIVO' : 'SISTEMA OFFLINE',
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ],
        ),

        if (data.isDataLoaded) ...[
          const SizedBox(width: 24),
          _CapacityIndicator(data: data, config: config),
        ],

        const Spacer(),
        
        // Menu Azioni (PopupMenuButton)
        _ActionsMenuButton(
          actionsDisabled: actionsDisabled,
          onPickFile: onPickFile,
          onExport: onExport,
          onTuning: onTuning,
          onNewCalculation: onNewCalculation,
        ),

        // Bottone Primario: OTTIMIZZA AGENDA
        if (onOptimize != null) ...[
          const SizedBox(width: 14),
          _OptimizeButton(
            onPressed: (actionsDisabled || !canOptimize) ? null : onOptimize,
            isLoading: isOptimizing,
            color: colorScheme.primary,
          ),
        ],
      ],
    );
  }
}

/// Menu dropdown con tutte le azioni secondarie raggruppate
class _ActionsMenuButton extends StatelessWidget {
  final bool actionsDisabled;
  final VoidCallback? onPickFile;
  final VoidCallback? onExport;
  final VoidCallback? onTuning;
  final VoidCallback? onNewCalculation;

  const _ActionsMenuButton({
    required this.actionsDisabled,
    this.onPickFile,
    this.onExport,
    this.onTuning,
    this.onNewCalculation,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final layout = context.watch<LayoutState>();

    return PopupMenuButton<String>(
      onSelected: (value) {
        switch (value) {
          case 'pick_file':
            onPickFile?.call();
            break;
          case 'export':
            onExport?.call();
            break;
          case 'tuning':
            onTuning?.call();
            break;
          case 'new_calculation':
            onNewCalculation?.call();
            break;
          case 'toggle_kpis':
            context.read<LayoutState>().toggleKpis();
            break;
        }
      },
      offset: const Offset(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: colorScheme.surface,
      elevation: 8,
      shadowColor: colorScheme.primary.withValues(alpha: 0.15),
      itemBuilder: (context) => [
        _buildMenuItem(
          context,
          value: 'pick_file',
          icon: Icons.file_upload_outlined,
          label: 'Carica Excel',
          color: colorScheme.secondary,
          enabled: !actionsDisabled && onPickFile != null,
        ),
        _buildMenuItem(
          context,
          value: 'export',
          icon: Icons.download_rounded,
          label: 'Esporta Dati',
          color: colorScheme.tertiary,
          enabled: !actionsDisabled && onExport != null,
        ),
        const PopupMenuDivider(height: 12),
        _buildMenuItem(
          context,
          value: 'tuning',
          icon: Icons.tune_rounded,
          label: 'Variante Tuning',
          color: colorScheme.secondary,
          enabled: !actionsDisabled && onTuning != null,
        ),
        const PopupMenuDivider(height: 12),
        _buildMenuItem(
          context,
          value: 'toggle_kpis',
          icon: layout.showKpis ? Icons.visibility_off_rounded : Icons.visibility_rounded,
          label: layout.showKpis ? 'Nascondi KPI' : 'Mostra KPI',
          color: colorScheme.secondary,
          enabled: !actionsDisabled,
        ),
        const PopupMenuDivider(height: 12),
        _buildMenuItem(
          context,
          value: 'new_calculation',
          icon: Icons.refresh_rounded,
          label: 'Inizia Nuovo Calcolo',
          color: colorScheme.error,
          enabled: !actionsDisabled && onNewCalculation != null,
        ),
      ],
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.menu_rounded,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Text(
              'AZIONI',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String> _buildMenuItem(
    BuildContext context, {
    required String value,
    required IconData icon,
    required String label,
    required Color color,
    required bool enabled,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return PopupMenuItem<String>(
      value: value,
      enabled: enabled,
      height: 48,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: enabled ? color.withValues(alpha: 0.1) : colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              icon,
              size: 16,
              color: enabled ? color : colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: enabled ? colorScheme.onSurface : colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottone CTA primario per l'ottimizzazione — unico bottone prominente nell'header
class _OptimizeButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool isLoading;
  final Color color;

  const _OptimizeButton({
    required this.onPressed,
    this.isLoading = false,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final bool isDisabled = onPressed == null;
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: isDisabled
            ? null
            : LinearGradient(
                colors: [
                  color,
                  color.withBlue(220).withGreen(100),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        color: isDisabled ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.5) : null,
        boxShadow: isDisabled
            ? []
            : [
                BoxShadow(
                  color: color.withValues(alpha: 0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isLoading)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  )
                else
                  Icon(Icons.bolt_rounded, size: 18, color: isDisabled ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5) : Colors.white),
                const SizedBox(width: 8),
                Text(
                  isLoading ? 'OTTIMIZZAZIONE IN CORSO...' : 'OTTIMIZZA AGENDA',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                    color: isDisabled ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5) : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ResponsiveAppHeader extends StatelessWidget {
  final VoidCallback onPickFile;
  final VoidCallback onOptimize;
  final VoidCallback? onTuning;
  final VoidCallback? onNewCalculation;

  // Persistenza sessione della cartella selezionata per riutilizzarla
  static String? _lastExportDirectory;

  const ResponsiveAppHeader({
    super.key,
    required this.onPickFile,
    required this.onOptimize,
    this.onTuning,
    this.onNewCalculation,
  });

  void _showExportDialog(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    AppDialog.show(
      context: context,
      child: BaseDialogFrame(
        width: 520,
        onClose: () => Navigator.pop(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.download_rounded, color: colorScheme.primary, size: 28),
                const SizedBox(width: 12),
                Text(
                  "Esporta Dati Pianificazione",
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              "Seleziona il formato in cui desideri salvare i dati della pianificazione e dei cantieri:",
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            
            // Opzione Excel Workbook
            _ExportOptionTile(
              title: "Excel Workbook (.xlsx)",
              description: "Salva un singolo workbook multi-foglio (Tasks, Schedule, KPI, Capacità)",
              icon: Icons.table_view_rounded,
              color: Colors.green,
              onTap: () {
                Navigator.pop(context);
                _performExport(context, 'xlsx');
              },
            ),
            const SizedBox(height: 12),
            
            // Opzione CSV Singolo
            _ExportOptionTile(
              title: "CSV Singolo (.csv)",
              description: "Salva una singola tabella come file CSV",
              icon: Icons.description_outlined,
              color: colorScheme.primary,
              onTap: () {
                Navigator.pop(context);
                _performExport(context, 'csv');
              },
            ),
            const SizedBox(height: 12),
            
            // Opzione Esporta tutto in CSV UTF-8
            _ExportOptionTile(
              title: "Esporta tutto in CSV UTF-8",
              description: "Genera tutti i file CSV disponibili in una cartella con timestamp",
              icon: Icons.create_new_folder_rounded,
              color: colorScheme.tertiary,
              onTap: () {
                Navigator.pop(context);
                _performExport(context, 'csv_all');
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _performExport(BuildContext context, String format) async {
    // Sanity check richiesto: assert formato corretto prima di invocare il servizio
    assert(
      format == 'xlsx' || format == 'csv' || format == 'csv_all',
      'Formato scelto non supportato: $format',
    );
    
    // Log del formato scelto
    AppLogger.info('EXPORT_UI', '[EXPORT_FORMAT_SELECTED] formato=$format');
    
    try {
      String? path;
      Directory? subfolder;
      
      if (format == 'csv_all') {
        String? selectedDir = _lastExportDirectory;
        if (selectedDir == null || !Directory(selectedDir).existsSync()) {
          selectedDir = await FilePicker.getDirectoryPath(
            dialogTitle: 'Seleziona cartella di esportazione',
          );
          if (selectedDir != null) {
            _lastExportDirectory = selectedDir;
          }
        }
        
        if (!context.mounted) return;
        
        if (selectedDir == null) {
          AppLogger.info('EXPORT_UI', '[EXPORT_CANCELLED]');
          return;
        }
        
        final cleanDir = selectedDir.replaceAll('\\', '/');
        final timestamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.')[0];
        subfolder = Directory('$cleanDir/AcPlanner_Export_$timestamp');
        subfolder.createSync(recursive: true);
        path = '${subfolder.path}/export';
      } else {
        final defaultFileName = format == 'xlsx' ? 'AcPlanner_Export.xlsx' : 'AcPlanner_Export.csv';
        
        path = await FilePicker.saveFile(
          dialogTitle: 'Salva Dati Esportati',
          fileName: defaultFileName,
          type: FileType.any,
        );
        
        if (!context.mounted) return;
        
        if (path == null) {
          AppLogger.info('EXPORT_UI', '[EXPORT_CANCELLED]');
          return;
        }

        final extension = format == 'xlsx' ? '.xlsx' : '.csv';
        if (!path.toLowerCase().endsWith(extension)) {
          path = '$path$extension';
        }
      }
      
      // Lettura degli stati correnti dai provider
      final data = context.read<DataState>();
      final solver = context.read<SolverState>();
      final layout = context.read<LayoutState>();
      final scenarioState = context.read<ScenarioState>();
      
      // Chiamata all'esportazione centralizzata in ScenarioState
      final resultPaths = await scenarioState.exportData(
        format: format,
        targetPath: path,
        tasks: data.tasks,
        schedule: solver.schedule,
        modifiers: data.modifiers,
        saturationPercentage: layout.saturationPercentage,
        completionPercentage: layout.completionPercentage,
        completedProjectsCount: layout.completedProjectsCount,
        totalProjectsCount: layout.totalProjectsCount,
        totalNeededDays: layout.totalNeededDays,
        totalPlannedDays: layout.totalPlannedDays,
        projects: layout.projects,
        nMax: context.read<AppConfigState>().nMax,
      );
      
      String feedbackMessage;
      
      if (format == 'xlsx') {
        // Log del path restituito dal servizio in caso di successo
        AppLogger.info('EXPORT_UI', '[EXPORT_SUCCESS] path=${resultPaths.first}');
        feedbackMessage = "Workbook Excel (.xlsx) salvato con successo!";
      } else if (format == 'csv') {
        // Log del path restituito dal servizio in caso di successo
        AppLogger.info('EXPORT_UI', '[EXPORT_SUCCESS] paths=$resultPaths');
        feedbackMessage = "Fogli CSV (.csv) generati con successo nella directory selezionata!";
      } else {
        // format == 'csv_all'
        // Sanity check richiesto: assert che il numero file esportati sia > 0
        assert(resultPaths.isNotEmpty, 'Nessun file CSV è stato creato!');
        
        // Debug richiesto:
        // - log del numero file creati
        AppLogger.info('EXPORT_UI', '[EXPORT_CSV_ALL] Numero file creati: ${resultPaths.length}');
        // - log elenco file creati
        AppLogger.info('EXPORT_UI', '[EXPORT_CSV_ALL] Elenco file creati: $resultPaths');
        // - log cartella finale di export
        AppLogger.info('EXPORT_UI', '[EXPORT_CSV_ALL] Cartella finale di export: ${subfolder!.path}');
        
        feedbackMessage = "Esportazione completata: ${resultPaths.length} file CSV generati in ${subfolder.path}!";
      }
      
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white),
                const SizedBox(width: 12),
                Expanded(child: Text(feedbackMessage)),
              ],
            ),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e, stack) {
      // Log di errore completo in caso di fallimento
      AppLogger.error('EXPORT_UI', '[EXPORT_FAILED] error=$e');
      AppLogger.error('EXPORT_UI', stack.toString());
      
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.error_outline_rounded, color: Colors.white),
                const SizedBox(width: 12),
                Expanded(child: Text("Errore durante l'esportazione: $e")),
              ],
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 6),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer3<SolverState, DataState, AppConfigState>(
      builder: (context, solver, data, config, child) {
        final canOptimize = solver.isBackendRunning && solver.lastError == null && data.isDataLoaded && !data.isParsing;
        final canExport = data.isDataLoaded && !data.isParsing;

        return AppHeader(
          isBackendRunning: solver.isBackendRunning,
          isOptimizing: solver.isOptimizing,
          isParsing: data.isParsing,
          optimizationProgress: solver.rawProgress.value,
          onPickFile: onPickFile,
          onOptimize: canOptimize ? onOptimize : null,
          onExport: canExport ? () => _showExportDialog(context) : null,
          onTuning: onTuning,
          onNewCalculation: onNewCalculation,
        );
      },
    );
  }
}

class _ExportOptionTile extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ExportOptionTile({
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        hoverColor: color.withValues(alpha: 0.05),
        splashColor: color.withValues(alpha: 0.1),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.2)),
            color: color.withValues(alpha: 0.02),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: color.withValues(alpha: 0.9),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: color.withValues(alpha: 0.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _CapacityIndicator extends StatelessWidget {
  final DataState data;
  final AppConfigState config;

  const _CapacityIndicator({required this.data, required this.config});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final workload = data.calculateTotalWorkloadDays(config.hMax);
    final capacity = data.calculateTotalCapacityDays(
      nMax: config.nMax,
      referenceMonth: config.referenceMonth,
    );

    final ratio = capacity > 0 ? (workload / capacity) : 0.0;
    final percentage = (ratio * 100).toStringAsFixed(0);
    final isOverloaded = ratio > 1.0;

    final progressColor = isOverloaded ? Colors.red : (ratio > 0.85 ? Colors.orange : Colors.green);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isOverloaded ? Colors.red.withValues(alpha: 0.5) : colorScheme.outlineVariant.withValues(alpha: 0.5),
          width: isOverloaded ? 1.5 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isOverloaded ? Icons.warning_amber_rounded : Icons.info_outline,
            color: progressColor,
            size: 18,
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    "Carico Mensile: ",
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: colorScheme.onSurfaceVariant),
                  ),
                  Text(
                    "${workload.toStringAsFixed(0)} gg / ${capacity.toStringAsFixed(0)} gg ($percentage%)",
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isOverloaded ? Colors.red : colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: 120,
                height: 4,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0.0, 1.0),
                    backgroundColor: colorScheme.outlineVariant.withValues(alpha: 0.3),
                    color: progressColor,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
