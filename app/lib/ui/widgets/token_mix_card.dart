import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// Token Mix & Cost Liquid Glass card with stacked capsule bar, inset colored-dot list,
/// and prompt cache efficiency footer.
class TokenMixCard extends StatelessWidget {
  const TokenMixCard({super.key, required this.view});

  final StatsView view;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final t = view.totals;
    final denom =
        (t.input + t.cacheRead + t.cacheWrite + t.output).clamp(1, 1 << 62);
    final pIn = (t.input / denom) * 100;
    final pCr = (t.cacheRead / denom) * 100;
    final pCw = (t.cacheWrite / denom) * 100;
    final pOut = (t.output / denom) * 100;
    final hitPct = (view.insights.cacheHitRate * 100).toStringAsFixed(1);

    final rows = <(String, String, String, String, Color)>[
      (
        'Input (fresh)',
        LiquidFormat.tokens(t.input),
        '${pIn.toStringAsFixed(1)}%',
        '${LiquidFormat.exact(t.input)} tokens',
        palette.blue,
      ),
      (
        'Cache read',
        LiquidFormat.tokens(t.cacheRead),
        '${pCr.toStringAsFixed(1)}%',
        '${LiquidFormat.exact(t.cacheRead)} tokens',
        palette.teal,
      ),
      if (t.cacheWrite > 0)
        (
          'Cache write',
          LiquidFormat.tokens(t.cacheWrite),
          '${pCw.toStringAsFixed(1)}%',
          '${LiquidFormat.exact(t.cacheWrite)} tokens',
          palette.orange,
        ),
      (
        'Output',
        LiquidFormat.tokens(t.output),
        '${pOut.toStringAsFixed(1)}%',
        t.thinking > 0
            ? 'Includes ${LiquidFormat.tokens(t.thinking)} thinking'
            : '${LiquidFormat.exact(t.output)} tokens',
        palette.purple,
      ),
    ];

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
                  'Token Mix',
                  style: LiquidType.style(
                    size: mobile ? 18 : 16,
                    weight: FontWeight.w700,
                    color: palette.label,
                  ),
                ),
                Text(
                  '≈ ${LiquidFormat.cost(t.costUsd)} API est.',
                  style: LiquidType.style(
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: palette.teal,
                    numeric: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Stacked capsule bar
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  if (t.input > 0)
                    Expanded(
                      flex: (pIn * 10).round().clamp(16, 1000),
                      child: Container(
                        margin: const EdgeInsets.only(right: 2),
                        color: palette.blue,
                      ),
                    ),
                  if (t.cacheRead > 0)
                    Expanded(
                      flex: (pCr * 10).round().clamp(16, 1000),
                      child: Container(
                        margin: const EdgeInsets.only(right: 2),
                        color: palette.teal,
                      ),
                    ),
                  if (t.cacheWrite > 0)
                    Expanded(
                      flex: (pCw * 10).round().clamp(16, 1000),
                      child: Container(
                        margin: const EdgeInsets.only(right: 2),
                        color: palette.orange,
                      ),
                    ),
                  if (t.output > 0)
                    Expanded(
                      flex: (pOut * 10).round().clamp(16, 1000),
                      child: Container(color: palette.purple),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Inset rows with hairline separators
          DecoratedBox(
            decoration: ShapeDecoration(
              color: palette.isDark
                  ? const Color(0x28000000)
                  : const Color(0x0A000000),
              shape: LiquidSpace.squircle(14),
            ),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: rows[i].$5,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rows[i].$1,
                                style: LiquidType.style(
                                  size: 13,
                                  weight: FontWeight.w600,
                                  color: palette.label,
                                ),
                              ),
                              Text(
                                rows[i].$4,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: LiquidType.style(
                                  size: 11,
                                  color: palette.secondaryLabel,
                                  numeric: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              rows[i].$2,
                              style: LiquidType.style(
                                size: 15,
                                weight: FontWeight.w700,
                                color: palette.label,
                                numeric: true,
                              ),
                            ),
                            Text(
                              rows[i].$3,
                              style: LiquidType.style(
                                size: 11,
                                weight: FontWeight.w600,
                                color: rows[i].$5,
                                numeric: true,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (i < rows.length - 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 35),
                      child: Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: palette.separator,
                      ),
                    ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: ShapeDecoration(
              color: palette.teal.withValues(alpha: palette.isDark ? 0.14 : 0.12),
              shape: LiquidSpace.squircle(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CACHE EFFICIENCY',
                      style: LiquidType.style(
                        size: 10,
                        weight: FontWeight.w700,
                        color: palette.teal,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${LiquidFormat.exact(t.calls)} model calls',
                      style: LiquidType.style(
                        size: 12,
                        color: palette.secondaryLabel,
                        numeric: true,
                      ),
                    ),
                  ],
                ),
                Text(
                  '$hitPct%',
                  style: LiquidType.style(
                    size: 24,
                    weight: FontWeight.w700,
                    color: palette.teal,
                    numeric: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
