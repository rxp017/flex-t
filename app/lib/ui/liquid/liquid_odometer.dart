import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'liquid_motion.dart';

/// Rolling per-character odometer counter driven by `LiquidSpring.snappy`.
class OdometerText extends StatelessWidget {
  const OdometerText({
    super.key,
    required this.text,
    required this.style,
  });

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (!LiquidMotion.ambientEnabled) {
      return Text(text, style: style);
    }
    final chars = text.split('');
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        for (var i = 0; i < chars.length; i++)
          _SpringDigitSlot(
            key: ValueKey('digit_$i'),
            char: chars[i],
            style: style,
          ),
      ],
    );
  }
}

class _SpringDigitSlot extends StatefulWidget {
  const _SpringDigitSlot({
    super.key,
    required this.char,
    required this.style,
  });

  final String char;
  final TextStyle style;

  @override
  State<_SpringDigitSlot> createState() => _SpringDigitSlotState();
}

class _SpringDigitSlotState extends State<_SpringDigitSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  String _prev = '';

  @override
  void initState() {
    super.initState();
    _prev = widget.char;
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant _SpringDigitSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.char != widget.char) {
      _prev = oldWidget.char;
      if (!LiquidMotion.shouldAnimate(context)) {
        _ctrl.value = 1.0;
      } else {
        _ctrl.value = 0.0;
        _ctrl.animateWith(
          SpringSimulation(LiquidSpring.snappy, 0.0, 1.0, 0.0),
        );
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, _) {
          final t = _ctrl.value.clamp(0.0, 1.0);
          if (t >= 0.999) {
            return Text(widget.char, style: widget.style);
          }
          return Stack(
            children: [
              Transform.translate(
                offset: Offset(0, -t * 14),
                child: Opacity(
                  opacity: (1.0 - t).clamp(0.0, 1.0),
                  child: Text(_prev, style: widget.style),
                ),
              ),
              Transform.translate(
                offset: Offset(0, (1.0 - t) * 14),
                child: Opacity(
                  opacity: t,
                  child: Text(widget.char, style: widget.style),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Blurs sensitive titles, workspaces, and account emails when Private mode is active.
class SensitiveBlur extends StatelessWidget {
  const SensitiveBlur({
    super.key,
    required this.blur,
    required this.child,
  });

  final bool blur;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!blur) return child;
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: 6.5, sigmaY: 6.5),
      child: child,
    );
  }
}
