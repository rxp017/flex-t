import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// 7x24 "When You Code" local weekday x hour intensity matrix on Liquid Glass.
class HourMatrixCard extends StatefulWidget {
  const HourMatrixCard({super.key, required this.view});

  final StatsView view;

  @override
  State<HourMatrixCard> createState() => _HourMatrixCardState();
}

class _HourMatrixCardState extends State<HourMatrixCard> {
  static const _wdShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _wdFull = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  (int, int)? _hovered;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;

    final matrix = widget.view.hourMatrix;
    final flat = <int>[];
    for (final row in matrix) {
      for (final v in row) {
        if (v > 0) flat.add(v);
      }
    }
    final thresholds = LiquidFormat.percentileThresholds(flat);
    final bHr = widget.view.insights.busiestHour.toString().padLeft(2, '0');

    return LiquidGlass(
      radius: LiquidSpace.cardRadius(mobile: mobile),
      padding: const EdgeInsets.all(20),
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
                  'When You Code',
                  style: LiquidType.style(
                    size: mobile ? 18 : 16,
                    weight: FontWeight.w700,
                    color: palette.label,
                  ),
                ),
                Text(
                  'Busiest: ${widget.view.insights.busiestWeekday} · $bHr:00',
                  style: LiquidType.style(
                    size: 12,
                    weight: FontWeight.w600,
                    color: palette.blue,
                    numeric: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 460;
              final labelW = compact ? 30.0 : 36.0;
              final gap = compact ? 2.5 : 4.0;
              final availW = (constraints.maxWidth - labelW).clamp(180.0, 1200.0);
              final cellW = (availW - gap * 23) / 24;
              final cellH = (cellW * 0.72).clamp(14.0, 22.0);
              final gridH = 7 * cellH + 6 * gap;

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(left: labelW, bottom: 6),
                        child: SizedBox(
                          height: 14,
                          width: availW,
                          child: Stack(
                            children: [
                              for (var h = 0; h < 24; h += 3)
                                Positioned(
                                  left: h * (cellW + gap),
                                  child: Text(
                                    h.toString().padLeft(2, '0'),
                                    style: LiquidType.style(
                                      size: 10.5,
                                      color: palette.secondaryLabel,
                                      numeric: true,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: labelW,
                            height: gridH,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (var w = 0; w < 7; w++)
                                  SizedBox(
                                    height: cellH,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        _wdShort[w],
                                        style: LiquidType.style(
                                          size: 11,
                                          color: palette.secondaryLabel,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          MouseRegion(
                            onExit: (_) => setState(() => _hovered = null),
                            onHover: (ev) {
                              final h =
                                  (ev.localPosition.dx / (cellW + gap)).floor();
                              final w =
                                  (ev.localPosition.dy / (cellH + gap)).floor();
                              if (w >= 0 && w < 7 && h >= 0 && h < 24) {
                                setState(() => _hovered = (w, h));
                              } else if (_hovered != null) {
                                setState(() => _hovered = null);
                              }
                            },
                            child: RepaintBoundary(
                              child: SizedBox(
                                width: availW,
                                height: gridH,
                                child: CustomPaint(
                                  painter: _HourMatrixPainter(
                                    matrix: matrix,
                                    thresholds: thresholds,
                                    palette: palette,
                                    cellW: cellW,
                                    cellH: cellH,
                                    gap: gap,
                                    hovered: _hovered,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 18,
                        child: _hovered != null
                            ? Text(
                                '${_wdFull[_hovered!.$1]} · ${_hovered!.$2.toString().padLeft(2, '0')}:00–${((_hovered!.$2 + 1) % 24).toString().padLeft(2, '0')}:00 · ${LiquidFormat.tokens(matrix[_hovered!.$1][_hovered!.$2])} tokens',
                                style: LiquidType.style(
                                  size: 12,
                                  weight: FontWeight.w600,
                                  color: palette.label,
                                  numeric: true,
                                ),
                              )
                            : Text(
                                'Hover any cell to inspect hourly token pace',
                                style: LiquidType.style(
                                  size: 11.5,
                                  color: palette.secondaryLabel,
                                ),
                              ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HourMatrixPainter extends CustomPainter {
  const _HourMatrixPainter({
    required this.matrix,
    required this.thresholds,
    required this.palette,
    required this.cellW,
    required this.cellH,
    required this.gap,
    this.hovered,
  });

  final List<List<int>> matrix;
  final List<double> thresholds;
  final LiquidPalette palette;
  final double cellW;
  final double cellH;
  final double gap;
  final (int, int)? hovered;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular((cellH * 0.28).clamp(3.0, 5.0));
    for (var w = 0; w < 7; w++) {
      for (var h = 0; h < 24; h++) {
        final v = (w < matrix.length && h < matrix[w].length) ? matrix[w][h] : 0;
        final rect = Rect.fromLTWH(
          h * (cellW + gap),
          w * (cellH + gap),
          cellW,
          cellH,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, r),
          Paint()..color = LiquidFormat.heatColor(v, thresholds, palette),
        );
        if (hovered != null && hovered!.$1 == w && hovered!.$2 == h) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect.inflate(0.6), r),
            Paint()
              ..color = palette.label.withValues(alpha: 0.9)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HourMatrixPainter old) =>
      old.matrix != matrix ||
      old.hovered != hovered ||
      old.palette.brightness != palette.brightness ||
      old.cellW != cellW;
}
