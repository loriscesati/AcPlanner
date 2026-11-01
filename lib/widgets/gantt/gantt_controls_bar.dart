import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/drafting_state.dart';
import '../../state/data_state.dart';
import '../../state/solver_state.dart';
import '../../state/app_config_state.dart';
import '../shared/app_standard_button.dart';

class GanttControlsBar extends StatelessWidget {
  const GanttControlsBar({super.key});

  @override
  Widget build(BuildContext context) {
    final draftingState = context.watch<DraftingState?>();
    if (draftingState == null) return const SizedBox.shrink();

    final isDraft = draftingState.isDraftMode;
    final isSwapReady = draftingState.isSwapReady;
    final sourceSelection = draftingState.sourceSelection;
    final pendingOverrides = draftingState.pendingOverrides;
    final theme = Theme.of(context);

    if (isDraft) {
      final String bannerText;
      if (sourceSelection == null) {
        bannerText =
            'Passo 1: Seleziona il cantiere o i giorni da spostare (Sorgente)';
      } else if (!isSwapReady) {
        bannerText =
            'Passo 2: Seleziona destinazione (Assegnati ${draftingState.targetDaysCount} su ${sourceSelection.selectedDays.length} gg)';
      } else {
        bannerText = 'Passo 3: Pronto per lo scambio. Premi INVIO.';
      }

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary,
          border: Border(
            bottom: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSwapReady
                  ? Icons.swap_horiz
                  : (sourceSelection != null
                      ? Icons.arrow_forward
                      : Icons.touch_app),
              size: 20,
              color: theme.colorScheme.onPrimary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                bannerText,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onPrimary,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            AppStandardButton(
              label: 'Annulla (ESC)',
              icon: Icons.close,
              variant: AppButtonVariant.outlined,
              isCompact: true,
              onPressed: () {
                draftingState.cancelSelection();
              },
            ),
            const SizedBox(width: 8),
            AppStandardButton(
              label: 'Conferma Scambio (INVIO)',
              icon: Icons.check,
              variant: AppButtonVariant.success,
              isCompact: true,
              onPressed:
                  isSwapReady ? () => draftingState.confirmSwap(context) : null,
            ),
            if (pendingOverrides.isNotEmpty) ...[
              const SizedBox(width: 8),
              IconButton(
                icon: Icon(
                  Icons.undo,
                  size: 20,
                  color: theme.colorScheme.onPrimary,
                ),
                tooltip: 'Annulla Tutte',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  draftingState.clearOverrides();
                },
              ),
              const SizedBox(width: 4),
              AppStandardButton(
                label: 'Applica Modifiche (${pendingOverrides.length})',
                icon: Icons.check,
                variant: AppButtonVariant.secondary,
                isCompact: true,
                onPressed: () {
                  final overrides = draftingState.pendingOverrides;
                  context.read<DataState>().applyDraftOverrides(overrides);
                  draftingState.setDraftMode(false);
                  context.read<SolverState>().optimize(
                    config: context.read<AppConfigState>(),
                    dataState: context.read<DataState>(),
                  );
                },
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 6.0),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.calendar_month,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Text(
            'Pianificazione Gantt',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const Spacer(),
          if (pendingOverrides.isNotEmpty) ...[
            IconButton(
              icon: const Icon(Icons.undo, size: 20),
              tooltip: 'Annulla Tutte',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                draftingState.clearOverrides();
              },
            ),
            const SizedBox(width: 8),
            AppStandardButton(
              label: 'Applica Modifiche (${pendingOverrides.length})',
              icon: Icons.check,
              variant: AppButtonVariant.primary,
              isCompact: true,
              onPressed: () {
                final overrides = draftingState.pendingOverrides;
                context.read<DataState>().applyDraftOverrides(overrides);
                draftingState.setDraftMode(false);
                context.read<SolverState>().optimize(
                  config: context.read<AppConfigState>(),
                  dataState: context.read<DataState>(),
                );
              },
            ),
            const SizedBox(width: 8),
          ],
          AppStandardButton(
            label: 'Modifica Bozza',
            icon: Icons.edit_outlined,
            variant: AppButtonVariant.outlined,
            isCompact: true,
            onPressed: () {
              context.read<DraftingState>().toggleDraftMode();
            },
          ),
        ],
      ),
    );
  }
}

