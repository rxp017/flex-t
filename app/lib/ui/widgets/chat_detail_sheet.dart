import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// Liquid Glass modal sheet body showing per-chat timeline, step sparkline, and model split.
class ChatDetailSheet extends StatelessWidget {
  const ChatDetailSheet({
    super.key,
    required this.detail,
    required this.includeCache,
    required this.privateMode,
    required this.onClose,
  });

  final ChatDetail detail;
  final bool includeCache;
  final bool privateMode;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final c = detail.chat;
    final srcColor = palette.forSource(c.source);
    final totalTok = detail.events.fold<int>(
      0,
      (acc, e) => acc + (includeCache ? e.tokens : e.tokensNoCache),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 16, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: srcColor.withValues(alpha: 0.18),
                          ),
                          child: Text(
                            LiquidPalette.nameForSource(c.source),
                            style: LiquidType.style(
                              size: 11,
                              weight: FontWeight.w700,
                              color: srcColor,
                            ),
                          ),
                        ),
                        if (c.isIde) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: palette.teal.withValues(alpha: 0.18),
                            ),
                            child: Text(
                              'IDE',
                              style: LiquidType.style(
                                size: 10,
                                weight: FontWeight.w700,
                                color: palette.teal,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    SensitiveBlur(
                      blur: privateMode,
                      child: Text(
                        c.title,
                        style: LiquidType.style(
                          size: 18,
                          weight: FontWeight.w700,
                          color: palette.label,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (c.workspace.isNotEmpty) ...[
                          SensitiveBlur(
                            blur: privateMode,
                            child: Text(
                              c.workspace,
                              style: LiquidType.style(
                                size: 12,
                                color: palette.secondaryLabel,
                              ),
                            ),
                          ),
                          Text(
                            '·',
                            style: LiquidType.style(
                              size: 12,
                              color: palette.tertiaryLabel,
                            ),
                          ),
                        ],
                        Text(
                          LiquidFormat.dateFromEpoch(c.firstTs, withYear: true),
                          style: LiquidType.style(
                            size: 12,
                            color: palette.secondaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              LiquidIconButton(
                icon: CupertinoIcons.xmark,
                tooltip: 'Close',
                onPressed: onClose,
              ),
            ],
          ),
        ),
        Divider(height: 0.5, thickness: 0.5, color: palette.separator),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _MiniStat(
                        label: 'Total tokens',
                        value: LiquidFormat.tokens(totalTok),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MiniStat(
                        label: 'Model calls',
                        value: LiquidFormat.exact(detail.events.length),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _MiniStat(
                        label: 'Active time',
                        value: LiquidFormat.duration(c.durationSec),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MiniStat(
                        label: 'API estimate',
                        value: '≈ ${LiquidFormat.cost(c.costUsd)}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  'TOKEN PROGRESSION ACROSS STEPS',
                  style: LiquidType.style(
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: palette.secondaryLabel,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  height: 112,
                  padding: const EdgeInsets.all(12),
                  decoration: ShapeDecoration(
                    color: palette.isDark
                        ? const Color(0x28000000)
                        : const Color(0x0A000000),
                    shape: LiquidSpace.squircle(14),
                  ),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _StepSparkPainter(
                        values: detail.events
                            .map((e) => includeCache ? e.tokens : e.tokensNoCache)
                            .toList(),
                        color: srcColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  'MODEL SPLIT',
                  style: LiquidType.style(
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: palette.secondaryLabel,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < detail.models.length; i++) ...[
                  _ChatModelBar(
                    model: detail.models[i],
                    totalTok: totalTok,
                    includeCache: includeCache,
                    color: palette
                        .chartPalette[i % palette.chartPalette.length],
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: ShapeDecoration(
        color: palette.isDark
            ? const Color(0x28000000)
            : const Color(0x0A000000),
        shape: LiquidSpace.squircle(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: LiquidType.style(
              size: 18,
              weight: FontWeight.w700,
              color: palette.label,
              numeric: true,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: LiquidType.style(size: 11.5, color: palette.secondaryLabel),
          ),
        ],
      ),
    );
  }
}

class _ChatModelBar extends StatelessWidget {
  const _ChatModelBar({
    required this.model,
    required this.totalTok,
    required this.includeCache,
    required this.color,
  });

  final ModelStat model;
  final int totalTok;
  final bool includeCache;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final v = includeCache ? model.tokens : model.tokensNoCache;
    final pct = totalTok > 0 ? (v / totalTok) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                model.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LiquidType.style(
                  size: 13,
                  weight: FontWeight.w600,
                  color: palette.label,
                ),
              ),
            ),
            Text(
              '${LiquidFormat.tokens(v)} · ${(pct * 100).toStringAsFixed(1)}%',
              style: LiquidType.style(
                size: 12,
                color: palette.secondaryLabel,
                numeric: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 7,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: palette.heatEmpty),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: pct.clamp(0.02, 1.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StepSparkPainter extends CustomPainter {
  const _StepSparkPainter({required this.values, required this.color});

  final List<int> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final numBars = math.min(48, values.length);
    final buckets = List<int>.filled(numBars, 0);
    for (var i = 0; i < values.length; i++) {
      final b = ((i / values.length) * numBars).floor().clamp(0, numBars - 1);
      buckets[b] += values[i];
    }
    final maxV = buckets.fold<int>(1, math.max);
    final slotW = size.width / numBars;
    final barW = math.max(2.5, slotW - 2.0);
    final paint = Paint()..color = color;
    for (var i = 0; i < numBars; i++) {
      final h = math.max(3.5, (buckets[i] / maxV) * (size.height - 4));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * slotW + (slotW - barW) / 2,
            size.height - h,
            barW,
            h,
          ),
          Radius.circular(barW / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StepSparkPainter old) =>
      old.values != values || old.color != color;
}
