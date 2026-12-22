import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';

import '../liquid/liquid.dart';

enum HeatmapMode { daily, weekly, cumulative }

/// Apple Liquid Glass Token Activity heatmap with rounded cells, `LiquidSegmentedControl`
/// Daily / Weekly / Cumulative switcher, year chevrons, and floating glass hover bubble.
class ActivityHeatmap extends StatefulWidget {
  const ActivityHeatmap({
    super.key,
    required this.daily,
    required this.includeCache,
    this.referenceToday,
  });

  final List<DailyPoint> daily;
  final bool includeCache;
  final DateTime? referenceToday;

  @override
  State<ActivityHeatmap> createState() => _ActivityHeatmapState();
}

class _ActivityHeatmapState extends State<ActivityHeatmap> {
  HeatmapMode _mode = HeatmapMode.daily;
  int? _selectedYear;
  _HoveredCell? _hovered;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;

    final dailyMap = <String, int>{};
    final yearsSet = <int>{};
    for (final d in widget.daily) {
      final v = widget.includeCache ? d.tokens : d.tokensNoCache;
      dailyMap[d.date] = v;
      final y = int.tryParse(d.date.substring(0, 4));
      if (y != null) yearsSet.add(y);
    }
    final today = widget.referenceToday ?? DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    if (yearsSet.isEmpty) yearsSet.add(todayDate.year);
    final years = yearsSet.toList()..sort();

    final year = (_selectedYear != null && yearsSet.contains(_selectedYear))
        ? _selectedYear!
        : years.last;
    final yIdx = years.indexOf(year);

    final gridData = _buildYearGrid(
      year: year,
      todayDate: todayDate,
      dailyMap: dailyMap,
      mode: _mode,
    );

    return LiquidGlass(
      radius: LiquidSpace.cardRadius(mobile: mobile),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Activity',
                      style: LiquidType.style(
                        size: mobile ? 18 : 16,
                        weight: FontWeight.w700,
                        color: palette.label,
                      ),
                    ),
                    const SizedBox(width: 12),
                    LiquidGlass(
                      radius: 999,
                      tint: palette.isDark
                          ? const Color(0x5524242C)
                          : const Color(0x99E5E5EA),
                      refraction: 0.35,
                      chroma: 0.15,
                      shadow: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _YearArrow(
                            icon: CupertinoIcons.chevron_left,
                            enabled: yIdx > 0,
                            onTap: () =>
                                setState(() => _selectedYear = years[yIdx - 1]),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              '$year',
                              style: LiquidType.style(
                                size: 12,
                                weight: FontWeight.w600,
                                color: palette.label,
                                numeric: true,
                              ),
                            ),
                          ),
                          _YearArrow(
                            icon: CupertinoIcons.chevron_right,
                            enabled: yIdx < years.length - 1,
                            onTap: () =>
                                setState(() => _selectedYear = years[yIdx + 1]),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  width: 248,
                  child: LiquidSegmentedControl<HeatmapMode>(
                    compact: true,
                    selected: _mode,
                    onChanged: (m) => setState(() => _mode = m),
                    segments: const [
                      LiquidSegment(value: HeatmapMode.daily, label: 'Daily'),
                      LiquidSegment(value: HeatmapMode.weekly, label: 'Weekly'),
                      LiquidSegment(
                        value: HeatmapMode.cumulative,
                        label: 'Total',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Heatmap grid + floating glass hover bubble
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 480;
              final width = isNarrow
                  ? 640.0
                  : constraints.maxWidth.clamp(480.0, 1400.0);
              const gap = 3.5;
              final cellSize =
                  ((width - gap * (gridData.numCols - 1)) / gridData.numCols)
                      .clamp(8.0, 22.0);
              final gridW =
                  gridData.numCols * cellSize + (gridData.numCols - 1) * gap;
              final gridH = 7 * cellSize + 6 * gap;

              final gridContent = Stack(
                clipBehavior: Clip.none,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MouseRegion(
                        onExit: (_) => setState(() => _hovered = null),
                        onHover: (ev) {
                          final col =
                              (ev.localPosition.dx / (cellSize + gap)).floor();
                          final row =
                              (ev.localPosition.dy / (cellSize + gap)).floor();
                          if (col >= 0 &&
                              col < gridData.numCols &&
                              row >= 0 &&
                              row < 7) {
                            final idx = col * 7 + row;
                            if (idx >= 0 && idx < gridData.cells.length) {
                              final c = gridData.cells[idx];
                              if (c.inYear && !c.isFuture) {
                                final cx =
                                    col * (cellSize + gap) + cellSize / 2;
                                final cy = row * (cellSize + gap);
                                setState(() {
                                  _hovered = _HoveredCell(
                                    cell: c,
                                    anchor: Offset(cx, cy),
                                  );
                                });
                                return;
                              }
                            }
                          }
                          if (_hovered != null) setState(() => _hovered = null);
                        },
                        child: RepaintBoundary(
                          child: SizedBox(
                            width: gridW,
                            height: gridH,
                            child: CustomPaint(
                              painter: _HeatmapPainter(
                                grid: gridData,
                                palette: palette,
                                cellSize: cellSize,
                                gap: gap,
                                hoveredKey: _hovered?.cell.key,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: gridW,
                        height: 16,
                        child: Stack(
                          children: [
                            for (final entry in gridData.monthCols.entries)
                              Positioned(
                                left: entry.key * (cellSize + gap),
                                child: Text(
                                  entry.value,
                                  style: LiquidType.style(
                                    size: 11,
                                    color: palette.secondaryLabel,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_hovered != null)
                    Positioned(
                      left: (_hovered!.anchor.dx - 78).clamp(0.0, gridW - 165),
                      top: _hovered!.anchor.dy > 62
                          ? _hovered!.anchor.dy - 62
                          : _hovered!.anchor.dy + cellSize + 8,
                      child: IgnorePointer(
                        child: LiquidGlass(
                          radius: 12,
                          tint: palette.elevatedTint,
                          refraction: 0.55,
                          chroma: 0.3,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _hovered!.cell.tipTitle,
                                style: LiquidType.style(
                                  size: 11,
                                  color: palette.secondaryLabel,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '${LiquidFormat.tokens(_hovered!.cell.value)} tokens',
                                style: LiquidType.style(
                                  size: 13.5,
                                  weight: FontWeight.w700,
                                  color: palette.label,
                                  numeric: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );

              if (isNarrow) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: gridContent,
                );
              }
              return gridContent;
            },
          ),

          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: palette.separator, width: 0.5),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text(
                  '${LiquidFormat.tokens(gridData.yearTotal)} tokens in $year',
                  style: LiquidType.style(
                    size: 12,
                    color: palette.secondaryLabel,
                    numeric: true,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Less',
                      style: LiquidType.style(
                        size: 11,
                        color: palette.secondaryLabel,
                      ),
                    ),
                    const SizedBox(width: 6),
                    for (final c in [palette.heatEmpty, ...palette.heatLevels])
                      Container(
                        width: 11,
                        height: 11,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: c,
                          borderRadius: BorderRadius.circular(3.5),
                        ),
                      ),
                    const SizedBox(width: 6),
                    Text(
                      'More',
                      style: LiquidType.style(
                        size: 11,
                        color: palette.secondaryLabel,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _YearArrow extends StatelessWidget {
  const _YearArrow({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(
          icon,
          size: 13,
          color: enabled ? palette.label : palette.tertiaryLabel,
        ),
      ),
    );
  }
}

class _HeatCell {
  const _HeatCell({
    required this.col,
    required this.row,
    required this.key,
    required this.inYear,
    required this.isFuture,
    required this.value,
    required this.tipTitle,
  });

  final int col;
  final int row;
  final String key;
  final bool inYear;
  final bool isFuture;
  final int value;
  final String tipTitle;
}

class _HoveredCell {
  const _HoveredCell({required this.cell, required this.anchor});
  final _HeatCell cell;
  final Offset anchor;
}

class _YearGridData {
  const _YearGridData({
    required this.numCols,
    required this.cells,
    required this.thresholds,
    required this.monthCols,
    required this.yearTotal,
  });

  final int numCols;
  final List<_HeatCell> cells;
  final List<double> thresholds;
  final Map<int, String> monthCols;
  final int yearTotal;
}

_YearGridData _buildYearGrid({
  required int year,
  required DateTime todayDate,
  required Map<String, int> dailyMap,
  required HeatmapMode mode,
}) {
  final jan1 = DateTime(year, 1, 1);
  final dec31 = DateTime(year, 12, 31);
  final startSun = jan1.subtract(Duration(days: jan1.weekday % 7));
  final endOffset = 6 - (dec31.weekday % 7);
  final endSat = dec31.add(Duration(days: endOffset));
  final totalDays = endSat.difference(startSun).inDays + 1;
  final numCols = (totalDays / 7).ceil();

  final weekTotals = List<int>.filled(numCols, 0);
  final weekStarts = List<DateTime>.generate(
    numCols,
    (c) => startSun.add(Duration(days: c * 7)),
  );
  final rawCells = <({
    int col,
    int row,
    DateTime dt,
    String key,
    bool inYear,
    bool isFuture,
    int dayVal,
    int cumVal,
  })>[];

  var runningCum = 0;
  var yearTotal = 0;

  for (var col = 0; col < numCols; col++) {
    for (var row = 0; row < 7; row++) {
      final dt = startSun.add(Duration(days: col * 7 + row));
      final inYear = dt.year == year;
      final isFuture = dt.isAfter(todayDate);
      final key =
          '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      final dayVal = (inYear && !isFuture) ? (dailyMap[key] ?? 0) : 0;
      if (inYear && !isFuture) {
        weekTotals[col] += dayVal;
        runningCum += dayVal;
        yearTotal += dayVal;
      }
      rawCells.add((
        col: col,
        row: row,
        dt: dt,
        key: key,
        inYear: inYear,
        isFuture: isFuture,
        dayVal: dayVal,
        cumVal: (inYear && !isFuture) ? runningCum : 0,
      ));
    }
  }

  final activeVals = <int>[];
  final cells = <_HeatCell>[];
  for (final rc in rawCells) {
    final v = switch (mode) {
      HeatmapMode.daily => rc.dayVal,
      HeatmapMode.weekly => weekTotals[rc.col],
      HeatmapMode.cumulative => rc.cumVal,
    };
    if (rc.inYear && !rc.isFuture && v > 0) activeVals.add(v);
    String tipTitle;
    if (mode == HeatmapMode.weekly) {
      final ws = weekStarts[rc.col].isBefore(jan1) ? jan1 : weekStarts[rc.col];
      tipTitle = 'Week of ${LiquidFormat.months[ws.month - 1]} ${ws.day}';
    } else if (mode == HeatmapMode.cumulative) {
      tipTitle = 'Through ${LiquidFormat.months[rc.dt.month - 1]} ${rc.dt.day}';
    } else {
      tipTitle = '${LiquidFormat.months[rc.dt.month - 1]} ${rc.dt.day}';
    }
    cells.add(
      _HeatCell(
        col: rc.col,
        row: rc.row,
        key: rc.key,
        inYear: rc.inYear,
        isFuture: rc.isFuture,
        value: v,
        tipTitle: tipTitle,
      ),
    );
  }

  final monthCols = <int, String>{};
  for (var m = 1; m <= 12; m++) {
    final first = DateTime(year, m, 1);
    final col = first.difference(startSun).inDays ~/ 7;
    if (col >= 0 && col < numCols && !monthCols.containsKey(col)) {
      monthCols[col] = LiquidFormat.months[m - 1];
    }
  }

  return _YearGridData(
    numCols: numCols,
    cells: cells,
    thresholds: LiquidFormat.percentileThresholds(activeVals),
    monthCols: monthCols,
    yearTotal: yearTotal,
  );
}

class _HeatmapPainter extends CustomPainter {
  const _HeatmapPainter({
    required this.grid,
    required this.palette,
    required this.cellSize,
    required this.gap,
    this.hoveredKey,
  });

  final _YearGridData grid;
  final LiquidPalette palette;
  final double cellSize;
  final double gap;
  final String? hoveredKey;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular((cellSize * 0.34).clamp(3.0, 5.5));
    for (final c in grid.cells) {
      if (!c.inYear) continue;
      final x = c.col * (cellSize + gap);
      final y = c.row * (cellSize + gap);
      final rect = Rect.fromLTWH(x, y, cellSize, cellSize);
      final color = c.isFuture
          ? palette.heatFuture
          : LiquidFormat.heatColor(c.value, grid.thresholds, palette);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, r), Paint()..color = color);

      if (hoveredKey != null && c.key == hoveredKey) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.inflate(0.8), r),
          Paint()
            ..color = palette.label.withValues(alpha: 0.9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HeatmapPainter old) =>
      old.grid != grid ||
      old.palette.brightness != palette.brightness ||
      old.cellSize != cellSize ||
      old.hoveredKey != hoveredKey;
}
