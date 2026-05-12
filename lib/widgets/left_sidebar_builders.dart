part of 'left_sidebar.dart';

extension _LeftSidebarBuilders on LeftSidebar {
  Widget _buildToggleButton(BuildContext context, AppConfigState config) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      height: 60,
      alignment: config.isSidebarCollapsed ? Alignment.center : Alignment.centerRight,
      padding: EdgeInsets.symmetric(horizontal: config.isSidebarCollapsed ? 0 : 8),
      child: IconButton(
        onPressed: () => config.toggleSidebar(),
        icon: AnimatedRotation(
          duration: const Duration(milliseconds: 300),
          turns: config.isSidebarCollapsed ? 0 : 0.5,
          child: Icon(
            Icons.keyboard_double_arrow_right_rounded,
            color: colorScheme.primary,
            size: 24,
          ),
        ),
        tooltip: config.isSidebarCollapsed ? "Espandi Sidebar" : "Comprimi Sidebar",
      ),
    );
  }

  Widget _buildMonthSelector(BuildContext context, AppConfigState config) {
    final colorScheme = Theme.of(context).colorScheme;
    final months = [
      "Gennaio", "Febbraio", "Marzo", "Aprile", "Maggio", "Giugno",
      "Luglio", "Agosto", "Settembre", "Ottobre", "Novembre", "Dicembre"
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.1)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () => config.setReferenceMonth(
              DateTime(config.referenceMonth.year, config.referenceMonth.month - 1, 1),
            ),
          ),
          Column(
            children: [
              Text(
                months[config.referenceMonth.month - 1].toUpperCase(),
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  color: colorScheme.primary,
                  letterSpacing: 1.2,
                ),
              ),
              Text(
                config.referenceMonth.year.toString(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () => config.setReferenceMonth(
              DateTime(config.referenceMonth.year, config.referenceMonth.month + 1, 1),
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lock_clock_outlined, size: 16, color: colorScheme.primary),
              const SizedBox(width: 8),
              const Text(
                "Calcola da:",
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 4),
              _buildInfoIcon(
                context,
                "Il solver non modifica il piano prima di questa data. I task con data fissa antecedente vengono bloccati automaticamente.",
              ),
            ],
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: config.timeFence ?? DateTime.now(),
                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
              );
              if (picked != null) config.setTimeFence(picked);
            },
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    displayDate.toUpperCase(),
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                      color: config.timeFence != null ? colorScheme.primary : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (config.timeFence != null)
                  IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => config.setTimeFence(null),
                    visualDensity: VisualDensity.compact,
                  )
                else
                  const Icon(Icons.calendar_month_rounded, size: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResourceManagementButton(BuildContext context, AppConfigState config, DataState data) {
    final colorScheme = Theme.of(context).colorScheme;
    final activeMods = data.modifiers.keys.where((d) => 
      d.year == config.referenceMonth.year && d.month == config.referenceMonth.month
    ).length;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => showDialog(
              context: context,
              builder: (context) => const ResourceManagementDialog(),
            ),
            icon: const Icon(Icons.people_alt_rounded),
            label: const Text(
              "GESTIONE RISORSE",
              style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 0.8),
            ),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 4,
              shadowColor: colorScheme.primary.withValues(alpha: 0.3),
            ),
          ),
        ),
        if (activeMods > 0)
          Positioned(
            top: -5,
            right: -5,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
              ),
              child: Text(
                activeMods.toString(),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBusinessParametersSection(BuildContext context, AppConfigState config) {
    final colorScheme = Theme.of(context).colorScheme;
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 20),
          child: Text(
            "PARAMETRI AZIENDALI",
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.5,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
          ),
        ),
        _buildBusinessSlider(
          context,
          label: "Ore per turno",
          subtitle: "h/giorno per tecnico",
          value: config.hMax,
          min: 4,
          max: 12,
          suffix: "h",
          onChanged: (v) => config.setHMax(v),
        ),
        const SizedBox(height: 20),
        _buildStepperRow(
          context,
          label: "Organico",
          subtitle: "Tecnici disponibili",
          value: config.nMax,
          onChanged: (v) => config.setNMax(v),
        ),
        const SizedBox(height: 20),
        _buildStepperRow(
          context,
          label: "Furgoni",
          subtitle: "Capacità logistica",
          value: config.vansCount,
          onChanged: (v) => config.setVansCount(v),
        ),
        const SizedBox(height: 20),
        _buildBusinessSlider(
          context,
          label: "Buffer Sicurezza",
          subtitle: "Margine ore cantieri",
          value: (config.bufferTime - 1.0) * 100,
          min: 0,
          max: 50,
          suffix: "%",
          onChanged: (v) => config.setBufferTime(1.0 + (v / 100)),
        ),
        const SizedBox(height: 20),
        _buildBusinessSlider(
          context,
          label: "Tempo spostamento",
          subtitle: "Tra cantieri diversi",
          value: config.travelTimeBetweenTasks,
          min: 0,
          max: 4,
          divisions: 8,
          suffix: "h",
          onChanged: (v) => config.setTravelTimeBetweenTasks(v),
        ),
        const SizedBox(height: 24),
        _buildMultiCantiereToggle(context, config),
      ],
    );
  }

  Widget _buildMultiCantiereToggle(BuildContext context, AppConfigState config) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: SwitchListTile(
        value: config.allowMultipleTasksPerDay,
        onChanged: (v) => config.setAllowMultipleTasksPerDay(v),
        title: Row(
          children: [
            const Text(
              "Multi-cantiere",
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 6),
            _buildInfoIcon(context, "Permette a un tecnico di lavorare su più cantieri nella stessa giornata."),
          ],
        ),
        subtitle: Text(
          config.allowMultipleTasksPerDay ? "Attivo" : "Disattivato",
          style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  Widget _buildWeightsButton(BuildContext context, AppConfigState config) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () => showDialog(
          context: context,
          builder: (context) => const SolverTuningDialog(),
        ),
        icon: const Icon(Icons.settings_input_component_rounded, size: 18),
        label: const Text(
          "MODIFICA PESI",
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5),
        ),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          side: BorderSide(color: colorScheme.primary.withValues(alpha: 0.3)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  Widget _buildBusinessSlider(
    BuildContext context, {
    required String label,
    required String subtitle,
    required double value,
    required double min,
    required double max,
    required String suffix,
    int? divisions,
    required ValueChanged<double> onChanged,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                Text(subtitle, style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant)),
              ],
            ),
            Text(
              "${value.toStringAsFixed(value == value.toInt() ? 0 : 1)} $suffix",
              style: TextStyle(fontWeight: FontWeight.w900, color: colorScheme.primary, fontSize: 14),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions ?? ((max - min) * 2).toInt(),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _buildStepperRow(
    BuildContext context, {
    required String label,
    required String subtitle,
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              Text(subtitle, style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.remove, size: 16),
                onPressed: value > 1 ? () => onChanged(value - 1) : null,
              ),
              SizedBox(
                width: 30,
                child: Text(
                  value.toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add, size: 16),
                onPressed: value < 50 ? () => onChanged(value + 1) : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInfoIcon(BuildContext context, String message) {
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      child: Icon(
        Icons.info_outline_rounded,
        size: 14,
        color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
      ),
    );
  }

  String _getMonthName(int month) {
    const names = [
      "Gennaio", "Febbraio", "Marzo", "Aprile", "Maggio", "Giugno",
      "Luglio", "Agosto", "Settembre", "Ottobre", "Novembre", "Dicembre"
    ];
    return names[month - 1];
  }
}
