import 'package:material_ui/material_ui.dart';

import 'liquid_glass.dart';
import 'liquid_motion.dart';
import 'liquid_tokens.dart';

/// Shows an Apple-style centered Liquid Glass alert dialog (bouncy 1.08 -> 1 scale + fade).
Future<T?> showLiquidDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  double maxWidth = 440,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'Dismiss',
    barrierColor: const Color(0x59000000),
    transitionDuration: LiquidMotion.ambientEnabled
        ? const Duration(milliseconds: 300)
        : Duration.zero,
    pageBuilder: (ctx, _, _) => SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: RepaintBoundary(
              child: Material(
                color: Colors.transparent,
                child: builder(ctx),
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, anim, _, child) {
      if (!LiquidMotion.ambientEnabled) return child;
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
      return FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.08, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Shows an Apple-style Liquid Glass sheet (bottom sheet with grabber on mobile,
/// sleek centered modal sheet on desktop).
Future<T?> showLiquidSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double desktopMaxWidth = 640,
  double desktopMaxHeight = 760,
}) {
  final mobile = MediaQuery.sizeOf(context).width < 600;
  if (!mobile) {
    return showLiquidDialog<T>(
      context: context,
      maxWidth: desktopMaxWidth,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: desktopMaxHeight),
        child: LiquidGlass(
          radius: 24,
          tint: LiquidPalette.of(ctx).elevatedTint,
          refraction: 0.65,
          chroma: 0.35,
          child: builder(ctx),
        ),
      ),
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x59000000),
    builder: (ctx) {
      final palette = LiquidPalette.of(ctx);
      final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
      return Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.90,
          ),
          child: LiquidGlass(
            radius: 28,
            tint: palette.elevatedTint,
            refraction: 0.7,
            chroma: 0.4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4.5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: palette.tertiaryLabel,
                  ),
                ),
                const SizedBox(height: 6),
                Flexible(child: builder(ctx)),
              ],
            ),
          ),
        ),
      );
    },
  );
}
