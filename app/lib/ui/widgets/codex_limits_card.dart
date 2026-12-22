import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// Codex usage limits glass card displaying 5h & 7d windows as Apple Fitness `LiquidRing` gauges.
class CodexLimitsCard extends StatelessWidget {
  const CodexLimitsCard({
    super.key,
    required this.codexLimits,
    required this.referenceNowSec,
  });

  final Map<String, dynamic> codexLimits;
  final double referenceNowSec;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final limits = codexLimits['limits'] is Map
        ? Map<String, dynamic>.from(codexLimits['limits'] as Map)
        : codexLimits;
    final primary = limits['primary'] is Map
        ? Map<String, dynamic>.from(limits['primary'] as Map)
        : null;
    final secondary = limits['secondary'] is Map
        ? Map<String, dynamic>.from(limits['secondary'] as Map)
        : null;
    if (primary == null && secondary == null) return const SizedBox.shrink();

    final plan = (limits['plan_type'] ?? 'codex').toString().toUpperCase();

    return LiquidGlass(
      radius: LiquidSpace.cardRadius(mobile: mobile),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.green,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Codex Limits',
                  style: LiquidType.style(
                    size: mobile ? 17 : 15,
                    weight: FontWeight.w600,
                    color: palette.label,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: palette.green.withValues(alpha: 0.16),
                ),
                child: Text(
                  plan,
                  style: LiquidType.style(
                    size: 10.5,
                    weight: FontWeight.w700,
                    color: palette.green,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (primary != null)
                Expanded(
                  child: _LimitRingTile(
                    title: '5h Window',
                    data: primary,
                    nowSec: referenceNowSec,
                  ),
                ),
              if (primary != null && secondary != null)
                const SizedBox(width: 12),
              if (secondary != null)
                Expanded(
                  child: _LimitRingTile(
                    title: '7d Window',
                    data: secondary,
                    nowSec: referenceNowSec,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LimitRingTile extends StatelessWidget {
  const _LimitRingTile({
    required this.title,
    required this.data,
    required this.nowSec,
  });

  final String title;
  final Map<String, dynamic> data;
  final double nowSec;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final pct =
        ((data['used_percent'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 100.0);
    final winMin = (data['window_minutes'] as num?)?.toInt() ?? 0;
    final winLabel = winMin >= 1440
        ? '${(winMin / 1440).round()}d window'
        : winMin >= 60
            ? '${(winMin / 60).round()}h window'
            : title;
    final resetsAt = (data['resets_at'] as num?)?.toInt();
    final resetTxt = LiquidFormat.resetCountdown(resetsAt, nowSec);

    final ringColor = pct >= 85
        ? palette.red
        : pct >= 60
            ? palette.orange
            : palette.green;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LiquidRing(
          progress: pct / 100.0,
          color: ringColor,
          size: 86,
          strokeWidth: 9,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${pct.round()}%',
                style: LiquidType.style(
                  size: 18,
                  weight: FontWeight.w700,
                  color: palette.label,
                  numeric: true,
                ),
              ),
              Text(
                'used',
                style: LiquidType.style(
                  size: 10,
                  color: palette.secondaryLabel,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          winLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: LiquidType.style(
            size: 12,
            weight: FontWeight.w600,
            color: palette.label,
          ),
        ),
        if (resetTxt.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            resetTxt,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: LiquidType.style(
              size: 11,
              color: palette.secondaryLabel,
              numeric: true,
            ),
          ),
        ],
      ],
    );
  }
}
