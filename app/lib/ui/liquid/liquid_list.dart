import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'liquid_glass.dart';
import 'liquid_tokens.dart';

/// iOS/macOS inset-grouped list container rendered on a Liquid Glass card with hairline inset dividers.
class LiquidListSection extends StatelessWidget {
  const LiquidListSection({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.trailingHeader,
    this.refraction = 0.5,
  });

  final List<Widget> children;
  final String? header;
  final String? footer;
  final Widget? trailingHeader;
  final double refraction;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final radius = LiquidSpace.groupRadius(mobile: mobile);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null || trailingHeader != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (header != null)
                  Flexible(
                    child: Text(
                      header!.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LiquidType.style(
                        size: mobile ? 12 : 11,
                        weight: FontWeight.w600,
                        color: palette.secondaryLabel,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                if (trailingHeader != null) trailingHeader!,
              ],
            ),
          ),
        LiquidGlass(
          radius: radius,
          refraction: refraction,
          chroma: 0.25,
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(radius),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  children[i],
                  if (i < children.length - 1)
                    Padding(
                      padding: EdgeInsets.only(
                        left: _hasLeadingTile(children[i]) ? 56 : 16,
                      ),
                      child: Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: palette.separator,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Text(
              footer!,
              style: LiquidType.style(
                size: mobile ? 12.5 : 11,
                color: palette.secondaryLabel,
                height: 1.4,
              ),
            ),
          ),
      ],
    );
  }

  static bool _hasLeadingTile(Widget w) =>
      w is LiquidListRow && (w.icon != null || w.leading != null);
}

/// Single inset-grouped list row with optional 28px squircle colored icon tile and press highlight.
class LiquidListRow extends StatefulWidget {
  const LiquidListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.titleWidget,
    this.icon,
    this.iconColor,
    this.leading,
    this.trailing,
    this.valueText,
    this.showChevron = false,
    this.onTap,
    this.destructive = false,
  });

  final String title;
  final String? subtitle;
  final Widget? titleWidget;
  final IconData? icon;
  final Color? iconColor;
  final Widget? leading;
  final Widget? trailing;
  final String? valueText;
  final bool showChevron;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  State<LiquidListRow> createState() => _LiquidListRowState();
}

class _LiquidListRowState extends State<LiquidListRow> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final interactive = widget.onTap != null;

    final bgColor = _pressed
        ? (palette.isDark
            ? const Color(0x1FFFFFFF)
            : const Color(0x14000000))
        : (_hovered && interactive
            ? (palette.isDark
                ? const Color(0x0DFFFFFF)
                : const Color(0x08000000))
            : Colors.transparent);

    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
      onExit: interactive ? (_) => setState(() => _hovered = false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: interactive ? (_) => setState(() => _pressed = true) : null,
        onTapUp: interactive ? (_) => setState(() => _pressed = false) : null,
        onTapCancel:
            interactive ? () => setState(() => _pressed = false) : null,
        onTap: widget.onTap,
        child: ColoredBox(
          color: bgColor,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: mobile ? 52 : 44),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 16,
                vertical: mobile ? 11 : 9,
              ),
              child: Row(
                children: [
                  if (widget.leading != null) ...[
                    widget.leading!,
                    const SizedBox(width: 12),
                  ] else if (widget.icon != null) ...[
                    Container(
                      width: 28,
                      height: 28,
                      decoration: ShapeDecoration(
                        color: widget.iconColor ?? palette.blue,
                        shape: LiquidSpace.squircle(7),
                      ),
                      child: Icon(
                        widget.icon,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        widget.titleWidget ??
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: LiquidType.style(
                                size: mobile ? 16 : 13.5,
                                weight: FontWeight.w500,
                                color: widget.destructive
                                    ? palette.red
                                    : palette.label,
                              ),
                            ),
                        if (widget.subtitle != null &&
                            widget.subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            widget.subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: LiquidType.style(
                              size: mobile ? 13 : 11.5,
                              color: palette.secondaryLabel,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (widget.valueText != null) ...[
                    const SizedBox(width: 12),
                    Text(
                      widget.valueText!,
                      style: LiquidType.style(
                        size: mobile ? 15 : 13,
                        weight: FontWeight.w500,
                        color: palette.secondaryLabel,
                        numeric: true,
                      ),
                    ),
                  ],
                  if (widget.trailing != null) ...[
                    const SizedBox(width: 10),
                    widget.trailing!,
                  ],
                  if (widget.showChevron) ...[
                    const SizedBox(width: 6),
                    Icon(
                      CupertinoIcons.chevron_right,
                      size: 14,
                      color: palette.tertiaryLabel,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
