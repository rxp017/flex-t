import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

/// SwiftUI-parameterized spring presets and compositor-friendly motion primitives.
abstract final class LiquidSpring {
  static SpringDescription fromSwiftUI(
    double response,
    double dampingFraction,
  ) {
    final w = (2 * math.pi) / response;
    return SpringDescription(
      mass: 1.0,
      stiffness: w * w,
      damping: (4 * math.pi * dampingFraction) / response,
    );
  }

  static final SpringDescription snappy = fromSwiftUI(0.30, 0.86);
  static final SpringDescription smooth = fromSwiftUI(0.45, 1.0);
  static final SpringDescription bouncy = fromSwiftUI(0.50, 0.68);
  static final SpringDescription gentle = fromSwiftUI(0.70, 0.90);
}

/// Global motion flags (ambient animations are disabled in golden/widget tests).
abstract final class LiquidMotion {
  static bool ambientEnabled = true;

  static bool shouldAnimate(BuildContext context) {
    if (!ambientEnabled) return false;
    final mq = MediaQuery.maybeOf(context);
    if (mq != null && mq.disableAnimations) return false;
    return true;
  }
}

/// Staggered first-appearance entrance (fade + 14px slide-up driven by `LiquidSpring.smooth`).
/// Uses compositor-friendly `FadeTransition` + `SlideTransition` (never `Opacity` widgets).
class LiquidEntrance extends StatefulWidget {
  const LiquidEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.offsetY = 14.0,
  });

  final Widget child;
  final int index;
  final double offsetY;

  @override
  State<LiquidEntrance> createState() => _LiquidEntranceState();
}

class _LiquidEntranceState extends State<LiquidEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
      value: LiquidMotion.ambientEnabled ? 0.0 : 1.0,
    );
    _opacity = _ctrl;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    if (!LiquidMotion.shouldAnimate(context)) {
      _ctrl.value = 1.0;
      return;
    }

    final delayMs = (widget.index * 35).clamp(0, 350);
    if (delayMs == 0) {
      _runSpring();
    } else {
      _delayTimer = Timer(Duration(milliseconds: delayMs), _runSpring);
    }
  }

  void _runSpring() {
    if (!mounted) return;
    _ctrl.animateWith(SpringSimulation(LiquidSpring.smooth, 0.0, 1.0, 0.0));
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!LiquidMotion.ambientEnabled) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _opacity,
      child: AnimatedBuilder(
        animation: _ctrl,
        child: widget.child,
        builder: (context, child) {
          final t = _ctrl.value.clamp(0.0, 1.0);
          return Transform.translate(
            offset: Offset(0, (1.0 - t) * widget.offsetY),
            child: child,
          );
        },
      ),
    );
  }
}

/// Compositor-friendly cross-fade + subtle scale (0.985 -> 1.0) switcher for pages and tabs.
class LiquidPageSwitcher extends StatefulWidget {
  const LiquidPageSwitcher({
    super.key,
    required this.childKey,
    required this.child,
  });

  final Key childKey;
  final Widget child;

  @override
  State<LiquidPageSwitcher> createState() => _LiquidPageSwitcherState();
}

class _LiquidPageSwitcherState extends State<LiquidPageSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 1.0,
    );
    _opacity = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
    _scale = Tween<double>(begin: 0.985, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic),
    );
  }

  @override
  void didUpdateWidget(covariant LiquidPageSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.childKey != widget.childKey) {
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
    if (!LiquidMotion.ambientEnabled) return widget.child;
    return FadeTransition(
      opacity: _opacity,
      child: ScaleTransition(
        scale: _scale,
        child: widget.child,
      ),
    );
  }
}
