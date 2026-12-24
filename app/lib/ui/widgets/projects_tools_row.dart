import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// Top workspace projects bar card + Tools & Skills glass chips card.
class ProjectsAndToolsSection extends StatelessWidget {
  const ProjectsAndToolsSection({
    super.key,
    required this.view,
    required this.privateMode,
  });

  final StatsView view;
  final bool privateMode;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final radius = LiquidSpace.cardRadius(mobile: mobile);

    final projectsCard = LiquidGlass(
      radius: radius,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: ShapeDecoration(
                      color: palette.blue,
                      shape: LiquidSpace.squircle(6.5),
                    ),
                    child: const Icon(
                      CupertinoIcons.folder_fill,
                      size: 13.5,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    'Top Projects',
                    style: LiquidType.style(
                      size: mobile ? 18 : 16,
                      weight: FontWeight.w700,
                      color: palette.label,
                    ),
                  ),
                ],
              ),
              Text(
                '${view.projects.length} workspaces',
                style: LiquidType.style(
                  size: 12,
                  color: palette.secondaryLabel,
                  numeric: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (view.projects.isEmpty)
            Text(
              'No workspace folders detected yet.',
              style: LiquidType.style(size: 13, color: palette.secondaryLabel),
            )
          else
            ...view.projects.take(8).map((proj) {
              final maxTok = view.projects.first.tokens.clamp(1, 1 << 62);
              final frac = (proj.tokens / maxTok).clamp(0.03, 1.0);
              return Padding(
                padding: const EdgeInsets.only(bottom: 13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: SensitiveBlur(
                            blur: privateMode,
                            child: Text(
                              proj.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: LiquidType.style(
                                size: 13,
                                weight: FontWeight.w600,
                                color: palette.label,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${LiquidFormat.tokens(proj.tokens)} · ${proj.chats} ${proj.chats == 1 ? 'chat' : 'chats'}',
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
                              widthFactor: frac,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(999),
                                  gradient: LinearGradient(
                                    colors: [palette.blue, palette.teal],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );

    final toolsCard = LiquidGlass(
      radius: radius,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: ShapeDecoration(
                      color: palette.teal,
                      shape: LiquidSpace.squircle(6.5),
                    ),
                    child: const Icon(
                      CupertinoIcons.wrench_fill,
                      size: 13,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    'Tools, Media & Skills',
                    style: LiquidType.style(
                      size: mobile ? 18 : 16,
                      weight: FontWeight.w700,
                      color: palette.label,
                    ),
                  ),
                ],
              ),
              Text(
                '${view.skills.explored} skills · ${view.skills.used} uses',
                style: LiquidType.style(
                  size: 12,
                  color: palette.secondaryLabel,
                  numeric: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'TOOLS & GENERATIONS',
            style: LiquidType.style(
              size: 10.5,
              weight: FontWeight.w600,
              color: palette.secondaryLabel,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          if (view.tools.isEmpty)
            Text(
              'No tool invocations recorded.',
              style: LiquidType.style(
                size: 12.5,
                color: palette.secondaryLabel,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in view.tools.take(12))
                  _GlassMetricChip(
                    icon: _toolIconFor(t.name),
                    label: t.name,
                    count: LiquidFormat.exact(t.count),
                    accent: _toolAccentFor(t.name, palette),
                  ),
              ],
            ),
          const SizedBox(height: 18),
          Text(
            'SKILLS EXPLORED',
            style: LiquidType.style(
              size: 10.5,
              weight: FontWeight.w600,
              color: palette.secondaryLabel,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          if (view.skills.list.isEmpty)
            Text(
              'No SKILL.md reads recorded yet.',
              style: LiquidType.style(
                size: 12.5,
                color: palette.secondaryLabel,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in view.skills.list.take(14))
                  _GlassMetricChip(
                    icon: CupertinoIcons.sparkles,
                    label: s.name,
                    count: s.count.toString(),
                    accent: palette.teal,
                  ),
              ],
            ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 760) {
          return Column(
            children: [
              projectsCard,
              const SizedBox(height: 16),
              toolsCard,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: projectsCard),
            const SizedBox(width: 20),
            Expanded(child: toolsCard),
          ],
        );
      },
    );
  }
}

IconData _toolIconFor(String name) {
  final low = name.toLowerCase();
  if (low.contains('image')) return CupertinoIcons.photo_fill;
  if (low.contains('video')) return CupertinoIcons.film_fill;
  if (low.contains('file') || low.contains('upload')) {
    return CupertinoIcons.doc_fill;
  }
  if (low.contains('search') || low.contains('web')) {
    return CupertinoIcons.globe;
  }
  return CupertinoIcons.chevron_left_slash_chevron_right;
}

Color _toolAccentFor(String name, LiquidPalette palette) {
  final low = name.toLowerCase();
  if (low.contains('image')) return palette.pink;
  if (low.contains('video')) return palette.purple;
  if (low.contains('file') || low.contains('upload')) return palette.orange;
  if (low.contains('search') || low.contains('web')) return palette.teal;
  return palette.blue;
}

class _GlassMetricChip extends StatelessWidget {
  const _GlassMetricChip({
    required this.icon,
    required this.label,
    required this.count,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final String count;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: ShapeDecoration(
        color: accent.withValues(alpha: palette.isDark ? 0.14 : 0.10),
        shape: LiquidSpace.squircle(
          10,
          side: BorderSide(color: accent.withValues(alpha: 0.25), width: 0.75),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: LiquidType.style(
              size: 12,
              weight: FontWeight.w500,
              color: palette.label,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            count,
            style: LiquidType.style(
              size: 12,
              weight: FontWeight.w700,
              color: accent,
              numeric: true,
            ),
          ),
        ],
      ),
    );
  }
}
