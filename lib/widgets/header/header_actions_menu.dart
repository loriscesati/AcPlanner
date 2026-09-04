import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/layout_state.dart';

/// Menu dropdown con tutte le azioni secondarie raggruppate
class ActionsMenuButton extends StatelessWidget {
  final bool actionsDisabled;
  final VoidCallback? onPickFile;
  final VoidCallback? onExport;
  final VoidCallback? onTuning;
  final VoidCallback? onNewCalculation;

  const ActionsMenuButton({
    super.key,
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
          icon: layout.showKpis
              ? Icons.visibility_off_rounded
              : Icons.visibility_rounded,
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
              color: enabled
                  ? color.withValues(alpha: 0.1)
                  : colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              icon,
              size: 16,
              color: enabled
                  ? color
                  : colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: enabled
                  ? colorScheme.onSurface
                  : colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottone CTA primario per l'ottimizzazione — unico bottone prominente nell'header
class OptimizeButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool isLoading;
  final String? disabledReason;
  final Color color;

  const OptimizeButton({
    super.key,
    required this.onPressed,
    this.isLoading = false,
    this.disabledReason,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final bool isDisabled = onPressed == null;
    final colorScheme = Theme.of(context).colorScheme;

    final buttonWidget = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: isDisabled
            ? null
            : LinearGradient(
                colors: [color, color.withBlue(220).withGreen(100)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        color: isDisabled
            ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)
            : null,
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
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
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
                  Icon(
                    Icons.bolt_rounded,
                    size: 18,
                    color: isDisabled
                        ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5)
                        : Colors.white,
                  ),
                const SizedBox(width: 8),
                Text(
                  isLoading ? 'OTTIMIZZAZIONE IN CORSO...' : 'OTTIMIZZA AGENDA',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                    color: isDisabled
                        ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5)
                        : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (isDisabled && disabledReason != null) {
      return Tooltip(message: disabledReason!, child: buttonWidget);
    }
    return buttonWidget;
  }
}
