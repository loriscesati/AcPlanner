import 'package:flutter/material.dart';
import '../../../models/planner_models.dart';
import '../../../state/data_state.dart';
import '../../../core/app_design_tokens.dart';

class HoursCell extends StatefulWidget {
  final TaskModel task;
  final TaskModel counterpart;
  final double totalHours;
  final DataState data;
  final Color rowTextColor;
  final ColorScheme colorScheme;
  final bool isPartA;

  const HoursCell({
    super.key,
    required this.task,
    required this.counterpart,
    required this.totalHours,
    required this.data,
    required this.rowTextColor,
    required this.colorScheme,
    required this.isPartA,
  });

  @override
  State<HoursCell> createState() => _HoursCellState();
}

class _HoursCellState extends State<HoursCell> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  late String _lastSavedText;

  @override
  void initState() {
    super.initState();
    final initialText = widget.task.hours.toStringAsFixed(1);
    _controller = TextEditingController(text: initialText);
    _lastSavedText = initialText;
    _focusNode = FocusNode();
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant HoursCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final currentText = widget.task.hours.toStringAsFixed(1);
    if (currentText != _lastSavedText && !_focusNode.hasFocus) {
      _controller.text = currentText;
      _lastSavedText = currentText;
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focusNode.hasFocus) {
      _submitValue();
    }
  }

  void _submitValue() {
    final text = _controller.text.trim();
    if (text == _lastSavedText) return;

    final parsed = double.tryParse(text.replaceAll(',', '.'));
    if (parsed != null && parsed > 0.0 && parsed < widget.totalHours) {
      final newHoursA = widget.isPartA ? parsed : (widget.totalHours - parsed);
      widget.data.updateSplitHours(
        widget.isPartA ? widget.task.id : widget.counterpart.id,
        newHoursA,
      );
      _lastSavedText = widget.task.hours.toStringAsFixed(1);
    } else {
      _controller.text = _lastSavedText;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 50,
          height: 34,
          child: TextField(
            controller: _controller,
            focusNode: _focusNode,
            onSubmitted: (_) => _submitValue(),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: widget.rowTextColor,
            ),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: AppBorderRadius.radiusS,
                borderSide: BorderSide(
                  color: widget.colorScheme.outlineVariant.withValues(
                    alpha: 0.3,
                  ),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: AppBorderRadius.radiusS,
                borderSide: BorderSide(
                  color: widget.colorScheme.outlineVariant.withValues(
                    alpha: 0.3,
                  ),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: AppBorderRadius.radiusS,
                borderSide: BorderSide(
                  color: widget.colorScheme.primary,
                  width: 1.5,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xxs),
        Flexible(
          child: Tooltip(
            message: "Ripartizione: Parte A ${((widget.isPartA ? widget.task.hours : widget.counterpart.hours) / (widget.totalHours > 0 ? widget.totalHours : 1) * 100).toStringAsFixed(0)}% | Parte B ${((widget.isPartA ? widget.counterpart.hours : widget.task.hours) / (widget.totalHours > 0 ? widget.totalHours : 1) * 100).toStringAsFixed(0)}%",
            child: Text(
              "/ ${widget.totalHours.toStringAsFixed(1)} h",
              style: TextStyle(
                fontSize: 11,
                color: widget.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}
