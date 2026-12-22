import 'dart:math' as math;

import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// Live burn monitor glass card: today odometer, 5m pace, active chat status, and 60m rounded sparkline.
class LivePanel extends StatelessWidget {
  const LivePanel({
    super.key,
    required this.view,
    required this.includeCache,
    required this.privateMode,
    this.lastDelta = 0,
    this.deltaSeq = 0,
  });

  final StatsView view;
  final bool includeCache;
  final bool privateMode;
  final int lastDelta;
  final int deltaSeq;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final live = view.live;
    final todayVal = includeCache ? live.todayTokens : live.todayTokensNoCache;
    final sourceColor = live.activeSource.isNotEmpty
        ? palette.forSource(live.activeSource)
        : palette.blue;

    return LiquidGlass(
      radius: LiquidSpace.cardRadius(mobile: mobile),
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 460;
          final stacked = constraints.maxWidth < 620;

          final todayCol = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "TODAY'S TOKENS",
                style: LiquidType.style(
                  size: 10.5,
                  weight: FontWeight.w600,
                  color: palette.secondaryLabel,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Tooltip(
                    message: '${LiquidFormat.exact(todayVal)} exact tokens today',
                    child: OdometerText(
                      text: LiquidFormat.tokens(todayVal),
                      style: LiquidType.style(
                        size: compact ? 30 : 34,
                        weight: FontWeight.w700,
                        color: palette.label,
                        numeric: true,
                      ),
                    ),
                  ),
                  if (lastDelta > 0 && deltaSeq > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: palette.green.withValues(alpha: 0.18),
                      ),
                      child: Text(
                        '+${LiquidFormat.tokens(lastDelta)}',
                        style: LiquidType.style(
                          size: 11.5,
                          weight: FontWeight.w700,
                          color: palette.green,
                          numeric: true,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );

          final paceCol = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'LIVE PACE (5M AVG)',
                style: LiquidType.style(
                  size: 10.5,
                  weight: FontWeight.w600,
                  color: palette.secondaryLabel,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '${LiquidFormat.tokens(live.tokensPerMin)} / min',
                style: LiquidType.style(
                  size: compact ? 20 : 22,
                  weight: FontWeight.w700,
                  color: palette.teal,
                  numeric: true,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${LiquidFormat.tokens(live.tokensLast60s)} in last 60s',
                style: LiquidType.style(
                  size: 11.5,
                  color: palette.secondaryLabel,
                  numeric: true,
                ),
              ),
            ],
          );

          final metrics = compact
              ? Wrap(spacing: 24, runSpacing: 14, children: [todayCol, paceCol])
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    todayCol,
                    const SizedBox(width: 28),
                    paceCol,
                  ],
                );

          final statusWidget = _ActiveStatusLine(
            live: live,
            generatedAt: view.generatedAt,
            privateMode: privateMode,
          );

          final spark = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (compact) ...[
                Text(
                  'LAST 60 MINUTES',
                  style: LiquidType.style(
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: palette.secondaryLabel,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 4),
                statusWidget,
              ] else
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'LAST 60 MINUTES',
                      style: LiquidType.style(
                        size: 10.5,
                        weight: FontWeight.w600,
                        color: palette.secondaryLabel,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(child: statusWidget),
                  ],
                ),
              const SizedBox(height: 12),
              SizedBox(
                height: 58,
                width: double.infinity,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SparklinePainter(
                      buckets: live.minuteBuckets,
                      baseAccent: sourceColor,
                      hotAccent: palette.teal,
                      emptyColor: palette.heatEmpty,
                    ),
                  ),
                ),
              ),
            ],
          );

          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                metrics,
                const SizedBox(height: 18),
                spark,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              metrics,
              const SizedBox(width: 28),
              Expanded(child: spark),
            ],
          );
        },
      ),
    );
  }
}

class _ActiveStatusLine extends StatelessWidget {
  const _ActiveStatusLine({
    required this.live,
    required this.generatedAt,
    required this.privateMode,
  });

  final LiveStat live;
  final double generatedAt;
  final bool privateMode;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    if (live.active && live.activeChatTitle.isNotEmpty) {
      final srcName = LiquidPalette.nameForSource(live.activeSource);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: palette.green,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$srcName · ',
            style: LiquidType.style(
              size: 12,
              color: palette.secondaryLabel,
            ),
          ),
          Flexible(
            child: SensitiveBlur(
              blur: privateMode,
              child: Text(
                live.activeChatTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LiquidType.style(
                  size: 12,
                  weight: FontWeight.w600,
                  color: palette.label,
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (live.lastEventTs != null) {
      final ago = LiquidFormat.relativeSeconds(generatedAt - live.lastEventTs!);
      return Text(
        'Idle · last step $ago${live.activeModel.isNotEmpty ? ' · ${live.activeModel}' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: LiquidType.style(size: 12, color: palette.secondaryLabel),
      );
    }

    return Text(
      'Waiting for activity',
      style: LiquidType.style(size: 12, color: palette.secondaryLabel),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({
    required this.buckets,
    required this.baseAccent,
    required this.hotAccent,
    required this.emptyColor,
  });

  final List<int> buckets;
  final Color baseAccent;
  final Color hotAccent;
  final Color emptyColor;

  @override
  void paint(Canvas canvas, Size size) {
    final count = buckets.isEmpty ? 60 : buckets.length;
    final maxV = buckets.fold<int>(1, (a, b) => math.max(a, b));
    final slotW = size.width / count;
    final barW = math.max(2.2, slotW - 2.4);

    for (var i = 0; i < count; i++) {
      final v = i < buckets.length ? buckets[i] : 0;
      final h = v > 0
          ? math.max(5.0, (v / maxV) * (size.height - 4))
          : 3.0;
      final x = i * slotW + (slotW - barW) / 2;
      final y = size.height - h;
      final color = v > 0
          ? (i >= count - 6
              ? hotAccent
              : baseAccent.withValues(alpha: 0.80))
          : emptyColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, barW, h),
          Radius.circular(barW / 2),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) =>
      old.buckets != buckets || old.baseAccent != baseAccent;
}
