import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'liquid_motion.dart';
import 'liquid_tokens.dart';

/// Apple Fitness-inspired activity ring with 18% track, gradient sweep arc, round caps,
/// overlapping lap end-cap shadow when progress > 1.0, and `LiquidSpring.gentle` intro.
class LiquidRing extends StatefulWidget {
  const LiquidRing({
    super.key,
    required this.progress,
    required this.color,
    this.endColor,
    this.size = 96,
    this.strokeWidth = 10,
    this.child,
  });

  final double progress;
  final Color color;
  final Color? endColor;
  final double size;
  final double strokeWidth;
  final Widget? child;

  @override
  State<LiquidRing> createState() => _LiquidRingState();
}

class _LiquidRingState extends State<LiquidRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    final target = widget.progress.clamp(0.0, 2.0);
    _ctrl = AnimationController.unbounded(
      vsync: this,
      value: LiquidMotion.ambientEnabled ? 0.0 : target,
    );
    if (LiquidMotion.ambientEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _ctrl.animateWith(
          SpringSimulation(LiquidSpring.gentle, 0.0, target, 0.0),
        );
      });
    }
  }

  @override
  void didUpdateWidget(covariant LiquidRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.progress - widget.progress).abs() > 0.002) {
      final target = widget.progress.clamp(0.0, 2.0);
      if (!LiquidMotion.shouldAnimate(context)) {
        _ctrl.value = target;
      } else {
        _ctrl.animateWith(
          SpringSimulation(LiquidSpring.gentle, _ctrl.value, target, 0.0),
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
    final secondary =
        widget.endColor ?? Color.lerp(widget.color, Colors.white, 0.25)!;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedBuilder(
              animation: _ctrl,
              builder: (_, _) => CustomPaint(
                size: Size.square(widget.size),
                painter: _RingPainter(
                  progress: _ctrl.value.clamp(0.0, 2.0),
                  startColor: widget.color,
                  endColor: secondary,
                  strokeWidth: widget.strokeWidth,
                ),
              ),
            ),
            if (widget.child != null) widget.child!,
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.startColor,
    required this.endColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color startColor;
  final Color endColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (radius <= 0) return;

    // 18% track
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = startColor.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    if (progress <= 0.001) return;

    final rect = Rect.fromCircle(center: center, radius: radius);
    const startAngle = -math.pi / 2;

    // First lap (up to 1.0)
    final lap1 = progress.clamp(0.0, 1.0);
    final sweep1 = lap1 * math.pi * 2;
    final gradPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.sweep(
        center,
        [startColor, endColor, startColor],
        const [0.0, 0.75, 1.0],
        TileMode.clamp,
        0,
        math.pi * 2,
      );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(startAngle);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawArc(rect, 0, sweep1, false, gradPaint);

    // Overlapping second lap with crisp end-cap shadow when progress > 1.0
    if (progress > 1.0) {
      final lap2 = (progress - 1.0).clamp(0.0, 1.0);
      final sweep2 = lap2 * math.pi * 2;
      final tipAngle = sweep2;
      final tipCenter = Offset(
        center.dx + math.cos(tipAngle) * radius,
        center.dy + math.sin(tipAngle) * radius,
      );
      canvas.drawCircle(
        tipCenter,
        strokeWidth * 0.56,
        Paint()..color = Colors.black.withValues(alpha: 0.28),
      );
      canvas.drawArc(rect, 0, sweep2, false, gradPaint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.progress != progress ||
      old.startColor != startColor ||
      old.strokeWidth != strokeWidth;
}

/// 3-ring Apple Fitness Activity Cluster for Flex T. Overview & Share cards:
/// - Outer pink: Today / 30-day average daily (capped at 2 laps)
/// - Middle green: Current streak / Longest streak
/// - Inner teal: Cache hit rate
class LiquidActivityCluster extends StatelessWidget {
  const LiquidActivityCluster({
    super.key,
    required this.dailyRatio,
    required this.streakRatio,
    required this.cacheHitRate,
    this.size = 150,
    this.showLegend = true,
    this.todayLabel,
    this.streakLabel,
    this.cacheLabel,
  });

  final double dailyRatio;
  final double streakRatio;
  final double cacheHitRate;
  final double size;
  final bool showLegend;
  final String? todayLabel;
  final String? streakLabel;
  final String? cacheLabel;

  @override
  Widget build(BuildContext context) {
    final p = LiquidPalette.of(context);
    final stroke = (size * 0.088).clamp(8.0, 15.0);
    final gap = stroke + 4.0;
    final midSize = size - gap * 2;
    final innerSize = midSize - gap * 2;

    final rings = SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          LiquidRing(
            progress: dailyRatio.clamp(0.0, 2.0),
            color: p.pink,
            endColor: const Color(0xFFFF6482),
            size: size,
            strokeWidth: stroke,
          ),
          LiquidRing(
            progress: streakRatio.clamp(0.0, 1.0),
            color: p.green,
            endColor: const Color(0xFF63E682),
            size: midSize,
            strokeWidth: stroke,
          ),
          LiquidRing(
            progress: cacheHitRate.clamp(0.0, 1.0),
            color: p.teal,
            endColor: p.blue,
            size: innerSize,
            strokeWidth: stroke,
          ),
        ],
      ),
    );

    if (!showLegend) return rings;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        rings,
        const SizedBox(width: 18),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _RingLegendRow(
              color: p.pink,
              label: 'Daily Goal',
              value: todayLabel ?? '${(dailyRatio * 100).round()}%',
            ),
            const SizedBox(height: 10),
            _RingLegendRow(
              color: p.green,
              label: 'Streak',
              value: streakLabel ?? '${(streakRatio * 100).round()}%',
            ),
            const SizedBox(height: 10),
            _RingLegendRow(
              color: p.teal,
              label: 'Cache Hit',
              value: cacheLabel ?? '${(cacheHitRate * 100).round()}%',
            ),
          ],
        ),
      ],
    );
  }
}

class _RingLegendRow extends StatelessWidget {
  const _RingLegendRow({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = LiquidPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: LiquidType.style(
                size: 11,
                weight: FontWeight.w500,
                color: p.secondaryLabel,
              ),
            ),
          ],
        ),
        const SizedBox(height: 1),
        Padding(
          padding: const EdgeInsets.only(left: 13),
          child: Text(
            value,
            style: LiquidType.style(
              size: 14,
              weight: FontWeight.w700,
              color: p.label,
              numeric: true,
            ),
          ),
        ),
      ],
    );
  }
}
