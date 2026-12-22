import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'liquid_motion.dart';
import 'liquid_tokens.dart';

/// Apple iOS/macOS style toggle switch: 51x31 mobile / 38x22 desktop, systemGreen active track,
/// and a spring-driven white thumb that stretches 1.25x horizontally while pressed.
class LiquidSwitch extends StatefulWidget {
  const LiquidSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  @override
  State<LiquidSwitch> createState() => _LiquidSwitchState();
}

class _LiquidSwitchState extends State<LiquidSwitch>
    with TickerProviderStateMixin {
  late final AnimationController _posCtrl;
  late final AnimationController _stretchCtrl;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
    );
    _stretchCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void didUpdateWidget(covariant LiquidSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final target = widget.value ? 1.0 : 0.0;
      if (!LiquidMotion.shouldAnimate(context)) {
        _posCtrl.value = target;
      } else {
        _posCtrl.animateWith(
          SpringSimulation(LiquidSpring.snappy, _posCtrl.value, target, 0.0),
        );
      }
    }
  }

  void _setPressed(bool p) {
    if (_pressed == p) return;
    _pressed = p;
    final target = p ? 1.0 : 0.0;
    if (!LiquidMotion.shouldAnimate(context)) {
      _stretchCtrl.value = target;
    } else {
      _stretchCtrl.animateWith(
        SpringSimulation(
          p ? LiquidSpring.snappy : LiquidSpring.bouncy,
          _stretchCtrl.value,
          target,
          0.0,
        ),
      );
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _stretchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final w = mobile ? 51.0 : 38.0;
    final h = mobile ? 31.0 : 22.0;
    const pad = 2.0;
    final baseKnob = h - pad * 2;
    final activeCol = widget.activeColor ?? palette.green;
    final offCol = palette.isDark
        ? const Color(0x52787880)
        : const Color(0x29787880);
    final enabled = widget.onChanged != null;

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => _setPressed(true) : null,
          onTapUp: enabled
              ? (_) {
                  _setPressed(false);
                  if (!kIsWeb && Platform.isAndroid) {
                    HapticFeedback.selectionClick();
                  }
                  widget.onChanged!(!widget.value);
                }
              : null,
          onTapCancel: enabled ? () => _setPressed(false) : null,
          child: _maybeDim(
            enabled: enabled,
            child: AnimatedBuilder(
              animation: Listenable.merge([_posCtrl, _stretchCtrl]),
              builder: (_, _) {
                final t = _posCtrl.value.clamp(0.0, 1.0);
                final s = _stretchCtrl.value.clamp(0.0, 1.0);
                final knobW = baseKnob * (1.0 + 0.25 * s);
                final travel = w - pad * 2 - knobW;
                final left = pad + travel * t;
                final trackColor = Color.lerp(offCol, activeCol, t)!;

                return Container(
                  width: w,
                  height: h,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: trackColor,
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        left: left,
                        top: pad,
                        width: knobW,
                        height: baseKnob,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: Colors.white,
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 4,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _maybeDim({required bool enabled, required Widget child}) =>
      enabled ? child : Opacity(opacity: 0.45, child: child);
}
