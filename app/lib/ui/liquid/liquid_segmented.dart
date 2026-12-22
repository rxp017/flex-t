import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'liquid_glass.dart';
import 'liquid_motion.dart';
import 'liquid_tokens.dart';

class LiquidSegment<T> {
  const LiquidSegment({
    required this.value,
    required this.label,
    this.dotColor,
    this.icon,
  });

  final T value;
  final String label;
  final Color? dotColor;
  final IconData? icon;
}

/// Apple Liquid Glass segmented control with a travelling spring-driven lens thumb
/// that stretches slightly (`scaleX` up to 1.08) mid-flight.
class LiquidSegmentedControl<T> extends StatefulWidget {
  const LiquidSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.compact = false,
  });

  final List<LiquidSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  State<LiquidSegmentedControl<T>> createState() =>
      _LiquidSegmentedControlState<T>();
}

class _LiquidSegmentedControlState<T> extends State<LiquidSegmentedControl<T>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  double _fromIndex = 0;
  double _toIndex = 0;

  int get _selectedIdx {
    final idx = widget.segments.indexWhere((s) => s.value == widget.selected);
    return idx < 0 ? 0 : idx;
  }

  @override
  void initState() {
    super.initState();
    _fromIndex = _selectedIdx.toDouble();
    _toIndex = _fromIndex;
    _ctrl = AnimationController.unbounded(vsync: this, value: _toIndex);
  }

  @override
  void didUpdateWidget(covariant LiquidSegmentedControl<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIdx = _selectedIdx.toDouble();
    if (nextIdx != _toIndex) {
      _fromIndex = _ctrl.value;
      _toIndex = nextIdx;
      if (!LiquidMotion.shouldAnimate(context)) {
        _ctrl.value = _toIndex;
      } else {
        _ctrl.animateWith(
          SpringSimulation(LiquidSpring.snappy, _ctrl.value, _toIndex, 0.0),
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
    final count = widget.segments.length;
    if (count == 0) return const SizedBox.shrink();

    final h = widget.compact ? 30.0 : 34.0;
    const pad = 3.0;

    return LiquidGlass(
      radius: 999,
      tint: palette.isDark
          ? const Color(0x5A1C1C24)
          : const Color(0x99E5E5EA),
      refraction: 0.4,
      chroma: 0.2,
      shadow: false,
      child: SizedBox(
        height: h,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final trackW = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : count * (widget.compact ? 84.0 : 98.0);
            final innerW = (trackW - pad * 2).clamp(1.0, 2000.0);
            final segW = innerW / count;

            return SizedBox(
              width: trackW,
              height: h,
              child: Stack(
                children: [
                  // Travelling Liquid Glass lens thumb
                  AnimatedBuilder(
                    animation: _ctrl,
                    builder: (_, _) {
                      final pos = _ctrl.value.clamp(0.0, (count - 1).toDouble());
                      final dist = (_toIndex - _fromIndex).abs();
                      final progress = dist > 0.001
                          ? ((pos - _fromIndex).abs() / dist).clamp(0.0, 1.0)
                          : 1.0;
                      // Mid-flight stretch up to 1.08x in direction of travel
                      final stretch = 1.0 + 0.08 * (1.0 - (2 * progress - 1).abs());
                      return Positioned(
                        left: pad + pos * segW,
                        top: pad,
                        width: segW,
                        height: h - pad * 2,
                        child: Transform.scale(
                          scaleX: LiquidMotion.ambientEnabled ? stretch : 1.0,
                          child: LiquidGlass(
                            radius: 999,
                            tint: palette.isDark
                                ? const Color(0x993A3A46)
                                : const Color(0xEBFFFFFF),
                            refraction: 0.7,
                            chroma: 0.45,
                            shadow: false,
                            child: const SizedBox.expand(),
                          ),
                        ),
                      );
                    },
                  ),

                  // Segment labels
                  Padding(
                    padding: const EdgeInsets.all(pad),
                    child: Row(
                      children: [
                        for (final seg in widget.segments)
                          Expanded(
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => widget.onChanged(seg.value),
                                child: Center(
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: widget.compact ? 4 : 8,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (seg.dotColor != null) ...[
                                          Container(
                                            width: 6.5,
                                            height: 6.5,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: seg.dotColor,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                        ] else if (seg.icon != null) ...[
                                          Icon(
                                            seg.icon,
                                            size: 13,
                                            color: seg.value == widget.selected
                                                ? palette.label
                                                : palette.secondaryLabel,
                                          ),
                                          const SizedBox(width: 5),
                                        ],
                                        Flexible(
                                          child: Text(
                                            seg.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: LiquidType.style(
                                              size: widget.compact ? 11.5 : 12.5,
                                              weight: seg.value == widget.selected
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: seg.value == widget.selected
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
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
