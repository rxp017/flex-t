import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// Multi-source proportion bar & optional segmented selector rendered in Liquid Glass.
class SourceBar extends StatelessWidget {
  const SourceBar({
    super.key,
    required this.allSources,
    required this.enabledSourceIds,
    required this.selectedFilter,
    required this.includeCache,
    required this.onSelect,
    this.showSegments = true,
  });

  final List<SourceStat> allSources;
  final Set<String> enabledSourceIds;
  final String selectedFilter;
  final bool includeCache;
  final ValueChanged<String> onSelect;
  final bool showSegments;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final byId = {for (final s in allSources) s.id: s};
    final orderedIds = ['antigravity', 'codex', 'claude_code']
        .where((id) => enabledSourceIds.contains(id) || byId.containsKey(id))
        .toList();

    final grandTotal = allSources.fold<int>(
      0,
      (acc, s) => acc + (includeCache ? s.tokens : s.tokensNoCache),
    );

    if (!showSegments && (grandTotal <= 0 || allSources.length <= 1)) {
      return const SizedBox.shrink();
    }

    return LiquidGlass(
      radius: LiquidSpace.cardRadius(mobile: mobile),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showSegments) ...[
            LiquidSegmentedControl<String>(
              compact: mobile,
              selected: selectedFilter,
              onChanged: onSelect,
              segments: [
                const LiquidSegment(value: 'all', label: 'All'),
                for (final id in orderedIds)
                  LiquidSegment(
                    value: id,
                    label: id == 'claude_code' && mobile
                        ? 'Claude'
                        : LiquidPalette.nameForSource(id),
                    dotColor: mobile ? null : palette.forSource(id),
                  ),
              ],
            ),
          ],
          if (grandTotal > 0 && allSources.length > 1) ...[
            if (showSegments) const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: [
                    for (final src in allSources)
                      if ((includeCache ? src.tokens : src.tokensNoCache) > 0)
                        Expanded(
                          flex: ((includeCache ? src.tokens : src.tokensNoCache) *
                                  1000 ~/
                                  grandTotal)
                              .clamp(12, 1000),
                          child: Container(
                            margin: const EdgeInsets.only(right: 2),
                            color: palette.forSource(src.id),
                          ),
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 9),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                for (final src in allSources)
                  if ((includeCache ? src.tokens : src.tokensNoCache) > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7.5,
                          height: 7.5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: palette.forSource(src.id),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${src.name}  ${LiquidFormat.tokens(includeCache ? src.tokens : src.tokensNoCache)}  (${(((includeCache ? src.tokens : src.tokensNoCache) / grandTotal) * 100).toStringAsFixed(1)}%)',
                          style: LiquidType.style(
                            size: 12,
                            color: palette.secondaryLabel,
                            numeric: true,
                          ),
                        ),
                      ],
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
