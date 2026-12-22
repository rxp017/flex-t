import 'package:material_ui/material_ui.dart';

import 'liquid_glass.dart';
import 'liquid_tokens.dart';

enum LiquidButtonVariant { filled, glass, plain }

/// Apple-style glass capsule button (`filled`, `glass`, or `plain`).
class LiquidButton extends StatelessWidget {
  const LiquidButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = LiquidButtonVariant.glass,
    this.color,
    this.expand = false,
    this.compact = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final LiquidButtonVariant variant;
  final Color? color;
  final bool expand;
  final bool compact;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final minH = compact ? 32.0 : (mobile ? 50.0 : 36.0);
    final accent = color ?? palette.blue;
    final enabled = onPressed != null && !busy;

    final fgColor = switch (variant) {
      LiquidButtonVariant.filled => Colors.white,
      LiquidButtonVariant.glass => color ?? palette.label,
      LiquidButtonVariant.plain => color ?? palette.blue,
    };

    final inner = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy) ...[
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: fgColor,
            ),
          ),
          const SizedBox(width: 8),
        ] else if (icon != null) ...[
          Icon(icon, size: mobile ? 18 : 15, color: fgColor),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: LiquidType.style(
              size: mobile ? 16 : 13,
              weight: FontWeight.w600,
              color: fgColor,
            ),
          ),
        ),
      ],
    );

    if (variant == LiquidButtonVariant.plain) {
      final plainBtn = MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onPressed : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minH),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(widthFactor: expand ? null : 1.0, heightFactor: 1.0, child: inner),
            ),
          ),
        ),
      );
      return enabled ? plainBtn : Opacity(opacity: 0.45, child: plainBtn);
    }

    final tint = variant == LiquidButtonVariant.filled
        ? accent.withValues(alpha: 0.85)
        : (palette.isDark
            ? const Color(0x662C2C34)
            : const Color(0xC8FFFFFF));

    final glassBtn = LiquidGlass(
      radius: 999,
      tint: tint,
      refraction: variant == LiquidButtonVariant.filled ? 0.35 : 0.55,
      chroma: variant == LiquidButtonVariant.filled ? 0.15 : 0.35,
      interactive: enabled,
      shadow: variant == LiquidButtonVariant.filled,
      onTap: enabled ? onPressed : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minH),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 13 : (mobile ? 20 : 16),
          ),
          child: Center(widthFactor: expand ? null : 1.0, heightFactor: 1.0, child: inner),
        ),
      ),
    );
    return enabled ? glassBtn : Opacity(opacity: 0.45, child: glassBtn);
  }
}

/// Circular Liquid Glass icon button (44px+ touch target on mobile, 32px on desktop).
class LiquidIconButton extends StatelessWidget {
  const LiquidIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.active = false,
    this.accent,
    this.size,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool active;
  final Color? accent;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final dim = size ?? (mobile ? 44.0 : 32.0);
    final activeCol = accent ?? palette.blue;

    final btn = LiquidGlass(
      width: dim,
      height: dim,
      radius: 999,
      tint: active
          ? activeCol.withValues(alpha: 0.85)
          : (palette.isDark
              ? const Color(0x662C2C34)
              : const Color(0xC8FFFFFF)),
      refraction: 0.55,
      chroma: 0.3,
      interactive: onPressed != null,
      shadow: false,
      onTap: onPressed,
      child: Center(
        child: Icon(
          icon,
          size: mobile ? 19 : 15,
          color: active ? Colors.white : palette.label,
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}
