import 'dart:math' as math;

import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// Models & Reasoning Liquid Glass card with rounded-cap donut chart, legend, and reasoning bar.
class ModelsCard extends StatefulWidget {
  const ModelsCard({
    super.key,
    required this.view,
    required this.includeCache,
  });

  final StatsView view;
  final bool includeCache;

  @override
  State<ModelsCard> createState() => _ModelsCardState();
}

class _ModelsCardState extends State<ModelsCard> {
  int? _hoveredIdx;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final chartColors = palette.chartPalette;

    final total = widget.view.models.fold<int>(
      0,
      (acc, m) => acc + (widget.includeCache ? m.tokens : m.tokensNoCache),
    );
    final rows = widget.view.models
        .map((m) {
          final v = widget.includeCache ? m.tokens : m.tokensNoCache;
          final pct = total > 0 ? (v / total) * 100.0 : 0.0;
          return (model: m, val: v, pct: pct);
        })
        .toList()
      ..sort((a, b) => b.val.compareTo(a.val));

    final displayRows = rows.take(9).toList();
    final activeIdx =
        (_hoveredIdx != null && _hoveredIdx! < displayRows.length)
            ? _hoveredIdx!
            : 0;
    final active = displayRows.isNotEmpty ? displayRows[activeIdx] : null;

    return LiquidGlass(
      radius: LiquidSpace.cardRadius(mobile: mobile),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Models & Reasoning',
                style: LiquidType.style(
                  size: mobile ? 18 : 16,
                  weight: FontWeight.w700,
                  color: palette.label,
                ),
              ),
              Text(
                '${rows.length} models',
                style: LiquidType.style(
                  size: 12,
                  color: palette.secondaryLabel,
                  numeric: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (displayRows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'No model usage recorded yet',
                  style: LiquidType.style(
                    size: 13,
                    color: palette.secondaryLabel,
                  ),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 520;
                final donut = RepaintBoundary(
                  child: SizedBox(
                    width: 176,
                    height: 176,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(176, 176),
                          painter: _RoundedDonutPainter(
                            shares: displayRows.map((r) => r.pct).toList(),
                            colors: chartColors,
                            trackColor: palette.heatEmpty,
                            hoveredIdx: _hoveredIdx,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                active != null
                                    ? '${active.pct.toStringAsFixed(1)}%'
                                    : '--',
                                style: LiquidType.style(
                                  size: 22,
                                  weight: FontWeight.w700,
                                  color: palette.label,
                                  numeric: true,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                active?.model.name ?? '',
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: LiquidType.style(
                                  size: 11,
                                  color: palette.secondaryLabel,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );

                final legend = Column(
                  children: [
                    for (var i = 0; i < displayRows.length; i++)
                      MouseRegion(
                        onEnter: (_) => setState(() => _hoveredIdx = i),
                        onExit: (_) => setState(() => _hoveredIdx = null),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: ShapeDecoration(
                            color: _hoveredIdx == i
                                ? (palette.isDark
                                    ? const Color(0x14FFFFFF)
                                    : const Color(0x0D000000))
                                : Colors.transparent,
                            shape: LiquidSpace.squircle(9),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 8.5,
                                height: 8.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: chartColors[i % chartColors.length],
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  displayRows[i].model.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: LiquidType.style(
                                    size: 12.5,
                                    weight: FontWeight.w500,
                                    color: palette.label,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 64,
                                child: Text(
                                  LiquidFormat.tokens(displayRows[i].val),
                                  textAlign: TextAlign.right,
                                  style: LiquidType.style(
                                    size: 12.5,
                                    weight: FontWeight.w600,
                                    color: palette.label,
                                    numeric: true,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 48,
                                child: Text(
                                  '${displayRows[i].pct.toStringAsFixed(1)}%',
                                  textAlign: TextAlign.right,
                                  style: LiquidType.style(
                                    size: 11.5,
                                    color: palette.secondaryLabel,
                                    numeric: true,
                                  ),
                                ),
                              ),
                              if (!narrow)
                                SizedBox(
                                  width: 68,
                                  child: Text(
                                    '≈${LiquidFormat.cost(displayRows[i].model.costUsd)}',
                                    textAlign: TextAlign.right,
                                    style: LiquidType.style(
                                      size: 11,
                                      color: palette.tertiaryLabel,
                                      numeric: true,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );

                if (narrow) {
                  return Column(
                    children: [
                      donut,
                      const SizedBox(height: 16),
                      legend,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    donut,
                    const SizedBox(width: 22),
                    Expanded(child: legend),
                  ],
                );
              },
            ),
          if (widget.view.efforts.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.only(top: 14),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: palette.separator, width: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Reasoning effort',
                          style: LiquidType.style(
                            size: 12,
                            color: palette.secondaryLabel,
                          ),
                        ),
                        Text(
                          'Most used: ${widget.view.efforts.first.name} · ${widget.view.efforts.first.pct.toStringAsFixed(1)}%',
                          style: LiquidType.style(
                            size: 12,
                            weight: FontWeight.w600,
                            color: palette.label,
                            numeric: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 8,
                      child: Row(
                        children: [
                          for (final e in widget.view.efforts)
                            if (e.pct > 0)
                              Expanded(
                                flex: (e.pct * 10).round().clamp(14, 1000),
                                child: Container(
                                  margin: const EdgeInsets.only(right: 2),
                                  color: _effortColor(e.name, palette),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      for (final e in widget.view.efforts)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _effortColor(e.name, palette),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${e.name} · ${e.pct.toStringAsFixed(1)}%',
                              style: LiquidType.style(
                                size: 11.5,
                                color: palette.secondaryLabel,
                                numeric: true,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Color _effortColor(String name, LiquidPalette p) {
    return switch (name) {
      'XHigh' => p.purple,
      'High' => p.blue,
      'Medium' => p.teal,
      'Low' => p.orange,
      'Max' => p.pink,
      _ => p.secondaryLabel,
    };
  }
}

class _RoundedDonutPainter extends CustomPainter {
  const _RoundedDonutPainter({
    required this.shares,
    required this.colors,
    required this.trackColor,
    this.hoveredIdx,
  });

  final List<double> shares;
  final List<Color> colors;
  final Color trackColor;
  final int? hoveredIdx;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 16;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 18,
    );

    var startAngle = -math.pi / 2;
    for (var i = 0; i < shares.length; i++) {
      final sweep = (shares[i] / 100.0) * math.pi * 2;
      if (sweep <= 0.02) {
        startAngle += sweep;
        continue;
      }
      final isHot = hoveredIdx == i;
      const gap = 0.06;
      final drawSweep = math.max(0.015, sweep - gap);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle + gap / 2,
        drawSweep,
        false,
        Paint()
          ..color = colors[i % colors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = isHot ? 22 : 18
          ..strokeCap = StrokeCap.round,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _RoundedDonutPainter old) =>
      old.shares != shares ||
      old.hoveredIdx != hoveredIdx ||
      old.trackColor != trackColor;
}
