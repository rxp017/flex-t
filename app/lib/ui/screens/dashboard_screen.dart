import 'package:material_ui/material_ui.dart';

import '../../state/app_controller.dart';
import '../liquid/liquid.dart';
import '../widgets/activity_heatmap.dart';
import '../widgets/codex_limits_card.dart';
import '../widgets/hour_matrix_card.dart';
import '../widgets/insights_badges.dart';
import '../widgets/lifetime_hero.dart';
import '../widgets/live_panel.dart';
import '../widgets/models_card.dart';
import '../widgets/projects_tools_row.dart';
import '../widgets/source_bar.dart';
import '../widgets/token_mix_card.dart';

/// Main Apple Liquid Glass Overview screen (maxWidth 1180, 20px gaps, smooth scroll
/// with cached card layers so sections never unmount/remount on rapid flings).
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.controller,
    this.scrollController,
    this.referenceToday,
    this.physics,
    this.footerSubtitle,
    this.showSourceSegments = false,
  });

  final AppController controller;
  final ScrollController? scrollController;
  final DateTime? referenceToday;
  final ScrollPhysics? physics;
  final String? footerSubtitle;
  final bool showSourceSegments;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final snap = controller.snapshot;
    final view = controller.activeView;
    final allView = snap?.viewFor('all') ?? view;
    final inc = controller.includeCache;
    final priv = controller.privateMode;

    final scanDt = controller.lastScanAt;
    final scanTime = scanDt != null
        ? '${scanDt.hour.toString().padLeft(2, '0')}:${scanDt.minute.toString().padLeft(2, '0')}:${scanDt.second.toString().padLeft(2, '0')}'
        : '--:--:--';

    final refNowSec =
        (referenceToday ?? DateTime.now()).millisecondsSinceEpoch / 1000.0;

    final screenW = MediaQuery.sizeOf(context).width;
    final compact = screenW < 600;
    final gap = compact ? 16.0 : 20.0;

    return SingleChildScrollView(
      controller: scrollController,
      physics: physics,
      padding: compact
          ? const EdgeInsets.fromLTRB(16, 10, 16, 36)
          : const EdgeInsets.fromLTRB(24, 8, 24, 48),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 1040;
              final hasCodexLimits = view.codexLimits != null &&
                  view.codexLimits!['limits'] is Map;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Signature Hero with rolling odometer & 3-ring Activity Cluster
                  LiquidEntrance(
                    index: 0,
                    child: LifetimeHero(
                      profile: controller.settings.profile,
                      view: view,
                      includeCache: inc,
                      onToggleCache: controller.toggleIncludeCache,
                      sourceLabel: LiquidPalette.nameForSource(
                        controller.sourceFilter,
                      ),
                    ),
                  ),

                  // Optional multi-source proportion bar (segments shown on mobile/viewer)
                  if (showSourceSegments ||
                      compact ||
                      allView.sources.length > 1) ...[
                    SizedBox(height: gap),
                    LiquidEntrance(
                      index: 1,
                      child: SourceBar(
                        allSources: allView.sources,
                        enabledSourceIds: controller.settings.enabledSources,
                        selectedFilter: controller.sourceFilter,
                        includeCache: inc,
                        onSelect: controller.setSourceFilter,
                        showSegments: showSourceSegments || compact,
                      ),
                    ),
                  ],
                  SizedBox(height: gap),

                  // 2. Live burn monitor + optional Codex Limits rings
                  LiquidEntrance(
                    index: 2,
                    child: (hasCodexLimits && wide)
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 7,
                                child: LivePanel(
                                  view: view,
                                  includeCache: inc,
                                  privateMode: priv,
                                  lastDelta: controller.lastTodayDelta,
                                  deltaSeq: controller.deltaSeq,
                                ),
                              ),
                              SizedBox(width: gap),
                              Expanded(
                                flex: 5,
                                child: CodexLimitsCard(
                                  codexLimits: view.codexLimits!,
                                  referenceNowSec: refNowSec,
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              LivePanel(
                                view: view,
                                includeCache: inc,
                                privateMode: priv,
                                lastDelta: controller.lastTodayDelta,
                                deltaSeq: controller.deltaSeq,
                              ),
                              if (hasCodexLimits) ...[
                                SizedBox(height: gap),
                                CodexLimitsCard(
                                  codexLimits: view.codexLimits!,
                                  referenceNowSec: refNowSec,
                                ),
                              ],
                            ],
                          ),
                  ),
                  SizedBox(height: gap),

                  // 3. Token Activity Heatmap
                  LiquidEntrance(
                    index: 3,
                    child: ActivityHeatmap(
                      daily: view.daily,
                      includeCache: inc,
                      referenceToday: referenceToday,
                    ),
                  ),
                  SizedBox(height: gap),

                  // 4. Token Mix + Models Donut (2-col on wide desktop)
                  LiquidEntrance(
                    index: 4,
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 5, child: TokenMixCard(view: view)),
                              SizedBox(width: gap),
                              Expanded(
                                flex: 7,
                                child: ModelsCard(view: view, includeCache: inc),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TokenMixCard(view: view),
                              SizedBox(height: gap),
                              ModelsCard(view: view, includeCache: inc),
                            ],
                          ),
                  ),
                  SizedBox(height: gap),

                  // 5. When You Code 7x24 Matrix
                  LiquidEntrance(
                    index: 5,
                    child: HourMatrixCard(view: view),
                  ),
                  SizedBox(height: gap),

                  // 6. Top Projects + Tools & Skills
                  LiquidEntrance(
                    index: 6,
                    child: ProjectsAndToolsSection(
                      view: view,
                      privateMode: priv,
                    ),
                  ),
                  SizedBox(height: gap),

                  // 7. Insights + Fitness Awards
                  LiquidEntrance(
                    index: 7,
                    child: InsightsAndBadgesSection(
                      view: view,
                      privateMode: priv,
                    ),
                  ),
                  const SizedBox(height: 28),

                  // 8. Subtle footnote footer
                  Center(
                    child: Text(
                      footerSubtitle ??
                          'Exact lifetime: ${LiquidFormat.exact(view.totals.tokens)} tokens · 100% local SQLite index · Last scan $scanTime',
                      textAlign: TextAlign.center,
                      style: LiquidType.style(
                        size: 11.5,
                        color: palette.secondaryLabel,
                        numeric: true,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
