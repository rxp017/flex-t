import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../state/app_controller.dart';
import 'brand_mark.dart';
import 'liquid_glass.dart';
import 'liquid_motion.dart';
import 'liquid_tokens.dart';
import 'liquid_traffic_lights.dart';

class _SidebarEntry {
  const _SidebarEntry(this.tab, this.label, this.icon, this.section);
  final NavTab tab;
  final String label;
  final IconData icon;
  final String section;
}

/// macOS-inspired full-height translucent Liquid Glass sidebar (236px wide, refraction 0.3)
/// with traffic lights, brand header, spring-sliding selection pill, and live status footer.
class LiquidSidebar extends StatefulWidget {
  const LiquidSidebar({
    super.key,
    required this.selected,
    required this.isLive,
    required this.profile,
    required this.onSelect,
  });

  final NavTab selected;
  final bool isLive;
  final ProfileConfig profile;
  final ValueChanged<NavTab> onSelect;

  @override
  State<LiquidSidebar> createState() => _LiquidSidebarState();
}

class _LiquidSidebarState extends State<LiquidSidebar>
    with TickerProviderStateMixin {
  static const List<_SidebarEntry> _entries = [
    _SidebarEntry(NavTab.dashboard, 'Overview', CupertinoIcons.chart_bar_square, 'Library'),
    _SidebarEntry(NavTab.chats, 'Chats', CupertinoIcons.bubble_left_bubble_right, 'Library'),
    _SidebarEntry(NavTab.plugins, 'Sources', CupertinoIcons.square_stack_3d_up, 'Library'),
    _SidebarEntry(NavTab.phone, 'Phone', CupertinoIcons.device_phone_portrait, 'Devices'),
    _SidebarEntry(NavTab.settings, 'Settings', CupertinoIcons.gear, 'App'),
  ];

  static const double _rowH = 36.0;
  static const double _rowGap = 4.0;
  static const double _secHeaderH = 26.0;
  static const double _secGap = 14.0;

  late final AnimationController _pillCtrl;
  int? _hoveredIdx;

  double _yForIndex(int index) {
    var y = 0.0;
    String? lastSec;
    for (var i = 0; i < _entries.length; i++) {
      final sec = _entries[i].section;
      if (sec != lastSec) {
        if (lastSec != null) y += _secGap;
        y += _secHeaderH;
        lastSec = sec;
      }
      if (i == index) return y;
      y += _rowH + _rowGap;
    }
    return 0;
  }

  int get _selectedIndex =>
      _entries.indexWhere((e) => e.tab == widget.selected).clamp(0, _entries.length - 1);

  @override
  void initState() {
    super.initState();
    _pillCtrl = AnimationController.unbounded(
      vsync: this,
      value: _yForIndex(_selectedIndex),
    );
  }

  @override
  void didUpdateWidget(covariant LiquidSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      final targetY = _yForIndex(_selectedIndex);
      if (!LiquidMotion.shouldAnimate(context)) {
        _pillCtrl.value = targetY;
      } else {
        _pillCtrl.animateWith(
          SpringSimulation(LiquidSpring.snappy, _pillCtrl.value, targetY, 0.0),
        );
      }
    }
  }

  @override
  void dispose() {
    _pillCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final totalNavH = _yForIndex(_entries.length - 1) + _rowH;
    final avatarColor = LiquidPalette.parseHex(widget.profile.avatarColor);

    return SizedBox(
      width: 236,
      child: LiquidGlass(
        radius: 0,
        tint: palette.sidebarTint,
        refraction: 0.3,
        chroma: 0.12,
        shadow: false,
        border: false,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              right: BorderSide(color: palette.separator, width: 0.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // macOS traffic lights + drag region
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const LiquidTrafficLights(),
                        const Expanded(
                          child: DragToMoveArea(child: SizedBox(height: 20)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    DragToMoveArea(
                      child: Row(
                        children: [
                          const FlexBrandMark(size: 26, tile: true),
                          const SizedBox(width: 10),
                          Text(
                            'Flex T.',
                            style: LiquidType.style(
                              size: 16,
                              weight: FontWeight.w700,
                              color: palette.label,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Sectioned navigation list with sliding spring glass selection pill
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: SizedBox(
                    height: totalNavH,
                    child: Stack(
                      children: [
                        // Spring-sliding glass pill behind selected item
                        AnimatedBuilder(
                          animation: _pillCtrl,
                          builder: (_, _) => Positioned(
                            left: 0,
                            right: 0,
                            top: _pillCtrl.value,
                            height: _rowH,
                            child: LiquidGlass(
                              radius: 10,
                              tint: palette.isDark
                                  ? const Color(0x8A32323D)
                                  : const Color(0xDEFFFFFF),
                              refraction: 0.55,
                              chroma: 0.3,
                              shadow: false,
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                        // Headers & rows positioned deterministically
                        ..._buildPositionedNavItems(palette),
                      ],
                    ),
                  ),
                ),
              ),

              // Bottom live indicator & profile row
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          _LivePulseDot(
                            isLive: widget.isLive,
                            green: palette.green,
                            muted: palette.tertiaryLabel,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.isLive ? 'Live · Watching' : 'Watching locally',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: LiquidType.style(
                                size: 11.5,
                                weight: FontWeight.w500,
                                color: widget.isLive
                                    ? palette.green
                                    : palette.secondaryLabel,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    LiquidGlass(
                      radius: 12,
                      tint: palette.isDark
                          ? const Color(0x4A262630)
                          : const Color(0xA6FFFFFF),
                      refraction: 0.35,
                      chroma: 0.15,
                      shadow: false,
                      interactive: true,
                      onTap: () => widget.onSelect(NavTab.settings),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: avatarColor,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              LiquidFormat.initials(widget.profile.name),
                              style: LiquidType.style(
                                size: 11,
                                weight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.profile.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: LiquidType.style(
                                    size: 12.5,
                                    weight: FontWeight.w600,
                                    color: palette.label,
                                  ),
                                ),
                                Text(
                                  '@${widget.profile.handle}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: LiquidType.style(
                                    size: 11,
                                    color: palette.secondaryLabel,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildPositionedNavItems(LiquidPalette palette) {
    final out = <Widget>[];
    var y = 0.0;
    String? lastSec;

    for (var i = 0; i < _entries.length; i++) {
      final e = _entries[i];
      if (e.section != lastSec) {
        if (lastSec != null) y += _secGap;
        out.add(
          Positioned(
            left: 10,
            right: 10,
            top: y,
            height: _secHeaderH,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                e.section.toUpperCase(),
                style: LiquidType.style(
                  size: 10.5,
                  weight: FontWeight.w600,
                  color: palette.tertiaryLabel,
                  letterSpacing: 0.7,
                ),
              ),
            ),
          ),
        );
        y += _secHeaderH;
        lastSec = e.section;
      }

      final isSelected = e.tab == widget.selected;
      final isHovered = _hoveredIdx == i && !isSelected;

      out.add(
        Positioned(
          left: 0,
          right: 0,
          top: y,
          height: _rowH,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hoveredIdx = i),
            onExit: (_) => setState(() => _hoveredIdx = null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onSelect(e.tab),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: isHovered
                      ? (palette.isDark
                          ? const Color(0x0DFFFFFF)
                          : const Color(0x0A000000))
                      : Colors.transparent,
                  shape: LiquidSpace.squircle(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  child: Row(
                    children: [
                      Icon(
                        e.icon,
                        size: 17,
                        color: isSelected
                            ? palette.blue
                            : palette.secondaryLabel,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          e.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LiquidType.style(
                            size: 13,
                            weight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: isSelected
                                ? palette.label
                                : palette.secondaryLabel,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      y += _rowH + _rowGap;
    }

    return out;
  }
}

class _LivePulseDot extends StatelessWidget {
  const _LivePulseDot({
    required this.isLive,
    required this.green,
    required this.muted,
  });

  final bool isLive;
  final Color green;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    if (!isLive) {
      return SizedBox(
        width: 14,
        height: 14,
        child: Center(
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: muted),
          ),
        ),
      );
    }
    return SizedBox(
      width: 14,
      height: 14,
      child: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: green.withValues(alpha: 0.22),
              ),
            ),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: green,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
