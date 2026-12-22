import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_controller.dart';
import '../liquid/liquid.dart';

/// Sources management screen: per-plugin Liquid Glass cards, Antigravity IDE toggle,
/// detected read-only paths, and rescan control.
class PluginsScreen extends StatelessWidget {
  const PluginsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final s = controller.settings;
    final snap = controller.snapshot;
    final allSources = {
      for (final st in snap?.viewFor('all').sources ?? const <SourceStat>[])
        st.id: st,
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Every plugin reads local logs strictly read-only and deduplicates conversations automatically.',
                      style: LiquidType.style(
                        size: 13,
                        color: palette.secondaryLabel,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  LiquidButton(
                    label: controller.isIndexing ? 'Scanning...' : 'Rescan all',
                    icon: CupertinoIcons.arrow_2_circlepath,
                    variant: LiquidButtonVariant.filled,
                    busy: controller.isIndexing,
                    onPressed:
                        controller.isIndexing ? null : controller.rescanNow,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              for (var i = 0; i < controller.detections.length; i++) ...[
                LiquidEntrance(
                  index: i,
                  child: _SourceGlassCard(
                    detection: controller.detections[i],
                    stat: allSources[controller.detections[i].sourceId],
                    enabled: s.enabledSources
                        .contains(controller.detections[i].sourceId),
                    includeIde: s.includeAntigravityIde,
                    onToggle: (v) => controller.toggleSourceEnabled(
                      controller.detections[i].sourceId,
                      v,
                    ),
                    onToggleIde: (v) => controller.toggleIncludeIde(v),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceGlassCard extends StatelessWidget {
  const _SourceGlassCard({
    required this.detection,
    required this.stat,
    required this.enabled,
    required this.includeIde,
    required this.onToggle,
    required this.onToggleIde,
  });

  final Detection detection;
  final SourceStat? stat;
  final bool enabled;
  final bool includeIde;
  final ValueChanged<bool> onToggle;
  final ValueChanged<bool> onToggleIde;

  IconData _iconFor(String id) => switch (id) {
        'antigravity' => CupertinoIcons.sparkles,
        'codex' => CupertinoIcons.command,
        _ => CupertinoIcons.chat_bubble_text_fill,
      };

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final color = palette.forSource(detection.sourceId);
    final tokens = stat?.tokens ?? 0;
    final chats = stat?.chats ?? 0;
    final calls = stat?.calls ?? 0;

    return LiquidGlass(
      radius: 22,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: ShapeDecoration(
                  color: color,
                  shape: LiquidSpace.squircle(11),
                ),
                child: Icon(
                  _iconFor(detection.sourceId),
                  color: Colors.white,
                  size: 21,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          detection.displayName,
                          style: LiquidType.style(
                            size: 16.5,
                            weight: FontWeight.w700,
                            color: palette.label,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: (detection.installed
                                    ? palette.green
                                    : palette.secondaryLabel)
                                .withValues(alpha: 0.16),
                          ),
                          child: Text(
                            detection.installed ? 'Detected' : 'Not installed',
                            style: LiquidType.style(
                              size: 11,
                              weight: FontWeight.w600,
                              color: detection.installed
                                  ? palette.green
                                  : palette.secondaryLabel,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detection.summary,
                      style: LiquidType.style(
                        size: 12.5,
                        color: palette.secondaryLabel,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    LiquidFormat.tokens(tokens),
                    style: LiquidType.style(
                      size: 21,
                      weight: FontWeight.w700,
                      color: palette.label,
                      numeric: true,
                    ),
                  ),
                  Text(
                    '$chats chats · ${LiquidFormat.exact(calls)} calls',
                    style: LiquidType.style(
                      size: 11.5,
                      color: palette.secondaryLabel,
                      numeric: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 16),
              LiquidSwitch(
                value: enabled,
                onChanged: onToggle,
                activeColor: color,
              ),
            ],
          ),
          if (detection.hasIdeVariant) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: ShapeDecoration(
                color: palette.isDark
                    ? const Color(0x28000000)
                    : const Color(0x0A000000),
                shape: LiquidSpace.squircle(13),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: ShapeDecoration(
                      color: palette.teal,
                      shape: LiquidSpace.squircle(7),
                    ),
                    child: const Icon(
                      CupertinoIcons.chevron_left_slash_chevron_right,
                      size: 14.5,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Include Antigravity IDE',
                          style: LiquidType.style(
                            size: 13,
                            weight: FontWeight.w600,
                            color: palette.label,
                          ),
                        ),
                        Text(
                          'Scans ~/.gemini/antigravity-ide and deduplicates shared conversations automatically.',
                          style: LiquidType.style(
                            size: 11.5,
                            color: palette.secondaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  LiquidSwitch(
                    value: includeIde,
                    onChanged: enabled ? onToggleIde : null,
                    activeColor: palette.teal,
                  ),
                ],
              ),
            ),
          ],
          if (detection.paths.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final path in detection.paths)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: ShapeDecoration(
                      color: palette.heatEmpty,
                      shape: LiquidSpace.squircle(8),
                    ),
                    child: Text(
                      path,
                      style: LiquidType.style(
                        size: 11,
                        color: palette.secondaryLabel,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
