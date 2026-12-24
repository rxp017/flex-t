import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../state/app_controller.dart';
import '../liquid/liquid.dart';

/// macOS Setup Assistant-style 2-step onboarding:
/// Step 1: Animated Liquid T mark, detected sources, name, launch-at-startup.
/// Step 2: Live odometer counter, per-source glass progress capsules, and multi-account review.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late final TextEditingController _nameCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl =
        TextEditingController(text: widget.controller.settings.profile.name);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Column(
            children: [
              // Frameless window drag strip with native Windows 11 top-right controls
              const SizedBox(
                height: 40,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: DragToMoveArea(child: SizedBox.expand())),
                    Align(
                      alignment: Alignment.topRight,
                      child: LiquidWindowControls(),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(28, 6, 28, 36),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: ctrl.onboardingStep == OnboardingStep.configure
                          ? _buildStep1(context, ctrl)
                          : _buildStep2(context, ctrl),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStep1(BuildContext context, AppController ctrl) {
    final palette = LiquidPalette.of(context);
    final s = ctrl.settings;
    const localIds = {'antigravity', 'codex', 'claude_code'};
    final dets = ctrl.detections
        .where((d) => localIds.contains(d.sourceId))
        .toList();

    return LiquidGlass(
      radius: 28,
      refraction: 0.65,
      chroma: 0.4,
      padding: const EdgeInsets.all(30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: FlexBrandMark(size: 64, animate: true, tile: true),
          ),
          const SizedBox(height: 16),
          Text(
            'Welcome to Flex T.',
            textAlign: TextAlign.center,
            style: LiquidType.style(
              size: 28,
              weight: FontWeight.w700,
              color: palette.label,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '100% local, live token analytics across every AI tool on your PC.',
            textAlign: TextAlign.center,
            style: LiquidType.style(
              size: 13.5,
              color: palette.secondaryLabel,
            ),
          ),
          const SizedBox(height: 24),

          LiquidListSection(
            header: 'Detected AI Tools',
            refraction: 0.35,
            children: [
              for (final d in dets) ...[
                LiquidListRow(
                  icon: d.sourceId == 'antigravity'
                      ? CupertinoIcons.sparkles
                      : d.sourceId == 'codex'
                          ? CupertinoIcons.command
                          : CupertinoIcons.chat_bubble_text_fill,
                  iconColor: palette.forSource(d.sourceId),
                  title: d.displayName,
                  subtitle: d.summary,
                  trailing: LiquidSwitch(
                    value: s.enabledSources.contains(d.sourceId),
                    activeColor: palette.forSource(d.sourceId),
                    onChanged: (val) {
                      final next = Set<String>.from(s.enabledSources);
                      if (val) {
                        next.add(d.sourceId);
                      } else if (next.length > 1) {
                        next.remove(d.sourceId);
                      }
                      ctrl.updateOnboardingConfig(enabledSources: next);
                    },
                  ),
                ),
                if (d.hasIdeVariant && s.enabledSources.contains(d.sourceId))
                  LiquidListRow(
                    icon: CupertinoIcons.chevron_left_slash_chevron_right,
                    iconColor: palette.teal,
                    title: 'Include Antigravity IDE',
                    subtitle: d.ideDetected
                        ? '${d.ideItemCount} chats detected · auto-deduped'
                        : 'Watch if installed later',
                    trailing: LiquidSwitch(
                      value: s.includeAntigravityIde,
                      activeColor: palette.teal,
                      onChanged: (val) => ctrl.updateOnboardingConfig(
                        includeAntigravityIde: val,
                      ),
                    ),
                  ),
              ],
            ],
          ),
          const SizedBox(height: 18),

          LiquidListSection(
            header: 'Profile & Startup',
            refraction: 0.35,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Text(
                      'Display name',
                      style: LiquidType.style(
                        size: 13.5,
                        weight: FontWeight.w500,
                        color: palette.label,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextField(
                        controller: _nameCtrl,
                        maxLength: 40,
                        textAlign: TextAlign.right,
                        onChanged: (v) => ctrl.updateOnboardingConfig(name: v),
                        style: LiquidType.style(
                          size: 13.5,
                          weight: FontWeight.w600,
                          color: palette.label,
                        ),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: 'Your display name',
                          hintStyle: LiquidType.style(
                            size: 13.5,
                            color: palette.tertiaryLabel,
                          ),
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              LiquidListRow(
                icon: CupertinoIcons.power,
                iconColor: palette.green,
                title: 'Start Flex T. with Windows',
                subtitle:
                    'Keeps your local index fresh and synced to your phone',
                trailing: LiquidSwitch(
                  value: s.launchAtStartup,
                  onChanged: (v) =>
                      ctrl.updateOnboardingConfig(launchAtStartup: v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          LiquidButton(
            label: 'Start counting',
            icon: CupertinoIcons.arrow_right,
            variant: LiquidButtonVariant.filled,
            expand: true,
            onPressed: () => ctrl.startOnboardingIndexing(),
          ),
        ],
      ),
    );
  }

  Widget _buildStep2(BuildContext context, AppController ctrl) {
    final palette = LiquidPalette.of(context);
    final snap = ctrl.snapshot;
    final allView = ctrl.activeView;
    final accounts = snap?.accounts ?? const <AccountInfo>[];
    final hasMultiAccounts = _hasMultipleAccountsInAnySource(accounts);
    final enabledIds = ctrl.settings.enabledSources.toList()..sort();

    return LiquidGlass(
      radius: 28,
      refraction: 0.65,
      chroma: 0.4,
      padding: const EdgeInsets.all(30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: (ctrl.isIndexing ? palette.blue : palette.green)
                      .withValues(alpha: 0.18),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      ctrl.isIndexing
                          ? CupertinoIcons.arrow_2_circlepath
                          : CupertinoIcons.checkmark_alt_circle_fill,
                      size: 13,
                      color: ctrl.isIndexing ? palette.blue : palette.green,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      ctrl.isIndexing
                          ? 'INDEXING YOUR HISTORY'
                          : 'INDEXING COMPLETE',
                      style: LiquidType.style(
                        size: 10.5,
                        weight: FontWeight.w700,
                        color: ctrl.isIndexing ? palette.blue : palette.green,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Tokens discovered so far',
            style: LiquidType.style(size: 13, color: palette.secondaryLabel),
          ),
          const SizedBox(height: 4),
          OdometerText(
            text: LiquidFormat.tokens(allView.totals.tokens),
            style: LiquidType.style(
              size: 56,
              weight: FontWeight.w800,
              color: palette.label,
              numeric: true,
              letterSpacing: -1.8,
              height: 1.04,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${LiquidFormat.exact(allView.totals.tokens)} exact tokens across ${LiquidFormat.exact(allView.totals.calls)} model calls',
            style: LiquidType.style(
              size: 12.5,
              color: palette.secondaryLabel,
              numeric: true,
            ),
          ),
          const SizedBox(height: 24),

          for (final sid in enabledIds) ...[
            _SourceProgressCapsule(
              sourceId: sid,
              progress: ctrl.scanProgress[sid],
              isDone: !ctrl.isIndexing,
            ),
            const SizedBox(height: 12),
          ],

          if (!ctrl.isIndexing && hasMultiAccounts) ...[
            const SizedBox(height: 14),
            LiquidListSection(
              header: 'Accounts Found On This PC',
              footer:
                  'All local accounts are included by default. Toggle off any account you want excluded.',
              refraction: 0.35,
              children: [
                for (final acc in accounts)
                  LiquidListRow(
                    leading: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: palette
                            .forSource(acc.source)
                            .withValues(alpha: 0.16),
                      ),
                      child: Text(
                        LiquidPalette.nameForSource(acc.source),
                        style: LiquidType.style(
                          size: 10.5,
                          weight: FontWeight.w700,
                          color: palette.forSource(acc.source),
                        ),
                      ),
                    ),
                    title: acc.label,
                    titleWidget: SensitiveBlur(
                      blur: ctrl.privateMode,
                      child: Text(
                        acc.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LiquidType.style(
                          size: 13,
                          weight: FontWeight.w600,
                          color: palette.label,
                        ),
                      ),
                    ),
                    valueText:
                        '${LiquidFormat.tokens(acc.tokens)} · ${acc.chatCount} chats',
                    trailing: LiquidSwitch(
                      value: acc.status == AccountStatus.included,
                      activeColor: palette.forSource(acc.source),
                      onChanged: (v) => ctrl.setAccountIncluded(
                        acc.source,
                        acc.accountKey,
                        included: v,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 24),

          LiquidButton(
            label: ctrl.isIndexing ? 'Scanning local logs...' : 'Open Dashboard',
            variant: LiquidButtonVariant.filled,
            busy: ctrl.isIndexing,
            expand: true,
            onPressed: ctrl.isIndexing ? null : () => ctrl.finishOnboarding(),
          ),
        ],
      ),
    );
  }

  bool _hasMultipleAccountsInAnySource(List<AccountInfo> accounts) {
    final counts = <String, int>{};
    for (final a in accounts) {
      counts[a.source] = (counts[a.source] ?? 0) + 1;
      if (counts[a.source]! > 1) return true;
    }
    return false;
  }
}

class _SourceProgressCapsule extends StatelessWidget {
  const _SourceProgressCapsule({
    required this.sourceId,
    required this.progress,
    required this.isDone,
  });

  final String sourceId;
  final ScanProgressEvent? progress;
  final bool isDone;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final color = palette.forSource(sourceId);
    final frac = isDone ? 1.0 : (progress?.fraction ?? 0.0).clamp(0.0, 1.0);
    final status = isDone
        ? (progress != null
            ? '${progress!.total} / ${progress!.total} indexed'
            : 'Ready')
        : (progress != null
            ? '${progress!.done} / ${progress!.total} · ${progress!.detail}'
            : 'Queued...');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: ShapeDecoration(
        color: palette.isDark
            ? const Color(0x28000000)
            : const Color(0x0A000000),
        shape: LiquidSpace.squircle(14),
      ),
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
                    width: 7.5,
                    height: 7.5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    LiquidPalette.nameForSource(sourceId),
                    style: LiquidType.style(
                      size: 13,
                      weight: FontWeight.w600,
                      color: palette.label,
                    ),
                  ),
                ],
              ),
              Flexible(
                child: Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LiquidType.style(
                    size: 12,
                    color: palette.secondaryLabel,
                    numeric: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 6,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: palette.heatEmpty),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: frac.clamp(0.04, 1.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: color,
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
  }
}
