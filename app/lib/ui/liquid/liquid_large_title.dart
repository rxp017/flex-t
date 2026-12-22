import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/physics.dart';

import 'liquid_glass.dart';
import 'liquid_motion.dart';
import 'liquid_tokens.dart';

/// iOS-style scrolling scaffold with a 34pt large title that smoothly collapses into a
/// centered inline Liquid Glass navigation bar after ~44px of scroll, plus Cupertino refresh.
class LiquidLargeTitleScaffold extends StatelessWidget {
  const LiquidLargeTitleScaffold({
    super.key,
    required this.title,
    required this.slivers,
    this.subtitle,
    this.trailing = const [],
    this.onRefresh,
    this.scrollController,
    this.storageKey,
    this.banner,
  });

  final String title;
  final String? subtitle;
  final List<Widget> trailing;
  final Future<void> Function()? onRefresh;
  final List<Widget> slivers;
  final ScrollController? scrollController;
  final PageStorageKey<String>? storageKey;
  final Widget? banner;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    return CustomScrollView(
      key: storageKey,
      controller: scrollController,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _LiquidLargeTitleDelegate(
            title: title,
            subtitle: subtitle,
            trailing: trailing,
            topPadding: topPad,
          ),
        ),
        if (onRefresh != null)
          CupertinoSliverRefreshControl(onRefresh: onRefresh),
        if (banner != null) SliverToBoxAdapter(child: banner!),
        ...slivers,
        // Extra bottom clearance for floating LiquidTabBar
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 102),
        ),
      ],
    );
  }
}

class _LiquidLargeTitleDelegate extends SliverPersistentHeaderDelegate {
  _LiquidLargeTitleDelegate({
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.topPadding,
  });

  final String title;
  final String? subtitle;
  final List<Widget> trailing;
  final double topPadding;

  @override
  double get minExtent => topPadding + 56;

  @override
  double get maxExtent => topPadding + (subtitle != null ? 116 : 100);

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final palette = LiquidPalette.of(context);
    final range = (maxExtent - minExtent).clamp(1.0, 200.0);
    final t = (shrinkOffset / 44.0).clamp(0.0, 1.0);
    final largeOpacity = (1.0 - (shrinkOffset / (range * 0.65))).clamp(0.0, 1.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Collapsing Liquid Glass bar background fades in as content scrolls under
        if (t > 0.02)
          Opacity(
            opacity: t,
            child: LiquidGlass(
              radius: 0,
              tint: palette.isDark
                  ? const Color(0x8814141C)
                  : const Color(0xC8F8F8FC),
              refraction: 0.45,
              chroma: 0.2,
              shadow: false,
              border: false,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: palette.separator, width: 0.5),
                  ),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),

        // Top inline bar (centered inline title when collapsed + trailing glass buttons)
        Positioned(
          left: 16,
          right: 14,
          top: topPadding + 4,
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: t,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 92),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: LiquidType.style(
                      size: 17,
                      weight: FontWeight.w600,
                      color: palette.label,
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < trailing.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      trailing[i],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        // Large 34pt bold title + subtitle fading smoothly as header shrinks
        if (largeOpacity > 0.02)
          Positioned(
            left: 18,
            right: 18,
            bottom: 8,
            child: IgnorePointer(
              child: Opacity(
                opacity: largeOpacity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LiquidType.style(
                        size: 34,
                        weight: FontWeight.w700,
                        color: palette.label,
                        height: 1.08,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LiquidType.style(
                          size: 13,
                          color: palette.secondaryLabel,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  bool shouldRebuild(covariant _LiquidLargeTitleDelegate oldDelegate) =>
      oldDelegate.title != title ||
      oldDelegate.subtitle != subtitle ||
      oldDelegate.topPadding != topPadding ||
      oldDelegate.trailing.length != trailing.length;
}

class LiquidTabItem {
  const LiquidTabItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// iOS floating Liquid Glass bottom capsule tab bar (64px high, refraction 0.8, chroma 0.5)
/// with a spring-travelling lens pill behind the active tab.
class LiquidTabBar extends StatefulWidget {
  const LiquidTabBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<LiquidTabItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  State<LiquidTabBar> createState() => _LiquidTabBarState();
}

class _LiquidTabBarState extends State<LiquidTabBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  double _fromIdx = 0;
  double _toIdx = 0;

  @override
  void initState() {
    super.initState();
    _fromIdx = widget.currentIndex.toDouble();
    _toIdx = _fromIdx;
    _ctrl = AnimationController.unbounded(vsync: this, value: _toIdx);
  }

  @override
  void didUpdateWidget(covariant LiquidTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.currentIndex.toDouble();
    if (next != _toIdx) {
      _fromIdx = _ctrl.value;
      _toIdx = next;
      if (!LiquidMotion.shouldAnimate(context)) {
        _ctrl.value = _toIdx;
      } else {
        _ctrl.animateWith(
          SpringSimulation(LiquidSpring.snappy, _ctrl.value, _toIdx, 0.0),
        );
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final count = widget.items.length;
    const pad = 5.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 10),
      child: LiquidGlass(
        height: 64,
        radius: 999,
        tint: palette.isDark
            ? const Color(0x881A1A22)
            : const Color(0xCCFFFFFF),
        refraction: 0.8,
        chroma: 0.5,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final innerW = (constraints.maxWidth - pad * 2).clamp(1.0, 1200.0);
            final tabW = innerW / count;

            return Stack(
              children: [
                AnimatedBuilder(
                  animation: _ctrl,
                  builder: (_, _) {
                    final pos = _ctrl.value.clamp(0.0, (count - 1).toDouble());
                    final dist = (_toIdx - _fromIdx).abs();
                    final progress = dist > 0.001
                        ? ((pos - _fromIdx).abs() / dist).clamp(0.0, 1.0)
                        : 1.0;
                    final stretch =
                        1.0 + 0.08 * (1.0 - (2 * progress - 1).abs());
                    return Positioned(
                      left: pad + pos * tabW,
                      top: pad,
                      width: tabW,
                      height: 64 - pad * 2,
                      child: Transform.scale(
                        scaleX: LiquidMotion.ambientEnabled ? stretch : 1.0,
                        child: LiquidGlass(
                          radius: 999,
                          tint: palette.isDark
                              ? const Color(0x703A3A48)
                              : const Color(0xE0FFFFFF),
                          refraction: 0.75,
                          chroma: 0.45,
                          shadow: false,
                          child: const SizedBox.expand(),
                        ),
                      ),
                    );
                  },
                ),
                Padding(
                  padding: const EdgeInsets.all(pad),
                  child: Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => widget.onTap(i),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  i == widget.currentIndex
                                      ? widget.items[i].activeIcon
                                      : widget.items[i].icon,
                                  size: 22,
                                  color: i == widget.currentIndex
                                      ? palette.blue
                                      : palette.secondaryLabel,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  widget.items[i].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: LiquidType.style(
                                    size: 10.5,
                                    weight: i == widget.currentIndex
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: i == widget.currentIndex
                                        ? palette.blue
                                        : palette.secondaryLabel,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
