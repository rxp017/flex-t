import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

/// macOS-style traffic light window controls (Close / Minimize / Zoom) for frameless Windows shell.
class LiquidTrafficLights extends StatefulWidget {
  const LiquidTrafficLights({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  State<LiquidTrafficLights> createState() => _LiquidTrafficLightsState();
}

class _LiquidTrafficLightsState extends State<LiquidTrafficLights>
    with WindowListener {
  bool _hovered = false;
  bool _focused = true;

  bool get _isWindows => !kIsWeb && Platform.isWindows;

  @override
  void initState() {
    super.initState();
    if (_isWindows) {
      try {
        windowManager.addListener(this);
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    if (_isWindows) {
      try {
        windowManager.removeListener(this);
      } catch (_) {}
    }
    super.dispose();
  }

  @override
  void onWindowFocus() {
    if (mounted) setState(() => _focused = true);
  }

  @override
  void onWindowBlur() {
    if (mounted) setState(() => _focused = false);
  }

  Future<void> _close() async {
    if (widget.onClose != null) {
      widget.onClose!();
      return;
    }
    if (_isWindows) {
      try {
        await windowManager.close();
      } catch (_) {}
    }
  }

  Future<void> _minimize() async {
    if (_isWindows) {
      try {
        await windowManager.minimize();
      } catch (_) {}
    }
  }

  Future<void> _toggleMaximize() async {
    if (_isWindows) {
      try {
        if (await windowManager.isMaximized()) {
          await windowManager.unmaximize();
        } else {
          await windowManager.maximize();
        }
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final inactiveColor =
        isDark ? const Color(0x3DFFFFFF) : const Color(0x2E000000);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _TrafficDot(
            color: (_focused || _hovered)
                ? const Color(0xFFFF5F57)
                : inactiveColor,
            glyph: _TrafficGlyph.close,
            showGlyph: _hovered,
            tooltip: 'Close',
            onTap: _close,
          ),
          const SizedBox(width: 8),
          _TrafficDot(
            color: (_focused || _hovered)
                ? const Color(0xFFFEBC2E)
                : inactiveColor,
            glyph: _TrafficGlyph.minimize,
            showGlyph: _hovered,
            tooltip: 'Minimize',
            onTap: _minimize,
          ),
          const SizedBox(width: 8),
          _TrafficDot(
            color: (_focused || _hovered)
                ? const Color(0xFF28C840)
                : inactiveColor,
            glyph: _TrafficGlyph.zoom,
            showGlyph: _hovered,
            tooltip: 'Zoom',
            onTap: _toggleMaximize,
          ),
        ],
      ),
    );
  }
}

enum _TrafficGlyph { close, minimize, zoom }

class _TrafficDot extends StatelessWidget {
  const _TrafficDot({
    required this.color,
    required this.glyph,
    required this.showGlyph,
    required this.tooltip,
    required this.onTap,
  });

  final Color color;
  final _TrafficGlyph glyph;
  final bool showGlyph;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(
                color: Colors.black.withValues(alpha: 0.16),
                width: 0.5,
              ),
            ),
            child: showGlyph
                ? CustomPaint(painter: _GlyphPainter(glyph))
                : null,
          ),
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph);
  final _TrafficGlyph glyph;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xB3000000)
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;
    final c = size.center(Offset.zero);
    const r = 2.6;
    switch (glyph) {
      case _TrafficGlyph.close:
        canvas.drawLine(Offset(c.dx - r, c.dy - r), Offset(c.dx + r, c.dy + r), p);
        canvas.drawLine(Offset(c.dx + r, c.dy - r), Offset(c.dx - r, c.dy + r), p);
      case _TrafficGlyph.minimize:
        canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), p);
      case _TrafficGlyph.zoom:
        canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), p);
        canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), p);
    }
  }

  @override
  bool shouldRepaint(covariant _GlyphPainter old) => old.glyph != glyph;
}
