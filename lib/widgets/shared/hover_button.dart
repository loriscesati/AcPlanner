import 'package:flutter/material.dart';

/// Un widget contenitore generico che aggiunge effetti di hover e pressione a qualsiasi figlio.
/// Gestisce la variazione di scala, la luminosità e l'ombra dinamica al tocco.
class HoverButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double hoverScale;
  final double pressScale;
  final bool enableShadow;
  final bool isCircle;
  final Color? hoverColorOverride;
  final Color? backgroundColor;
  final Border? border;
  final BorderRadius? borderRadius;

  const HoverButton({
    super.key,
    required this.child,
    this.onTap,
    this.hoverScale = 1.08,
    this.pressScale = 0.94,
    this.enableShadow = true,
    this.isCircle = false,
    this.hoverColorOverride,
    this.backgroundColor,
    this.border,
    this.borderRadius,
  });

  @override
  State<HoverButton> createState() => _HoverButtonState();
}

class _HoverButtonState extends State<HoverButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final scale = widget.onTap == null
        ? 1.0
        : (_isPressed
              ? widget.pressScale
              : (_isHovered ? widget.hoverScale : 1.0));

    final blurRadius = widget.enableShadow
        ? (_isPressed ? 4.0 : (_isHovered ? 14.0 : 8.0))
        : 0.0;

    final shadowOffset = _isPressed
        ? const Offset(0, 1.5)
        : (_isHovered ? const Offset(0, 5) : const Offset(0, 3));

    final baseBorderRadius = widget.isCircle
        ? null
        : (widget.borderRadius ?? BorderRadius.circular(12));

    return MouseRegion(
      opaque: true,
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) {
        if (widget.onTap != null) setState(() => _isHovered = true);
      },
      onExit: (_) => setState(() {
        _isHovered = false;
        _isPressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          if (widget.onTap != null) setState(() => _isPressed = true);
        },
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              shape: widget.isCircle ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: baseBorderRadius,
              color: _isHovered && widget.hoverColorOverride != null
                  ? widget.hoverColorOverride
                  : (widget.backgroundColor ?? Colors.black.withValues(alpha: 0.0001)),
              border: widget.border,
              boxShadow: widget.enableShadow
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.5),
                        blurRadius: blurRadius,
                        offset: shadowOffset,
                      ),
                    ]
                  : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
