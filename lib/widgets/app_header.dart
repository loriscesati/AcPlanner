import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/solver_state.dart';
import '../state/data_state.dart';
import '../state/app_config_state.dart';
import 'header/resource_micro_cards.dart';
import 'header/header_actions_menu.dart';
import 'header/header_export_dialog.dart';

// Re-export dei sub-widget per compatibilità e riutilizzo
export 'header/resource_micro_cards.dart';
export 'header/header_actions_menu.dart';
export 'header/header_export_dialog.dart';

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

    final bool hasData = data.isDataLoaded;
    final bool hasErrors = data.hasValidationErrors(config);
    final bool canOptimize =
        hasData &&
        isBackendRunning &&
        !solver.isSolverLocked &&
        !hasErrors &&
        !actionsDisabled;

    String? disabledReason;
    if (isOptimizing) {
      disabledReason = "Ottimizzazione in corso...";
    } else if (!isBackendRunning) {
      disabledReason = "Sistema offline. Avviare il server backend.";
    } else if (!hasData) {
      disabledReason = "Carica un file Excel per avviare l'ottimizzazione.";
    } else if (hasErrors) {
      disabledReason =
          "Risolvi i conflitti in Gestione Cantieri prima di procedere.";
    } else if (solver.isSolverLocked) {
      disabledReason = "Il solver è bloccato in attesa di completamento.";
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isCompact = constraints.maxWidth < 800;
        final bool showLogo = constraints.maxWidth >= 650;
        final bool showResourceCards = constraints.maxWidth >= 900;

        return Row(
          children: [
            if (showLogo) ...[
              // Logo
              Container(
                width: 42,
                height: 42,
                margin: const EdgeInsets.only(right: 14),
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
                  child: Image.asset('assets/logo.png', fit: BoxFit.contain),
                ),
              ),
            ],

            // Titolo e Status
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'AcPlanner',
                  style: TextStyle(
                    fontFamily: 'Neuropol',
                    fontSize: isCompact ? 20 : 24,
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
                        color: isBackendRunning
                            ? colorScheme.tertiary
                            : colorScheme.error,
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

            if (showResourceCards) ...[
              const SizedBox(width: 18),
              // Executive Resource Micro-Cards (Opzione B)
              ResourceMicroCards(data: data, config: config),
            ],

            const Spacer(),

            // Menu Azioni (PopupMenuButton)
            ActionsMenuButton(
              actionsDisabled: actionsDisabled,
              onPickFile: onPickFile,
              onExport: onExport,
              onTuning: onTuning,
              onNewCalculation: onNewCalculation,
            ),

            const SizedBox(width: 12),

            // Bottone Primario Fisso: OTTIMIZZA AGENDA (Permanente - Zero Scatti)
            OptimizeButton(
              onPressed: canOptimize ? onOptimize : null,
              isLoading: isOptimizing,
              disabledReason: disabledReason,
              color: colorScheme.primary,
            ),
          ],
        );
      },
    );
  }
}

class ResponsiveAppHeader extends StatelessWidget {
  final VoidCallback onPickFile;
  final VoidCallback onOptimize;
  final VoidCallback? onTuning;
  final VoidCallback? onNewCalculation;

  const ResponsiveAppHeader({
    super.key,
    required this.onPickFile,
    required this.onOptimize,
    this.onTuning,
    this.onNewCalculation,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer3<SolverState, DataState, AppConfigState>(
      builder: (context, solver, data, config, child) {
        final canOptimize =
            solver.isBackendRunning &&
            solver.lastError == null &&
            data.isDataLoaded &&
            !data.isParsing;
        final canExport = data.isDataLoaded && !data.isParsing;

        return AppHeader(
          isBackendRunning: solver.isBackendRunning,
          isOptimizing: solver.isOptimizing,
          isParsing: data.isParsing,
          optimizationProgress: solver.rawProgress.value,
          onPickFile: onPickFile,
          onOptimize: canOptimize ? onOptimize : null,
          onExport: canExport ? () => HeaderExportHandler.showExportDialog(context) : null,
          onTuning: onTuning,
          onNewCalculation: onNewCalculation,
        );
      },
    );
  }
}
