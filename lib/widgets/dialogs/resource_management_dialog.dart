import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/planner_models.dart';
import '../../state/app_config_state.dart';
import '../../state/data_state.dart';
import 'calendar_day_tile.dart';

class ResourceManagementDialog extends StatefulWidget {
  const ResourceManagementDialog({super.key});
  @override
  State<ResourceManagementDialog> createState() => _ResourceManagementDialogState();
}

class _ResourceManagementDialogState extends State<ResourceManagementDialog> {
  CalendarTag? _activeTag;

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigState>();
    final data = context.watch<DataState>();
    final colorScheme = Theme.of(context).colorScheme;

    return Dialog(
      backgroundColor: colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Container(
        width: 800, height: 700, padding: const EdgeInsets.all(32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(colorScheme),
            const SizedBox(height: 16),
            _TagSelectionBar(
              selectedTag: _activeTag,
              onTagSelected: (tag) => setState(() => _activeTag = tag),
              colorScheme: colorScheme,
            ),
            const SizedBox(height: 32),
            Expanded(
              child: LayoutBuilder(builder: (context, constraints) {
                final cellHeight = ((constraints.maxHeight - 110) / 6).clamp(48.0, 80.0);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: _ResourceCalendar(
                      month: config.referenceMonth, config: config, data: data,
                      cellHeight: cellHeight, activeTag: _activeTag,
                    )),
                    const SizedBox(width: 32),
                    _buildSidebar(colorScheme, data),
                  ],
                );
              }),
            ),
            const SizedBox(height: 24),
            _buildFooter(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ColorScheme colorScheme) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text("GESTIONE RISORSE E CALENDARIO", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: -0.5, color: colorScheme.primary)),
        Text("Seleziona i giorni per definire le indisponibilità", style: TextStyle(color: colorScheme.onSurfaceVariant)),
      ]),
      IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
    ],
  );

  Widget _buildSidebar(ColorScheme colorScheme, DataState data) => Expanded(
    flex: 1,
    child: SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 40),
        const Divider(),
        const SizedBox(height: 16),
        TextButton.icon(
          onPressed: () => data.clearModifiers(),
          icon: const Icon(Icons.delete_sweep_outlined, size: 18),
          label: const Text("Pulisci tutto"),
          style: TextButton.styleFrom(foregroundColor: colorScheme.error),
        ),
      ]),
    ),
  );

  Widget _buildFooter(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text("ANNULLA")),
      const SizedBox(width: 12),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: const Text("SALVA E CHIUDI"),
      ),
    ],
  );
}

class _ResourceCalendar extends StatelessWidget {
  final DateTime month;
  final AppConfigState config;
  final DataState data;
  final double cellHeight;
  final CalendarTag? activeTag;

  const _ResourceCalendar({required this.month, required this.config, required this.data, required this.cellHeight, this.activeTag});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final firstDay = DateTime(month.year, month.month, 1);
    final lastDay = DateTime(month.year, month.month + 1, 0);
    final offset = firstDay.weekday - 1;

    return Column(
      children: [
        _buildMonthPicker(colorScheme),
        const SizedBox(height: 16),
        _buildWeekHeader(colorScheme),
        const SizedBox(height: 12),
        Expanded(
          child: GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, mainAxisSpacing: 4, crossAxisSpacing: 4, mainAxisExtent: cellHeight),
            itemCount: 42,
            itemBuilder: (context, index) {
              final dayIndex = index - offset;
              if (dayIndex < 0 || dayIndex >= lastDay.day) return const SizedBox.shrink();
              final day = DateTime(month.year, month.month, dayIndex + 1);
              return CalendarDayTile(day: day, modifier: data.modifiers[day], data: data, activeTag: activeTag, cellHeight: cellHeight);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMonthPicker(ColorScheme colorScheme) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => config.setReferenceMonth(DateTime(month.year, month.month - 1, 1))),
      const SizedBox(width: 16),
      Text("${_getMonthName(month.month).toUpperCase()} ${month.year}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      const SizedBox(width: 16),
      IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => config.setReferenceMonth(DateTime(month.year, month.month + 1, 1))),
    ],
  );

  Widget _buildWeekHeader(ColorScheme colorScheme) => Row(
    children: ["LUN", "MAR", "MER", "GIO", "VEN", "SAB", "DOM"].map((d) => Expanded(child: Center(child: Text(d, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: colorScheme.onSurfaceVariant))))).toList(),
  );

  String _getMonthName(int month) => ["Gennaio", "Febbraio", "Marzo", "Aprile", "Maggio", "Giugno", "Luglio", "Agosto", "Settembre", "Ottobre", "Novembre", "Dicembre"][month - 1];
}

class _TagChip extends StatelessWidget {
  final CalendarTag tag;
  final String label;
  final Color color;
  final ColorScheme colorScheme;
  final bool isSelected;
  final ValueChanged<bool> onSelected;

  const _TagChip({required this.tag, required this.label, required this.color, required this.colorScheme, required this.isSelected, required this.onSelected});

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label), selected: isSelected, onSelected: onSelected,
    selectedColor: color.withValues(alpha: 0.2),
    labelStyle: TextStyle(color: isSelected ? color : colorScheme.onSurface, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal),
    side: BorderSide(color: isSelected ? color : colorScheme.outlineVariant),
  );
}

class _TagSelectionBar extends StatelessWidget {
  final CalendarTag? selectedTag;
  final ValueChanged<CalendarTag?> onTagSelected;
  final ColorScheme colorScheme;

  const _TagSelectionBar({required this.selectedTag, required this.onTagSelected, required this.colorScheme});

  @override
  Widget build(BuildContext context) {
    final tags = [
      (CalendarTag.tecnicoIndisponibile, "Tecnico Indisponibile", Colors.red),
      (CalendarTag.chiusuraAziendale, "Chiusura Aziendale", Colors.green),
      (CalendarTag.meccanico, "Meccanico", Colors.grey),
      (CalendarTag.demo, "DEMO", Colors.blue),
      (CalendarTag.straordinario, "Straordinario", Colors.amber),
    ];
    return Wrap(spacing: 12, children: tags.map((t) => _TagChip(tag: t.$1, label: t.$2, color: t.$3, colorScheme: colorScheme, isSelected: selectedTag == t.$1, onSelected: (v) => onTagSelected(v ? t.$1 : null))).toList());
  }
}
