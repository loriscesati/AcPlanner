import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/app_config_state.dart';
import '../../state/data_state.dart';
import '../dialogs/resource_management_dialog.dart';
import '../dialogs/solver_tuning_dialog.dart';
import '../dialogs/scenario_management_dialog.dart';
import '../dialogs/task_management_dialog.dart';
import '../dialogs/business_parameters_dialog.dart';
import '../../core/date_utils.dart';
import '../shared/hover_button.dart';
import '../shared/dialog_frame.dart';

class LeftSidebar extends StatelessWidget {
  const LeftSidebar({super.key});

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigState>();
    final data = context.watch<DataState>();
    final colorScheme = Theme.of(context).colorScheme;

    final isCollapsed = config.isSidebarCollapsed;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      width: isCollapsed ? 80 : 320,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          right: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.35),
            width: 1.2,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 24,
            offset: const Offset(4, 0),
          ),
        ],
      ),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: 80,
          maxWidth: 320,
          child: SizedBox(
            width: 320,
            child: Column(
              children: [
                _buildBrandingHeader(context, config, isCollapsed),
                Expanded(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: isCollapsed ? 0 : 1,
                    curve: Curves.easeInOut,
                    child: isCollapsed
                        ? const SizedBox.shrink()
                        : SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 12),
                                _MonthSelector(
                                  referenceMonth: config.referenceMonth,
                                  onChanged: (newMonth) => config.setReferenceMonth(newMonth),
                                ),
                                const SizedBox(height: 24),
                                _buildTimeFenceSelector(context, config),
                                const SizedBox(height: 20),
                                _buildSidebarDivider(context),
                                const SizedBox(height: 20),
                                _buildResourceManagementButton(context, config, data),
                                const SizedBox(height: 28),
                                _buildTaskManagementButton(context, data),
                                const SizedBox(height: 28),
                                _buildScenarioManagementButton(context, config),
                                const SizedBox(height: 20),
                                _buildSidebarDivider(context),
                                const SizedBox(height: 20),
                                _buildBusinessParametersButton(context, config),
                                const SizedBox(height: 28),
                                _buildWeightsButton(context, config),
                                const SizedBox(height: 40),
                              ],
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBrandingHeader(BuildContext context, AppConfigState config, bool isCollapsed) {
    final colorScheme = Theme.of(context).colorScheme;

    return SizedBox(
      height: 60,
      width: 320,
      child: Stack(
        children: [
          // Logo aziendale e testo (sfuma a 0 quando collassato)
          Positioned(
            left: 16,
            top: 15,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: isCollapsed ? 0.0 : 1.0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: colorScheme.primary.withValues(alpha: 0.25),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.calendar_today_rounded,
                      color: Colors.white,
                      size: 15,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    "PANNELLO CONTROLLO",
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Pulsante di Collasso/Espansione Animato
          AnimatedPositioned(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            left: isCollapsed ? 22 : 268,
            top: 12,
            child: HoverButton(
              onTap: () => config.toggleSidebar(),
              isCircle: true,
              enableShadow: false,
              hoverColorOverride: colorScheme.primary.withValues(alpha: 0.08),
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                ),
                child: AnimatedRotation(
                  turns: isCollapsed ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.chevron_left_rounded,
                    color: colorScheme.primary,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimeFenceSelector(BuildContext context, AppConfigState config) {
    final colorScheme = Theme.of(context).colorScheme;
    final displayDate = config.timeFence != null
        ? "${config.timeFence!.day} ${_getMonthName(config.timeFence!.month)} ${config.timeFence!.year}"
        : "Inizio mese";

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lock_clock_outlined, size: 15, color: colorScheme.primary),
              const SizedBox(width: 8),
              const Text(
                "Calcola da:",
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.2),
              ),
              const SizedBox(width: 4),
              _buildInfoIcon(
                context,
                "Il solver non modifica il piano prima di questa data. I task con data fissa antecedente vengono bloccati automaticamente.",
              ),
            ],
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: config.timeFence ?? DateTime.now(),
                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
              );
              if (!context.mounted) return;
              if (picked != null) config.setTimeFence(picked);
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      displayDate.toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: config.timeFence != null ? colorScheme.primary : colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  if (config.timeFence != null)
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 15),
                      onPressed: () => config.setTimeFence(null),
                      visualDensity: VisualDensity.compact,
                    )
                  else
                    Icon(Icons.calendar_month_rounded, size: 16, color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResourceManagementButton(BuildContext context, AppConfigState config, DataState data) {
    final activeMods = data.modifiers.keys.where((d) => 
      d.year == config.referenceMonth.year && d.month == config.referenceMonth.month
    ).length;

    return _SolidActionButton(
      onPressed: () => AppDialog.show(
        context: context,
        child: const ResourceManagementDialog(),
      ),
      icon: Icons.people_alt_rounded,
      label: "GESTIONE RISORSE",
      badgeCount: activeMods,
    );
  }

  Widget _buildTaskManagementButton(BuildContext context, DataState data) {
    return _SolidActionButton(
      onPressed: data.isDataLoaded
          ? () => AppDialog.show(
                context: context,
                child: const TaskManagementDialog(),
              )
          : null,
      icon: Icons.assignment_rounded,
      label: "GESTIONE CANTIERI",
    );
  }

  Widget _buildScenarioManagementButton(BuildContext context, AppConfigState config) {
    return _SolidActionButton(
      onPressed: () => AppDialog.show(
        context: context,
        child: const ScenarioManagementDialog(),
      ),
      icon: Icons.schema_rounded,
      label: "SALVA / APRI PROGRAMMA",
    );
  }

  Widget _buildSidebarDivider(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.outlineVariant.withValues(alpha: 0.0),
            colorScheme.outlineVariant.withValues(alpha: 0.4),
            colorScheme.outlineVariant.withValues(alpha: 0.0),
          ],
        ),
      ),
    );
  }

  Widget _buildBusinessParametersButton(BuildContext context, AppConfigState config) {
    return _OutlineActionButton(
      onPressed: () => AppDialog.show(
        context: context,
        child: const BusinessParametersDialog(),
      ),
      icon: Icons.business_center_rounded,
      label: "PARAMETRI AZIENDALI",
      borderColor: Colors.red,
      backgroundColor: Colors.white,
      textColor: Colors.red,
      hoverColor: Colors.red.withValues(alpha: 0.05),
    );
  }

  Widget _buildWeightsButton(BuildContext context, AppConfigState config) {
    return _OutlineActionButton(
      onPressed: () => AppDialog.show(
        context: context,
        child: const SolverTuningDialog(),
      ),
      icon: Icons.settings_input_component_rounded,
      label: "MODIFICA PESI",
    );
  }

  Widget _buildInfoIcon(BuildContext context, String message) {
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      child: Icon(
        Icons.info_outline_rounded,
        size: 13,
        color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );
  }

  String _getMonthName(int month) {
    return kItalianMonths[month - 1];
  }
}

class _MonthSelector extends StatefulWidget {
  final DateTime referenceMonth;
  final ValueChanged<DateTime> onChanged;

  const _MonthSelector({
    required this.referenceMonth,
    required this.onChanged,
  });

  @override
  State<_MonthSelector> createState() => _MonthSelectorState();
}

class _MonthSelectorState extends State<_MonthSelector> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _isHovered 
              ? colorScheme.primaryContainer.withValues(alpha: 0.12)
              : colorScheme.primaryContainer.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _isHovered 
                ? colorScheme.primary.withValues(alpha: 0.25)
                : colorScheme.primary.withValues(alpha: 0.08),
            width: 1.2,
          ),
          boxShadow: [
            if (_isHovered)
              BoxShadow(
                color: colorScheme.primary.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildChevron(
              context,
              icon: Icons.chevron_left_rounded,
              onTap: () => widget.onChanged(
                DateTime(widget.referenceMonth.year, widget.referenceMonth.month - 1, 1),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedScale(
                    scale: _isHovered ? 1.02 : 1.0,
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      kItalianMonths[widget.referenceMonth.month - 1].toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        color: colorScheme.primary,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.referenceMonth.year.toString(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
            ),
            _buildChevron(
              context,
              icon: Icons.chevron_right_rounded,
              onTap: () => widget.onChanged(
                DateTime(widget.referenceMonth.year, widget.referenceMonth.month + 1, 1),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChevron(BuildContext context, {required IconData icon, required VoidCallback onTap}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Ink(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
            shape: BoxShape.circle,
          ),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Icon(icon, size: 20, color: colorScheme.primary),
          ),
        ),
      ),
    );
  }
}



class _SolidActionButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final IconData icon;
  final String label;
  final int? badgeCount;

  const _SolidActionButton({
    required this.onPressed,
    required this.icon,
    required this.label,
    this.badgeCount,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final primary = colorScheme.primary;

    return HoverButton(
      onTap: onPressed,
      hoverScale: 1.02,
      pressScale: 0.96,
      enableShadow: true,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: primary,
          borderRadius: BorderRadius.circular(16),
        ),
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            if (badgeCount != null && badgeCount! > 0) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.all(5),
                decoration: const BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  badgeCount.toString(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OutlineActionButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final IconData icon;
  final String label;
  final Color? borderColor;
  final Color? backgroundColor;
  final Color? textColor;
  final Color? hoverColor;

  const _OutlineActionButton({
    required this.onPressed,
    required this.icon,
    required this.label,
    this.borderColor,
    this.backgroundColor,
    this.textColor,
    this.hoverColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final finalBorderColor = borderColor ?? colorScheme.primary.withValues(alpha: 0.25);
    final finalBgColor = backgroundColor ?? Colors.transparent;
    final finalTextColor = textColor ?? colorScheme.onSurfaceVariant.withValues(alpha: 0.8);
    final finalHoverColor = hoverColor ?? colorScheme.primary.withValues(alpha: 0.05);

    return HoverButton(
      onTap: onPressed,
      hoverScale: 1.02,
      pressScale: 0.96,
      enableShadow: false,
      hoverColorOverride: finalHoverColor,
      backgroundColor: finalBgColor,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: finalBorderColor,
        width: 1.2,
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: finalTextColor,
              size: 17,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: finalTextColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
