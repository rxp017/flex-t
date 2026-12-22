import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';

import '../liquid/liquid.dart';

/// Apple Settings-style inset-grouped Insights list + Fitness Awards medallion grid.
class InsightsAndBadgesSection extends StatelessWidget {
  const InsightsAndBadgesSection({
    super.key,
    required this.view,
    required this.privateMode,
    this.showInsights = true,
    this.showAwards = true,
    this.showAwardsHeader = true,
  });

  final StatsView view;
  final bool privateMode;
  final bool showInsights;
  final bool showAwards;
  final bool showAwardsHeader;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final ins = view.insights;
    final hr = ins.busiestHour.toString().padLeft(2, '0');
    final unlocked = view.badges.where((b) => b.unlocked).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showInsights)
          LiquidListSection(
            header: 'Insights',
            children: [
              LiquidListRow(
                icon: CupertinoIcons.cube_fill,
                iconColor: palette.blue,
                title: 'Most used model',
                valueText:
                    '${ins.mostUsedModelName} · ${ins.mostUsedModelPct.toStringAsFixed(1)}%',
              ),
              LiquidListRow(
                icon: CupertinoIcons.sparkles,
                iconColor: palette.purple,
                title: 'Most used reasoning',
                valueText:
                    '${ins.mostUsedReasoningName} · ${ins.mostUsedReasoningPct.toStringAsFixed(1)}%',
              ),
              LiquidListRow(
                icon: CupertinoIcons.bolt_circle_fill,
                iconColor: palette.teal,
                title: 'Cache hit rate',
                trailing: Text(
                  '${(ins.cacheHitRate * 100).toStringAsFixed(1)}%',
                  style: LiquidType.style(
                    size: mobile ? 15 : 13.5,
                    weight: FontWeight.w700,
                    color: palette.teal,
                    numeric: true,
                  ),
                ),
              ),
              LiquidListRow(
                icon: CupertinoIcons.chart_bar_fill,
                iconColor: palette.indigo,
                title: 'Avg tokens per chat',
                valueText: LiquidFormat.tokens(ins.avgTokensPerChat),
              ),
              LiquidListRow(
                icon: CupertinoIcons.person_3_fill,
                iconColor: palette.green,
                title: 'Subagents spawned',
                valueText: LiquidFormat.exact(ins.subagentsSpawned),
              ),
              LiquidListRow(
                icon: CupertinoIcons.layers_alt_fill,
                iconColor: palette.orange,
                title: 'Skills explored / used',
                valueText: '${ins.skillsExplored} / ${ins.totalSkillsUsed}',
              ),
              LiquidListRow(
                icon: CupertinoIcons.clock_fill,
                iconColor: palette.pink,
                title: 'Busiest coding hour',
                valueText: '${ins.busiestWeekday} · $hr:00',
              ),
              LiquidListRow(
                icon: CupertinoIcons.flame_fill,
                iconColor: palette.red,
                title: 'Biggest chat',
                trailing: ins.biggestChatTitle.isNotEmpty
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 340),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: SensitiveBlur(
                                blur: privateMode,
                                child: Text(
                                  ins.biggestChatTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: LiquidType.style(
                                    size: mobile ? 14 : 13,
                                    weight: FontWeight.w600,
                                    color: palette.label,
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              ' · ${LiquidFormat.tokens(ins.biggestChatTokens)}',
                              style: LiquidType.style(
                                size: mobile ? 14 : 13,
                                weight: FontWeight.w700,
                                color: palette.blue,
                                numeric: true,
                              ),
                            ),
                          ],
                        ),
                      )
                    : Text(
                        '--',
                        style: LiquidType.style(
                          size: 13,
                          color: palette.secondaryLabel,
                        ),
                      ),
              ),
            ],
          ),
        if (showInsights && showAwards) const SizedBox(height: 24),
        if (showAwards) ...[
          if (showAwardsHeader)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Awards',
                    style: LiquidType.style(
                      size: mobile ? 20 : 17,
                      weight: FontWeight.w700,
                      color: palette.label,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: palette.blue.withValues(alpha: 0.16),
                    ),
                    child: Text(
                      '$unlocked / ${view.badges.length} unlocked',
                      style: LiquidType.style(
                        size: 12,
                        weight: FontWeight.w600,
                        color: palette.blue,
                        numeric: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 960
                  ? 4
                  : constraints.maxWidth >= 660
                      ? 3
                      : 2;
              const gap = 12.0;
              final cardW = (constraints.maxWidth - (cols - 1) * gap) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final badge in view.badges)
                    SizedBox(
                      width: cardW,
                      child: LiquidMedal(badge: badge, compact: mobile),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
