import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../../state/solver_state.dart';
import '../../state/data_state.dart';
import '../../state/app_config_state.dart';
import '../../state/layout_state.dart';
import '../../state/scenario_state.dart';
import '../../core/app_logger.dart';
import '../shared/dialog_frame.dart';
import '../shared/app_notification.dart';

class HeaderExportHandler {
  static String? _lastExportDirectory;

  static void showExportDialog(BuildContext context) {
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
            const DialogHeader(
              icon: Icons.download_rounded,
              title: "Esporta Dati Pianificazione",
              subtitle:
                  "Seleziona il formato in cui desideri salvare i dati della pianificazione e dei cantieri:",
            ),
            const SizedBox(height: 20),

            // Opzione Excel Workbook
            ExportOptionTile(
              title: "Excel Workbook (.xlsx)",
              description:
                  "Salva un singolo workbook multi-foglio (Tasks, Schedule, KPI, Capacità)",
              icon: Icons.table_view_rounded,
              color: Colors.green,
              onTap: () {
                Navigator.pop(context);
                performExport(context, 'xlsx');
              },
            ),
            const SizedBox(height: 12),

            // Opzione CSV Singolo
            ExportOptionTile(
              title: "CSV Singolo (.csv)",
              description: "Salva una singola tabella come file CSV",
              icon: Icons.description_outlined,
              color: colorScheme.primary,
              onTap: () {
                Navigator.pop(context);
                performExport(context, 'csv');
              },
            ),
            const SizedBox(height: 12),

            // Opzione Esporta tutto in CSV UTF-8
            ExportOptionTile(
              title: "Esporta tutto in CSV UTF-8",
              description:
                  "Genera tutti i file CSV disponibili in una cartella con timestamp",
              icon: Icons.create_new_folder_rounded,
              color: colorScheme.tertiary,
              onTap: () {
                Navigator.pop(context);
                performExport(context, 'csv_all');
              },
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> performExport(
    BuildContext context,
    String format,
  ) async {
    assert(
      format == 'xlsx' || format == 'csv' || format == 'csv_all',
      'Formato scelto non supportato: $format',
    );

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
        final timestamp = DateTime.now()
            .toIso8601String()
            .replaceAll(':', '-')
            .split('.')[0];
        subfolder = Directory('$cleanDir/AcPlanner_Export_$timestamp');
        subfolder.createSync(recursive: true);
        path = '${subfolder.path}/export';
      } else {
        final defaultFileName = format == 'xlsx'
            ? 'AcPlanner_Export.xlsx'
            : 'AcPlanner_Export.csv';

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

      final data = context.read<DataState>();
      final solver = context.read<SolverState>();
      final layout = context.read<LayoutState>();
      final scenarioState = context.read<ScenarioState>();

      final resultPaths = await scenarioState.exportData(
        format: format,
        targetPath: path,
        tasks: data.tasks,
        schedule: solver.schedule,
        modifiers: data.modifiers,
        saturationPercentage: solver.kpiResult.saturationIndex / 100.0,
        completionPercentage: solver.kpiResult.completionRate,
        completedProjectsCount: solver.kpiResult.completedTasks,
        totalProjectsCount: solver.kpiResult.totalProjects,
        totalNeededDays: solver.kpiResult.totalNeededDays,
        totalPlannedDays: solver.kpiResult.totalPlannedDays,
        projects: layout.projects,
        nMax: context.read<AppConfigState>().nMax,
      );

      String feedbackMessage;

      if (format == 'xlsx') {
        AppLogger.info(
          'EXPORT_UI',
          '[EXPORT_SUCCESS] path=${resultPaths.first}',
        );
        feedbackMessage = "Workbook Excel (.xlsx) salvato con successo!";
      } else if (format == 'csv') {
        AppLogger.info('EXPORT_UI', '[EXPORT_SUCCESS] paths=$resultPaths');
        feedbackMessage =
            "Fogli CSV (.csv) generati con successo nella directory selezionata!";
      } else {
        assert(resultPaths.isNotEmpty, 'Nessun file CSV è stato creato!');

        AppLogger.info(
          'EXPORT_UI',
          '[EXPORT_CSV_ALL] Numero file creati: ${resultPaths.length}',
        );
        AppLogger.info(
          'EXPORT_UI',
          '[EXPORT_CSV_ALL] Elenco file creati: $resultPaths',
        );
        AppLogger.info(
          'EXPORT_UI',
          '[EXPORT_CSV_ALL] Cartella finale di export: ${subfolder!.path}',
        );

        feedbackMessage =
            "Esportazione completata: ${resultPaths.length} file CSV generati in ${subfolder.path}!";
      }

      if (context.mounted) {
        AppNotification.showSuccess(context, feedbackMessage);
      }
    } catch (e, stack) {
      AppLogger.error('EXPORT_UI', '[EXPORT_FAILED] error=$e');
      AppLogger.error('EXPORT_UI', stack.toString());

      if (context.mounted) {
        AppNotification.showError(
          context,
          "Errore durante l'esportazione: $e",
        );
      }
    }
  }
}

class ExportOptionTile extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const ExportOptionTile({
    super.key,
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
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            border: Border.all(
              color: color.withValues(alpha: 0.3),
              width: 1,
            ),
            borderRadius: BorderRadius.circular(12),
            color: color.withValues(alpha: 0.05),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: color.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
