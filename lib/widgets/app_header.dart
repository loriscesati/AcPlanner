import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/solver_state.dart';
import '../state/data_state.dart';
import '../state/app_config_state.dart';

class AppHeader extends StatelessWidget {
  final bool isBackendRunning;
  final bool isOptimizing;
  final int optimizationProgress;
  final VoidCallback? onPickFile;
  final VoidCallback? onOptimize;


  const AppHeader({
    super.key,
    required this.isBackendRunning,
    this.isOptimizing = false,
    this.optimizationProgress = 0,
    this.onPickFile,
    this.onOptimize,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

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
        const SizedBox(width: 40),
        
        // Bottoni Azione
        if (onPickFile != null)
          _HeaderButton(
            onPressed: isOptimizing ? null : onPickFile,
            icon: Icons.file_upload_outlined,
            label: 'CARICA EXCEL',
            color: colorScheme.secondary,
          ),
        
        const SizedBox(width: 12),
        
        if (onOptimize != null)
          _HeaderButton(
            onPressed: isOptimizing ? null : onOptimize,
            icon: isOptimizing ? null : Icons.bolt_rounded,
            label: isOptimizing ? 'OTTIMIZZAZIONE IN CORSO...' : 'OTTIMIZZA AGENDA',
            color: colorScheme.primary,
            isLoading: isOptimizing,
          ),
      ],
    );
  }
}

class _HeaderButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final IconData? icon;
  final String label;
  final Color color;
  final bool isLoading;

  const _HeaderButton({
    required this.onPressed,
    this.icon,
    required this.label,
    required this.color,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: onPressed,
      icon: isLoading 
        ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: color.withValues(alpha: 0.5)))
        : (icon != null ? Icon(icon, size: 18) : null),
      label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
      style: ElevatedButton.styleFrom(
        backgroundColor: color.withValues(alpha: 0.1),
        foregroundColor: color,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: color.withValues(alpha: 0.2)),
        ),
      ),
    );
  }
}

class ResponsiveAppHeader extends StatelessWidget {
  final VoidCallback onPickFile;
  final VoidCallback onOptimize;

  const ResponsiveAppHeader({
    super.key,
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
