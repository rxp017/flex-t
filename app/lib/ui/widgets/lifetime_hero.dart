import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// Apple Liquid Glass Hero Card: profile header, tier capsule, giant InterDisplay
/// rolling odometer, 3-ring Apple Fitness Activity Cluster, and 5-stat inset strip.
class LifetimeHero extends StatelessWidget {
  const LifetimeHero({
    super.key,
    required this.profile,
    required this.view,
    required this.includeCache,
    required this.onToggleCache,
    this.sourceLabel,
  });

  final ProfileConfig profile;
  final StatsView view;
  final bool includeCache;
  final ValueChanged<bool> onToggleCache;
  final String? sourceLabel;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final type = LiquidType.of(context, forceMobile: mobile);

    final lifetime =
        includeCache ? view.totals.tokens : view.totals.tokensNoCache;
    var peakVal = includeCache
        ? view.headline.peakDay.tokens
        : view.headline.peakDay.tokensNoCache;
    var peakDate = view.headline.peakDay.date;
    if (!includeCache && view.daily.isNotEmpty) {
      var best = view.daily.first;
      for (final d in view.daily) {
        if (d.tokensNoCache > best.tokensNoCache) best = d;
      }
      peakVal = best.tokensNoCache;
      peakDate = best.date;
    }

    // Compute 3-ring Activity Cluster ratios
    final recent30 = view.daily.length > 30
        ? view.daily.sublist(view.daily.length - 30)
        : view.daily;
    final avg30 = recent30.isEmpty
        ? 1.0
        : recent30.fold<double>(
              0.0,
              (acc, d) => acc + (includeCache ? d.tokens : d.tokensNoCache),
            ) /
            recent30.length;
    final todayVal =
        includeCache ? view.live.todayTokens : view.live.todayTokensNoCache;
    final dailyRatio = avg30 > 0 ? (todayVal / avg30).clamp(0.0, 2.0) : 0.0;
    final streakRatio = view.headline.longestStreak > 0
        ? (view.headline.currentStreak / view.headline.longestStreak)
            .clamp(0.0, 1.0)
        : 0.0;
    final cacheHitRate = view.insights.cacheHitRate.clamp(0.0, 1.0);

    final avatarColor = LiquidPalette.parseHex(profile.avatarColor);
    final tierGrad = palette.tierGradient(view.tier);
    final sinceTxt = view.headline.firstDay != null
        ? 'Since ${LiquidFormat.dateShort(view.headline.firstDay, withYear: true)} · ${view.headline.activeDays} active days'
        : 'Ready to track your AI journey';

    final radius = LiquidSpace.cardRadius(mobile: mobile);

    return LiquidGlass(
      radius: radius,
      refraction: 0.65,
      chroma: 0.4,
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(radius),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                mobile ? 18 : 26,
                mobile ? 20 : 24,
                mobile ? 18 : 26,
                mobile ? 18 : 22,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final stacked = constraints.maxWidth < 720;

                  final profileRow = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: mobile ? 48 : 56,
                        height: mobile ? 48 : 56,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              avatarColor,
                              Color.lerp(avatarColor, palette.indigo, 0.35)!,
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                            width: 1.5,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          LiquidFormat.initials(profile.name),
                          style: LiquidType.style(
                            size: mobile ? 17 : 20,
                            weight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Text(
                                  profile.name,
                                  style: type.title2,
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    gradient: LinearGradient(colors: tierGrad),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        CupertinoIcons.sparkles,
                                        size: 11,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        view.tier.toUpperCase(),
                                        style: LiquidType.style(
                                          size: 10,
                                          weight: FontWeight.w700,
                                          color: Colors.white,
                                          letterSpacing: 0.8,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '@${profile.handle} · $sinceTxt',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: type.footnote,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  final odometerCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (sourceLabel == null ||
                                sourceLabel == 'All' ||
                                sourceLabel == 'All Sources')
                            ? 'LIFETIME TOKENS'
                            : '${sourceLabel!.toUpperCase()} TOKENS',
                        style: LiquidType.style(
                          size: 11,
                          weight: FontWeight.w600,
                          color: palette.secondaryLabel,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Tooltip(
                        message:
                            '${LiquidFormat.exact(lifetime)} exact tokens across ${LiquidFormat.exact(view.totals.calls)} model calls',
                        child: OdometerText(
                          text: LiquidFormat.tokens(lifetime),
                          style: type.heroNumber,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${LiquidFormat.exact(lifetime)} exact',
                        style: LiquidType.style(
                          size: mobile ? 14 : 13,
                          weight: FontWeight.w500,
                          color: palette.secondaryLabel,
                          numeric: true,
                        ),
                      ),
                    ],
                  );

                  final ringCluster = LiquidActivityCluster(
                    dailyRatio: dailyRatio,
                    streakRatio: streakRatio,
                    cacheHitRate: cacheHitRate,
                    size: stacked ? 128 : 150,
                    todayLabel: '${LiquidFormat.tokens(todayVal)} today',
                    streakLabel:
                        '${view.headline.currentStreak} / ${math.max(1, view.headline.longestStreak)}d',
                    cacheLabel: '${(cacheHitRate * 100).round()}%',
                  );

                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        profileRow,
                        const SizedBox(height: 20),
                        odometerCol,
                        const SizedBox(height: 20),
                        Center(child: ringCluster),
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            profileRow,
                            const SizedBox(height: 22),
                            odometerCol,
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),
                      ringCluster,
                    ],
                  );
                },
              ),
            ),

            // Inset 5-stat strip separated by crisp 0.5px hairlines
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.isDark
                    ? const Color(0x36000000)
                    : const Color(0x0A000000),
                border: Border(
                  top: BorderSide(color: palette.separator, width: 0.5),
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final items = [
                    (
                      label: 'Peak day',
                      value: LiquidFormat.tokens(peakVal),
                      tip: peakDate != null
                          ? '${LiquidFormat.dateShort(peakDate, withYear: true)}: ${LiquidFormat.exact(peakVal)} tokens'
                          : 'No peak day yet',
                      accent: palette.blue,
                    ),
                    (
                      label: 'Longest task',
                      value: LiquidFormat.duration(
                        view.headline.longestSessionSec,
                      ),
                      tip: 'Continuous coding session',
                      accent: palette.purple,
                    ),
                    (
                      label: 'Longest streak',
                      value: LiquidFormat.days(view.headline.longestStreak),
                      tip: 'Best consecutive days active',
                      accent: palette.teal,
                    ),
                    (
                      label: 'Current streak',
                      value: LiquidFormat.days(view.headline.currentStreak),
                      tip: 'Active consecutive days',
                      accent: palette.green,
                    ),
                    (
                      label: 'API value',
                      value: '≈ ${LiquidFormat.cost(view.totals.costUsd)}',
                      tip: 'Estimated API cost from Settings pricing rules',
                      accent: palette.pink,
                    ),
                  ];

                  if (constraints.maxWidth < 600) {
                    return Wrap(
                      children: [
                        for (var i = 0; i < items.length; i++)
                          SizedBox(
                            width: (i == items.length - 1 && items.length.isOdd)
                                ? constraints.maxWidth
                                : constraints.maxWidth / 2,
                            child: _HeroStatTile(
                              label: items[i].label,
                              value: items[i].value,
                              tooltip: items[i].tip,
                              accent: items[i].accent,
                              leftBorder: i.isOdd,
                              topBorder: i >= 2,
                            ),
                          ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      for (var i = 0; i < items.length; i++)
                        Expanded(
                          child: _HeroStatTile(
                            label: items[i].label,
                            value: items[i].value,
                            tooltip: items[i].tip,
                            accent: items[i].accent,
                            leftBorder: i > 0,
                            topBorder: false,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroStatTile extends StatelessWidget {
  const _HeroStatTile({
    required this.label,
    required this.value,
    required this.tooltip,
    required this.accent,
    required this.leftBorder,
    required this.topBorder,
  });

  final String label;
  final String value;
  final String tooltip;
  final Color accent;
  final bool leftBorder;
  final bool topBorder;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        decoration: BoxDecoration(
          border: Border(
            left: leftBorder
                ? BorderSide(color: palette.separator, width: 0.5)
                : BorderSide.none,
            top: topBorder
                ? BorderSide(color: palette.separator, width: 0.5)
                : BorderSide.none,
          ),
        ),
        child: Column(
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LiquidType.style(
                size: 20,
                weight: FontWeight.w700,
                color: palette.label,
                numeric: true,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LiquidType.style(
                      size: 11.5,
                      color: palette.secondaryLabel,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
