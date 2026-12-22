import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'liquid_motion.dart';

/// Innovative "Liquid T" Flex T. brand mark — Apple-style continuous squircle mesh tile
/// with a refractive glass "T" capsule emblem and 4-point token spark.
class FlexBrandMark extends StatefulWidget {
  const FlexBrandMark({
    super.key,
    this.size = 40,
    this.animate = false,
    this.tile = true,
  });

  final double size;
  final bool animate;
  final bool tile;

  @override
  State<FlexBrandMark> createState() => _FlexBrandMarkState();
}

class _FlexBrandMarkState extends State<FlexBrandMark>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant FlexBrandMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncController();
    }
  }

  void _syncController() {
    if (widget.animate && LiquidMotion.ambientEnabled) {
      _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2800),
      )..repeat();
    } else {
      _ctrl?.dispose();
      _ctrl = null;
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _ctrl;
    if (c == null) {
      return RepaintBoundary(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            painter: _LiquidTMarkPainter(
              tile: widget.tile,
              phase: 0.0,
              animated: false,
            ),
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: c,
          builder: (_, _) => CustomPaint(
            painter: _LiquidTMarkPainter(
              tile: widget.tile,
              phase: c.value,
              animated: true,
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidTMarkPainter extends CustomPainter {
  const _LiquidTMarkPainter({
    required this.tile,
    required this.phase,
    required this.animated,
  });

  final bool tile;
  final double phase;
  final bool animated;

  static void _paintMeshGradient(Canvas canvas, Rect rect) {
    canvas.drawRect(rect, Paint()..color = const Color(0xFF0B0B1A));

    void blob(Offset normCenter, double normRadius, Color color, double alpha) {
      final center = Offset(
        rect.left + rect.width * normCenter.dx,
        rect.top + rect.height * normCenter.dy,
      );
      final radius = rect.shortestSide * normRadius;
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.42),
            color.withValues(alpha: 0.0),
          ],
          const [0.0, 0.52, 1.0],
        );
      canvas.drawRect(rect, paint);
    }

    // Apple systemIndigo top-left
    blob(const Offset(0.25, 0.20), 0.75, const Color(0xFF5E5CE6), 0.96);
    // Apple systemPink bottom-right
    blob(const Offset(0.85, 0.85), 0.70, const Color(0xFFFF375F), 0.90);
    // Apple systemOrange bottom-left
    blob(const Offset(0.15, 0.95), 0.55, const Color(0xFFFF9F0A), 0.78);
    // Apple systemTeal top-right
    blob(const Offset(0.90, 0.10), 0.38, const Color(0xFF64D2FF), 0.76);
  }

  static Path _buildTPath(double s) {
    // Top bar: 62% width, 15% height, centered horizontally around y=0.295
    final barW = s * 0.62;
    final barH = s * 0.15;
    final barRect = Rect.fromLTWH(
      (s - barW) / 2,
      s * 0.22,
      barW,
      barH,
    );
    final barR = RRect.fromRectAndRadius(barRect, Radius.circular(barH / 2));

    // Stem: 15% width, smoothly emerging from top bar down to 80% height
    final stemW = s * 0.15;
    final stemTop = s * 0.27;
    final stemBottom = s * 0.80;
    final stemRect = Rect.fromLTWH(
      (s - stemW) / 2,
      stemTop,
      stemW,
      stemBottom - stemTop,
    );
    final stemR = RRect.fromRectAndRadius(stemRect, Radius.circular(stemW / 2));

    final pBar = Path()..addRRect(barR);
    final pStem = Path()..addRRect(stemR);
    return Path.combine(PathOperation.union, pBar, pStem);
  }

  static Path _buildSparkPath(Offset center, double outerR) {
    final innerR = outerR * 0.28;
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final angle = -math.pi / 2 + i * (math.pi / 4);
      final r = i.isEven ? outerR : innerR;
      final pt = Offset(
        center.dx + math.cos(angle) * r,
        center.dy + math.sin(angle) * r,
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final rect = Offset.zero & Size(s, s);

    if (tile) {
      final radius = s * 0.224;
      final superellipse = RSuperellipse.fromRectAndRadius(
        rect,
        Radius.circular(radius),
      );
      canvas.save();
      canvas.clipRSuperellipse(superellipse);
      _paintMeshGradient(canvas, rect);

      // Subtle glossy top sheen across tile
      final sheen = Paint()
        ..shader = ui.Gradient.linear(
          Offset(s * 0.15, 0),
          Offset(s * 0.65, s * 0.55),
          [
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0.0),
          ],
        );
      canvas.drawRect(rect, sheen);
    }

    final tPath = _buildTPath(s);
    final tBounds = tPath.getBounds();
    final tCenter = tBounds.center;

    // 1. Soft drop shadow beneath the glass T
    canvas.save();
    canvas.translate(0, s * 0.018);
    canvas.drawPath(
      tPath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.0, s * 0.03)),
    );
    canvas.restore();

    // 2. Magnified lens refraction copy of mesh gradient clipped to the T
    canvas.save();
    canvas.clipPath(tPath);
    if (tile) {
      canvas.save();
      canvas.translate(tCenter.dx, tCenter.dy);
      canvas.scale(1.12, 1.12);
      canvas.translate(-tCenter.dx, -tCenter.dy);
      _paintMeshGradient(canvas, rect);
      canvas.restore();
    } else {
      // Adaptive foreground mode: crisp translucent frosted glass gradient inside T
      canvas.drawRect(
        tBounds,
        Paint()
          ..shader = ui.Gradient.linear(
            tBounds.topLeft,
            tBounds.bottomRight,
            [
              Colors.white.withValues(alpha: 0.96),
              const Color(0xFFE5ECFF).withValues(alpha: 0.88),
            ],
          ),
      );
    }

    // 3. White 18% frosted fill over lens
    canvas.drawPath(
      tPath,
      Paint()..color = Colors.white.withValues(alpha: tile ? 0.22 : 0.18),
    );

    // 5. Specular highlight capsule along top edge of top bar
    final barW = s * 0.62;
    final barH = s * 0.15;
    final specRect = Rect.fromLTWH(
      (s - barW) / 2 + barH * 0.28,
      s * 0.22 + barH * 0.13,
      barW - barH * 0.56,
      barH * 0.28,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(specRect, Radius.circular(specRect.height / 2)),
      Paint()
        ..shader = ui.Gradient.linear(
          specRect.topCenter,
          specRect.bottomCenter,
          [
            Colors.white.withValues(alpha: 0.62),
            Colors.white.withValues(alpha: 0.04),
          ],
        ),
    );

    // Optional animated specular sweep across the T
    if (animated && phase < 0.48) {
      final sweepT = phase / 0.48;
      final sx = -s * 0.3 + sweepT * s * 1.6;
      final sweepPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(sx - s * 0.16, 0),
          Offset(sx + s * 0.16, s * 0.4),
          [
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: 0.48),
            Colors.white.withValues(alpha: 0.0),
          ],
          const [0.0, 0.5, 1.0],
        );
      canvas.drawRect(tBounds, sweepPaint);
    }
    canvas.restore();

    // 4. 1.5% gradient rim stroke (white 75% top-left -> 8% bottom-right)
    canvas.drawPath(
      tPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, s * 0.015)
        ..shader = ui.Gradient.linear(
          tBounds.topLeft,
          tBounds.bottomRight,
          [
            Colors.white.withValues(alpha: 0.80),
            Colors.white.withValues(alpha: 0.28),
            Colors.white.withValues(alpha: 0.10),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );

    // 6. 4-point token spark at top-right of the bar
    final twinkle = animated
        ? (0.78 + 0.22 * math.sin(phase * math.pi * 2))
        : 1.0;
    final sparkCenter = Offset(s * 0.77, s * 0.195);
    final sparkR = s * 0.072 * twinkle;
    final sparkPath = _buildSparkPath(sparkCenter, sparkR);

    // Soft glow behind spark
    canvas.drawCircle(
      sparkCenter,
      sparkR * 1.35,
      Paint()
        ..color = const Color(0xFF64D2FF).withValues(alpha: 0.55 * twinkle)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.0, s * 0.032)),
    );
    canvas.drawPath(
      sparkPath,
      Paint()..color = Colors.white.withValues(alpha: 0.96),
    );

    if (tile) {
      // Crisp subtle inner edge highlight on the squircle tile
      final innerSuper = RSuperellipse.fromRectAndRadius(
        rect.deflate(math.max(0.5, s * 0.008)),
        Radius.circular(s * 0.220),
      );
      canvas.drawRSuperellipse(
        innerSuper,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, s * 0.012)
          ..shader = ui.Gradient.linear(
            rect.topLeft,
            rect.bottomRight,
            [
              Colors.white.withValues(alpha: 0.34),
              Colors.white.withValues(alpha: 0.05),
            ],
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _LiquidTMarkPainter old) =>
      old.tile != tile || old.phase != phase || old.animated != animated;
}
