import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'liquid_tokens.dart';

/// Native Windows 11-style top-right window caption buttons (Minimize, Maximize/Restore, Close)
/// pinned flush to the top-right corner of the frameless Liquid Glass window.
class LiquidWindowControls extends StatefulWidget {
  const LiquidWindowControls({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  State<LiquidWindowControls> createState() => _LiquidWindowControlsState();
}

class _LiquidWindowControlsState extends State<LiquidWindowControls>
    with WindowListener {
  bool _isMaximized = false;

  bool get _isWindows => !kIsWeb && Platform.isWindows;

  @override
  void initState() {
    super.initState();
    if (_isWindows) {
      try {
        windowManager.addListener(this);
      } catch (_) {}
      _syncMaximizedState();
    }
  }

  Future<void> _syncMaximizedState() async {
    try {
      final v = await windowManager.isMaximized();
      if (mounted && v != _isMaximized) {
        setState(() => _isMaximized = v);
      }
    } catch (_) {}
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
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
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

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final hoverBg = palette.isDark
        ? const Color(0x18FFFFFF)
        : const Color(0x12000000);
    final iconColor = palette.secondaryLabel;
    final hoverIconColor = palette.label;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CaptionButton(
          tooltip: 'Minimize',
          glyph: _CaptionGlyph.minimize,
          hoverBg: hoverBg,
          iconColor: iconColor,
          hoverIconColor: hoverIconColor,
          onTap: _minimize,
        ),
        _CaptionButton(
          tooltip: _isMaximized ? 'Restore' : 'Maximize',
          glyph: _isMaximized ? _CaptionGlyph.restore : _CaptionGlyph.maximize,
          hoverBg: hoverBg,
          iconColor: iconColor,
          hoverIconColor: hoverIconColor,
          onTap: _toggleMaximize,
        ),
        _CaptionButton(
          tooltip: 'Close',
          glyph: _CaptionGlyph.close,
          hoverBg: const Color(0xFFE81123),
          iconColor: iconColor,
          hoverIconColor: Colors.white,
          onTap: _close,
        ),
      ],
    );
  }
}

enum _CaptionGlyph { minimize, maximize, restore, close }

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.tooltip,
    required this.glyph,
    required this.hoverBg,
    required this.iconColor,
    required this.hoverIconColor,
    required this.onTap,
  });

  final String tooltip;
  final _CaptionGlyph glyph;
  final Color hoverBg;
  final Color iconColor;
  final Color hoverIconColor;
  final VoidCallback onTap;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 46,
            height: 36,
            color: _hovered ? widget.hoverBg : Colors.transparent,
            alignment: Alignment.center,
            child: CustomPaint(
              size: const Size(11, 11),
              painter: _CaptionGlyphPainter(
                glyph: widget.glyph,
                color: _hovered ? widget.hoverIconColor : widget.iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionGlyphPainter extends CustomPainter {
  const _CaptionGlyphPainter({required this.glyph, required this.color});

  final _CaptionGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.miter;

    switch (glyph) {
      case _CaptionGlyph.minimize:
        final y = size.height / 2 + 0.5;
        canvas.drawLine(Offset(0.5, y), Offset(size.width - 0.5, y), p);
      case _CaptionGlyph.maximize:
        canvas.drawRect(
          Rect.fromLTWH(1.0, 1.0, size.width - 2.0, size.height - 2.0),
          p,
        );
      case _CaptionGlyph.restore:
        // Front square (bottom-left)
        const s = 7.5;
        canvas.drawRect(Rect.fromLTWH(0.8, size.height - s - 0.8, s, s), p);
        // Back overlapping top-right L-corner
        final backPath = Path()
          ..moveTo(2.8, size.height - s - 0.8)
          ..lineTo(2.8, 0.8)
          ..lineTo(size.width - 0.8, 0.8)
          ..lineTo(size.width - 0.8, size.height - 2.8)
          ..lineTo(0.8 + s, size.height - 2.8);
        canvas.drawPath(backPath, p);
      case _CaptionGlyph.close:
        canvas.drawLine(
          const Offset(1.0, 1.0),
          Offset(size.width - 1.0, size.height - 1.0),
          p,
        );
        canvas.drawLine(
          Offset(size.width - 1.0, 1.0),
          Offset(1.0, size.height - 1.0),
          p,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _CaptionGlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
