import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/planner_models.dart';
import '../../state/app_config_state.dart';
import '../../state/data_state.dart';
import 'calendar_day_tile.dart';
import '../shared/dialog_frame.dart';
import '../shared/hover_button.dart';

class ResourceManagementDialog extends StatefulWidget {
  const ResourceManagementDialog({super.key});

  @override
  State<ResourceManagementDialog> createState() => _ResourceManagementDialogState();
}

class _ResourceManagementDialogState extends State<ResourceManagementDialog> {
  final Map<DateTime, DayCapacityModifiers> _draftModifiers = {};
  CalendarTag? _activeTag = CalendarTag.tecnicoIndisponibile;

  // Cronologia per memorizzare i passaggi precedenti (Undo)
  final List<Map<DateTime, DayCapacityModifiers>> _history = [];

  @override
  void initState() {
    super.initState();
    final data = context.read<DataState>();
    data.modifiers.forEach((key, val) {
      _draftModifiers[key] = val.clone();
    });
  }

  void _saveToHistory() {
    final Map<DateTime, DayCapacityModifiers> snapshot = {};
    _draftModifiers.forEach((key, val) {
      snapshot[key] = val.clone();
    });
    _history.add(snapshot);
  }

  void _updateModifierLocal(DateTime date, CalendarTag tag, bool isIncrement) {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final mod = _draftModifiers.putIfAbsent(normalizedDate, () => DayCapacityModifiers());

    if (tag == CalendarTag.chiusuraAziendale) {
      mod.chiusuraAziendale = isIncrement;
      if (!isIncrement && date.weekday < 6) {
        mod.straordinario = null;
      }
    } else {
      if (isIncrement) {
        switch (tag) {
          case CalendarTag.tecnicoIndisponibile: mod.tecnicoIndisponibile++; break;
          case CalendarTag.meccanico: mod.meccanico++; break;
          case CalendarTag.demo: mod.demo++; break;
          default: break;
        }
      } else {
        switch (tag) {
          case CalendarTag.tecnicoIndisponibile: if (mod.tecnicoIndisponibile > 0) mod.tecnicoIndisponibile--; break;
          case CalendarTag.meccanico: if (mod.meccanico > 0) mod.meccanico--; break;
          case CalendarTag.demo: if (mod.demo > 0) mod.demo--; break;
          default: break;
        }
      }
    }

    if (mod.isEmpty) {
      _draftModifiers.remove(normalizedDate);
    }
  }

  void _updateOvertimeLocal(DateTime date, OvertimeConfig? config) {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    if (config == null) {
      if (_draftModifiers.containsKey(normalizedDate)) {
        _draftModifiers[normalizedDate]!.straordinario = null;
        if (_draftModifiers[normalizedDate]!.isEmpty) {
          _draftModifiers.remove(normalizedDate);
        }
      }
    } else {
      final mod = _draftModifiers.putIfAbsent(normalizedDate, () => DayCapacityModifiers());
      mod.straordinario = config;
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfigState>();
    final data = context.watch<DataState>();
    final colorScheme = Theme.of(context).colorScheme;

    return BaseDialogFrame(
      width: 800,
      height: 720,
      onSave: () {
        data.replaceModifiers(_draftModifiers);
        Navigator.pop(context);
      },
      onClose: () => Navigator.pop(context),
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
          const SizedBox(height: 20),
          Expanded(
            child: LayoutBuilder(builder: (context, constraints) {
              final cellHeight = ((constraints.maxHeight - 80) / 6).clamp(48.0, 80.0);
              return _ResourceCalendar(
                month: config.referenceMonth, 
                config: config, 
                draftModifiers: _draftModifiers,
                cellHeight: cellHeight, 
                activeTag: _activeTag,
                onModifierChanged: (day, tag, isInc) => setState(() {
                  _saveToHistory();
                  _updateModifierLocal(day, tag, isInc);
                }),
                onOvertimeChanged: (day, overtimeConf) => setState(() {
                  _saveToHistory();
                  _updateOvertimeLocal(day, overtimeConf);
                }),
              );
            }),
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              OutlinedButton.icon(
                onPressed: _history.isNotEmpty
                    ? () => setState(() {
                          _draftModifiers.clear();
                          _draftModifiers.addAll(_history.removeLast());
                        })
                    : null,
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: const Text("Annulla ultima modifica"),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              TextButton.icon(
                onPressed: _draftModifiers.isNotEmpty
                    ? () => setState(() {
                          _saveToHistory();
                          _draftModifiers.clear();
                        })
                    : null,
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text("Pulisci tutto"),
                style: TextButton.styleFrom(
                  foregroundColor: colorScheme.error,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(ColorScheme colorScheme) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        "GESTIONE RISORSE E CALENDARIO", 
        style: TextStyle(
          fontFamily: 'Neuropol', 
          fontSize: 19, 
          fontWeight: FontWeight.bold, 
          letterSpacing: -0.5, 
          color: colorScheme.primary
        )
      ),
      Text(
        "Seleziona i giorni per definire le indisponibilità ed inserire gli eventi", 
        style: TextStyle(color: colorScheme.onSurfaceVariant)
      ),
    ],
  );
}

class _ResourceCalendar extends StatelessWidget {
  final DateTime month;
  final AppConfigState config;
  final Map<DateTime, DayCapacityModifiers> draftModifiers;
  final double cellHeight;
  final CalendarTag? activeTag;
  final Function(DateTime day, CalendarTag tag, bool isIncrement) onModifierChanged;
  final Function(DateTime day, OvertimeConfig? config) onOvertimeChanged;

  const _ResourceCalendar({
    required this.month, 
    required this.config, 
    required this.draftModifiers, 
    required this.cellHeight, 
    this.activeTag,
    required this.onModifierChanged,
    required this.onOvertimeChanged,
  });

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
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7, 
              mainAxisSpacing: 4, 
              crossAxisSpacing: 4, 
              mainAxisExtent: cellHeight
            ),
            itemCount: 42,
            itemBuilder: (context, index) {
              final dayIndex = index - offset;
              if (dayIndex < 0 || dayIndex >= lastDay.day) return const SizedBox.shrink();
              final day = DateTime(month.year, month.month, dayIndex + 1);
              return CalendarDayTile(
                day: day, 
                modifier: draftModifiers[day], 
                activeTag: activeTag, 
                cellHeight: cellHeight,
                onModifierChanged: onModifierChanged,
                onOvertimeChanged: onOvertimeChanged,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMonthPicker(ColorScheme colorScheme) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(
        icon: const Icon(Icons.chevron_left), 
        onPressed: () => config.setReferenceMonth(DateTime(month.year, month.month - 1, 1))
      ),
      const SizedBox(width: 16),
      Text(
        "${_getMonthName(month.month).toUpperCase()} ${month.year}", 
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)
      ),
      const SizedBox(width: 16),
      IconButton(
        icon: const Icon(Icons.chevron_right), 
        onPressed: () => config.setReferenceMonth(DateTime(month.year, month.month + 1, 1))
      ),
    ],
  );

  Widget _buildWeekHeader(ColorScheme colorScheme) => Row(
    children: ["LUN", "MAR", "MER", "GIO", "VEN", "SAB", "DOM"]
        .map((d) => Expanded(
              child: Center(
                child: Text(
                  d, 
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: colorScheme.onSurfaceVariant)
                )
              )
            ))
        .toList(),
  );

  String _getMonthName(int month) => [
        "Gennaio", "Febbraio", "Marzo", "Aprile", "Maggio", "Giugno", 
        "Luglio", "Agosto", "Settembre", "Ottobre", "Novembre", "Dicembre"
      ][month - 1];
}

class _TagChip extends StatelessWidget {
  final CalendarTag tag;
  final String label;
  final Color color;
  final ColorScheme colorScheme;
  final bool isSelected;
  final ValueChanged<bool> onSelected;

  const _TagChip({
    required this.tag, 
    required this.label, 
    required this.color, 
    required this.colorScheme, 
    required this.isSelected, 
    required this.onSelected
  });

  @override
  Widget build(BuildContext context) {
    final finalBgColor = isSelected ? color.withValues(alpha: 0.15) : Colors.transparent;
    final finalBorderColor = isSelected ? color : color.withValues(alpha: 0.5);
    final finalTextColor = isSelected ? color : colorScheme.onSurface;

    return HoverButton(
      onTap: () => onSelected(!isSelected),
      hoverScale: 1.05,
      pressScale: 0.95,
      enableShadow: false,
      hoverColorOverride: color.withValues(alpha: 0.08),
      backgroundColor: finalBgColor,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: finalBorderColor,
        width: 2.0,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: finalTextColor,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class _TagSelectionBar extends StatelessWidget {
  final CalendarTag? selectedTag;
  final ValueChanged<CalendarTag?> onTagSelected;
  final ColorScheme colorScheme;

  const _TagSelectionBar({
    required this.selectedTag, 
    required this.onTagSelected, 
    required this.colorScheme
  });

  @override
  Widget build(BuildContext context) {
    final tags = [
      (CalendarTag.tecnicoIndisponibile, "Tecnico Indisponibile", Colors.red),
      (CalendarTag.chiusuraAziendale, "Chiusura Aziendale", Colors.green),
      (CalendarTag.meccanico, "Furgone non disponibile", Colors.grey),
      (CalendarTag.demo, "DEMO", Colors.blue),
      (CalendarTag.straordinario, "Straordinario", Colors.amber),
    ];

    final row1 = tags.take(3).map((t) => _TagChip(
      tag: t.$1,
      label: t.$2,
      color: t.$3,
      colorScheme: colorScheme,
      isSelected: selectedTag == t.$1,
      onSelected: (v) => onTagSelected(v ? t.$1 : null),
    )).toList();

    final row2 = tags.skip(3).map((t) => _TagChip(
      tag: t.$1,
      label: t.$2,
      color: t.$3,
      colorScheme: colorScheme,
      isSelected: selectedTag == t.$1,
      onSelected: (v) => onTagSelected(v ? t.$1 : null),
    )).toList();

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: row1.map((chip) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: chip,
            )).toList(),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: row2.map((chip) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: chip,
            )).toList(),
          ),
        ],
      ),
    );
  }
}
