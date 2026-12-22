import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import 'liquid_glass.dart';
import 'liquid_tokens.dart';

/// Apple Fitness Award-style circular glass medallion with radial gradient, white CupertinoIcon,
/// luminous rim highlight, and desaturated progress ring when locked.
class LiquidMedal extends StatelessWidget {
  const LiquidMedal({
    super.key,
    required this.badge,
    this.compact = false,
  });

  final BadgeStat badge;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final accent = accentFor(badge.id, palette);
    final unlocked = badge.unlocked;
    final medalSize = compact ? 54.0 : 62.0;

    return LiquidGlass(
      radius: compact ? 18 : 20,
      refraction: 0.45,
      chroma: 0.25,
      shadow: false,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 14,
        vertical: compact ? 14 : 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: medalSize + 8,
            height: medalSize + 8,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (!unlocked)
                  CustomPaint(
                    size: Size.square(medalSize + 8),
                    painter: _LockedProgressPainter(
                      progress: badge.progress.clamp(0.0, 1.0),
                      color: accent,
                      trackColor: palette.separator,
                    ),
                  ),
                Container(
                  width: medalSize,
                  height: medalSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: unlocked
                        ? RadialGradient(
                            center: const Alignment(-0.35, -0.4),
                            radius: 0.95,
                            colors: [
                              Color.lerp(accent, Colors.white, 0.32)!,
                              accent,
                              Color.lerp(accent, Colors.black, 0.28)!,
                            ],
                          )
                        : RadialGradient(
                            colors: [
                              palette.isDark
                                  ? const Color(0xFF2C2C34)
                                  : const Color(0xFFDCDCE2),
                              palette.isDark
                                  ? const Color(0xFF1C1C22)
                                  : const Color(0xFFC8C8D0),
                            ],
                          ),
                    border: Border.all(
                      color: unlocked
                          ? Colors.white.withValues(alpha: 0.55)
                          : palette.hairline,
                      width: 1.4,
                    ),
                    boxShadow: unlocked
                        ? [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.35),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    iconFor(badge.id),
                    size: compact ? 24 : 27,
                    color: unlocked
                        ? Colors.white
                        : palette.secondaryLabel.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            badge.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: LiquidType.style(
              size: compact ? 12 : 13,
              weight: FontWeight.w600,
              color: unlocked ? palette.label : palette.secondaryLabel,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            unlocked
                ? badge.desc
                : '${_fmtMetric(badge.id, badge.value)} / ${_fmtMetric(badge.id, badge.target)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: LiquidType.style(
              size: compact ? 10.5 : 11,
              color: palette.secondaryLabel,
              numeric: !unlocked,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  static Color accentFor(String id, LiquidPalette p) {
    if (id == 'b1' || id == 'bigday') return p.pink;
    if (id == 'marathon' || id == 'ultra') return p.purple;
    if (id == 'multitool' || id == 'cachemaster') return p.teal;
    if (id.startsWith('m')) return p.blue;
    if (id.startsWith('streak')) return p.orange;
    if (id == 'commander') return p.green;
    if (id == 'nightowl') return p.indigo;
    if (id == 'earlybird') return p.yellow;
    return p.blue;
  }

  static IconData iconFor(String id) {
    if (id == 'marathon' || id == 'ultra') return CupertinoIcons.timer_fill;
    if (id == 'multitool') return CupertinoIcons.square_stack_3d_up_fill;
    if (id.startsWith('m') || id == 'b1' || id == 'bigday') {
      return CupertinoIcons.bolt_fill;
    }
    if (id.startsWith('streak')) return CupertinoIcons.flame_fill;
    if (id == 'nightowl') return CupertinoIcons.moon_stars_fill;
    if (id == 'earlybird') return CupertinoIcons.sun_max_fill;
    if (id == 'commander') return CupertinoIcons.person_3_fill;
    if (id == 'polyglot') return CupertinoIcons.sparkles;
    return CupertinoIcons.layers_alt_fill;
  }

  static String _fmtMetric(String id, num v) {
    if (id == 'cachemaster') return '${(v * 100).round()}%';
    if (id == 'marathon' || id == 'ultra') {
      return LiquidFormat.duration(v.round());
    }
    if (id.startsWith('streak')) return '${v.round()}d';
    if (id == 'commander' || id == 'polyglot' || id == 'multitool') {
      return v.round().toString();
    }
    return LiquidFormat.tokens(v);
  }
}

class _LockedProgressPainter extends CustomPainter {
  const _LockedProgressPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 2;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = trackColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    if (progress > 0.01) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -math.pi / 2,
        progress * math.pi * 2,
        false,
        Paint()
          ..color = color.withValues(alpha: 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LockedProgressPainter old) =>
      old.progress != progress || old.color != color;
}
