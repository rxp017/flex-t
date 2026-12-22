import 'dart:collection';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show PipelineOwner;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'liquid_backdrop.dart';
import 'liquid_motion.dart';
import 'liquid_tokens.dart';

enum LiquidEffectsMode {
  auto('auto'),
  full('full'),
  reduced('reduced');

  const LiquidEffectsMode(this.value);
  final String value;

  static LiquidEffectsMode parse(String? raw) {
    return switch (raw) {
      'full' => LiquidEffectsMode.full,
      'reduced' => LiquidEffectsMode.reduced,
      _ => LiquidEffectsMode.auto,
    };
  }
}

/// Loads `shaders/liquid_glass.frag` once at startup (falls back gracefully to lite path).
abstract final class LiquidGlassShader {
  static ui.FragmentProgram? _program;
  static bool _attempted = false;
  static bool allowInTests = true;
  static String? lastError;

  static bool get isReady => _program != null;
  static ui.FragmentProgram? get program => _program;

  static Future<bool> warmUp() async {
    if (_attempted) return _program != null;
    _attempted = true;
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
      lastError = null;
      return true;
    } catch (e) {
      _program = null;
      lastError = e.toString();
      debugPrint('[FlexT Glass] FragmentShader unavailable, using lite glass: $e');
      return false;
    }
  }
}

/// Adaptive 120 FPS quality controller: monitors raster frame timings and drops to lite
/// automatically for the rest of the session if a low-end GPU struggles.
class LiquidQuality extends ChangeNotifier {
  LiquidQuality._();

  static final LiquidQuality instance = LiquidQuality._();

  LiquidEffectsMode _mode = LiquidEffectsMode.auto;
  bool _autoDemoted = false;
  bool _callbackRegistered = false;
  final ListQueue<double> _rasterMsWindow = ListQueue<double>(128);

  LiquidEffectsMode get mode => _mode;
  bool get autoDemoted => _autoDemoted;

  void startMonitoring() {
    if (_callbackRegistered) return;
    _callbackRegistered = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void setMode(LiquidEffectsMode next) {
    if (_mode == next) return;
    _mode = next;
    if (next == LiquidEffectsMode.full) {
      _autoDemoted = false;
    }
    notifyListeners();
  }

  bool useShaderFor(BuildContext context) {
    if (!LiquidGlassShader.isReady) return false;
    final mq = MediaQuery.maybeOf(context);
    if (mq != null && mq.disableAnimations) return false;
    return switch (_mode) {
      LiquidEffectsMode.reduced => false,
      LiquidEffectsMode.full => true,
      LiquidEffectsMode.auto => !_autoDemoted,
    };
  }

  void _onTimings(List<FrameTiming> timings) {
    if (_mode != LiquidEffectsMode.auto || _autoDemoted) return;
    for (final t in timings) {
      final ms = t.rasterDuration.inMicroseconds / 1000.0;
      _rasterMsWindow.addLast(ms);
      if (_rasterMsWindow.length > 120) {
        _rasterMsWindow.removeFirst();
      }
    }
    if (_rasterMsWindow.length < 120) return;

    var sum = 0.0;
    var slowCount = 0;
    for (final ms in _rasterMsWindow) {
      sum += ms;
      if (ms > 16.0) slowCount++;
    }
    final avg = sum / _rasterMsWindow.length;
    if (avg > 11.5 || slowCount > 18) {
      _autoDemoted = true;
      debugPrint(
        '[FlexT Quality] Auto-switched to lite glass (avg=${avg.toStringAsFixed(2)}ms, >16ms=$slowCount/120)',
      );
      notifyListeners();
    }
  }
}

/// Core Apple Liquid Glass surface: samples precomputed blurred wallpaper through
/// `shaders/liquid_glass.frag` (with edge lensing, chromatic aberration, Fresnel rim,
/// and interactive hover/press swell) or falls back cleanly to zero-BackdropFilter lite glass.
class LiquidGlass extends StatefulWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.radius = 22.0,
    this.tint,
    this.refraction = 0.6,
    this.chroma = 0.35,
    this.interactive = false,
    this.padding,
    this.shadow = true,
    this.border = true,
    this.onTap,
    this.width,
    this.height,
  });

  final Widget child;
  final double radius;
  final Color? tint;
  final double refraction;
  final double chroma;
  final bool interactive;
  final EdgeInsetsGeometry? padding;
  final bool shadow;
  final bool border;
  final VoidCallback? onTap;
  final double? width;
  final double? height;

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass>
    with TickerProviderStateMixin {
  AnimationController? _pressCtrl;
  Ticker? _hoverTicker;
  ScrollPosition? _scrollPosition;

  bool _hovering = false;
  Offset _lightTarget = const Offset(0.25, 0.0);
  Offset _lightCurrent = const Offset(0.25, 0.0);
  double _refractionBoost = 0.0;

  final ValueNotifier<LiquidGlassHoverState> _hoverNotifier =
      ValueNotifier<LiquidGlassHoverState>(
    const LiquidGlassHoverState(Offset(0.25, 0.0), 0.0),
  );

  @override
  void initState() {
    super.initState();
    if (widget.interactive || widget.onTap != null) {
      _pressCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
    }
    LiquidQuality.instance.addListener(_onQualityChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollPosition = Scrollable.maybeOf(context)?.position;
  }

  @override
  void didUpdateWidget(covariant LiquidGlass oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.interactive || widget.onTap != null) && _pressCtrl == null) {
      _pressCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
    }
  }

  void _onQualityChanged() {
    if (mounted) setState(() {});
  }

  void _ensureHoverTicker() {
    if (!LiquidMotion.ambientEnabled) return;
    _hoverTicker ??= createTicker(_onHoverTick);
    if (!_hoverTicker!.isActive) {
      _hoverTicker!.start();
    }
  }

  void _onHoverTick(Duration _) {
    final targetBoost = _hovering ? 0.15 : 0.0;
    final dx = _lightTarget.dx - _lightCurrent.dx;
    final dy = _lightTarget.dy - _lightCurrent.dy;
    final db = targetBoost - _refractionBoost;
    _lightCurrent = Offset(
      _lightCurrent.dx + dx * 0.18,
      _lightCurrent.dy + dy * 0.18,
    );
    _refractionBoost += db * 0.18;
    _hoverNotifier.value = LiquidGlassHoverState(_lightCurrent, _refractionBoost);

    if (!_hovering &&
        dx.abs() < 0.002 &&
        dy.abs() < 0.002 &&
        db.abs() < 0.002) {
      _lightCurrent = _lightTarget;
      _refractionBoost = 0.0;
      _hoverNotifier.value = LiquidGlassHoverState(_lightCurrent, 0.0);
      _hoverTicker?.stop();
    }
  }

  void _onPointerEnter(PointerEnterEvent ev) {
    if (!widget.interactive) return;
    _hovering = true;
    _updatePointerLight(ev.localPosition);
    _ensureHoverTicker();
  }

  void _onPointerHover(PointerHoverEvent ev) {
    if (!widget.interactive) return;
    _updatePointerLight(ev.localPosition);
    _ensureHoverTicker();
  }

  void _onPointerExit(PointerExitEvent _) {
    if (!widget.interactive) return;
    _hovering = false;
    _lightTarget = const Offset(0.25, 0.0);
    _ensureHoverTicker();
  }

  void _updatePointerLight(Offset local) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.isEmpty) return;
    _lightTarget = Offset(
      (local.dx / box.size.width).clamp(0.0, 1.0),
      (local.dy / box.size.height).clamp(0.0, 1.0),
    );
  }

  void _onTapDown(TapDownDetails _) {
    if (_pressCtrl == null) return;
    if (!kIsWeb && Platform.isAndroid) {
      HapticFeedback.selectionClick();
    }
    if (!LiquidMotion.shouldAnimate(context)) return;
    _pressCtrl!.animateWith(
      SpringSimulation(LiquidSpring.snappy, _pressCtrl!.value, 0.97, 0.0),
    );
  }

  void _onTapUpOrCancel() {
    if (_pressCtrl == null) return;
    if (!LiquidMotion.shouldAnimate(context)) {
      _pressCtrl!.value = 1.0;
      return;
    }
    _pressCtrl!.animateWith(
      SpringSimulation(LiquidSpring.bouncy, _pressCtrl!.value, 1.0, 0.0),
    );
  }

  @override
  void dispose() {
    LiquidQuality.instance.removeListener(_onQualityChanged);
    _hoverTicker?.dispose();
    _pressCtrl?.dispose();
    _hoverNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final scope = LiquidBackdropScope.maybeOf(context);
    final useShader = LiquidQuality.instance.useShaderFor(context) &&
        scope?.blurred != null;
    final effectiveTint = widget.tint ?? palette.cardTint;
    final borderRadius = BorderRadius.circular(widget.radius);

    Widget content = widget.padding != null
        ? Padding(padding: widget.padding!, child: widget.child)
        : widget.child;

    final foreground = widget.border
        ? DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(color: palette.hairline, width: 1.0),
            ),
            child: content,
          )
        : content;

    Widget glassStack = RepaintBoundary(
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          // 1. Hardware RRect shadow (10x faster than cubic RSuperellipse blur on Skia)
          if (widget.shadow)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  boxShadow: [
                    BoxShadow(
                      color: palette.shadowColor,
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
              ),
            ),

          // 2. Refractive glass fill (cached inside this single card RepaintBoundary)
          Positioned.fill(
            child: _LiquidGlassFill(
              scope: scope,
              scrollPosition: _scrollPosition,
              hoverNotifier: _hoverNotifier,
              radius: widget.radius,
              tint: effectiveTint,
              baseRefraction: widget.refraction,
              chroma: widget.chroma,
              isDark: palette.isDark,
              useShader: useShader,
            ),
          ),

          // 3. Hairline rim + child content
          foreground,
        ],
      ),
    );

    if (widget.width != null || widget.height != null) {
      glassStack = SizedBox(
        width: widget.width,
        height: widget.height,
        child: glassStack,
      );
    }

    if (widget.interactive || widget.onTap != null) {
      glassStack = MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        onEnter: _onPointerEnter,
        onHover: _onPointerHover,
        onExit: _onPointerExit,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _onTapDown,
          onTapUp: (_) => _onTapUpOrCancel(),
          onTapCancel: _onTapUpOrCancel,
          onTap: widget.onTap,
          child: _pressCtrl != null && LiquidMotion.ambientEnabled
              ? AnimatedBuilder(
                  animation: _pressCtrl!,
                  child: glassStack,
                  builder: (_, child) => Transform.scale(
                    scale: _pressCtrl!.value.clamp(0.92, 1.04),
                    child: child,
                  ),
                )
              : glassStack,
        ),
      );
    }

    return glassStack;
  }
}

class LiquidGlassHoverState {
  const LiquidGlassHoverState(this.light, this.refractionBoost);
  final Offset light;
  final double refractionBoost;
}

class _LiquidGlassFill extends LeafRenderObjectWidget {
  const _LiquidGlassFill({
    required this.scope,
    required this.scrollPosition,
    required this.hoverNotifier,
    required this.radius,
    required this.tint,
    required this.baseRefraction,
    required this.chroma,
    required this.isDark,
    required this.useShader,
  });

  final LiquidBackdropData? scope;
  final ScrollPosition? scrollPosition;
  final ValueListenable<LiquidGlassHoverState> hoverNotifier;
  final double radius;
  final Color tint;
  final double baseRefraction;
  final double chroma;
  final bool isDark;
  final bool useShader;

  @override
  RenderLiquidGlassFill createRenderObject(BuildContext context) =>
      RenderLiquidGlassFill(
        scope: scope,
        scrollPosition: scrollPosition,
        hoverNotifier: hoverNotifier,
        radius: radius,
        tint: tint,
        baseRefraction: baseRefraction,
        chroma: chroma,
        isDark: isDark,
        useShader: useShader,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderLiquidGlassFill renderObject,
  ) {
    renderObject
      ..scope = scope
      ..scrollPosition = scrollPosition
      ..hoverNotifier = hoverNotifier
      ..radius = radius
      ..tint = tint
      ..baseRefraction = baseRefraction
      ..chroma = chroma
      ..isDark = isDark
      ..useShader = useShader;
  }
}

/// Custom RenderBox painting only the refractive liquid glass fill (shader or lite path).
/// Subscribes directly to scroll/hover with zero widget rebuilds and viewport culling.
class RenderLiquidGlassFill extends RenderBox {
  RenderLiquidGlassFill({
    required LiquidBackdropData? scope,
    required ScrollPosition? scrollPosition,
    required ValueListenable<LiquidGlassHoverState> hoverNotifier,
    required double radius,
    required Color tint,
    required double baseRefraction,
    required double chroma,
    required bool isDark,
    required bool useShader,
  })  : _scope = scope,
        _scrollPosition = scrollPosition,
        _hoverNotifier = hoverNotifier,
        _radius = radius,
        _tint = tint,
        _baseRefraction = baseRefraction,
        _chroma = chroma,
        _isDark = isDark,
        _useShader = useShader;

  LiquidBackdropData? _scope;
  ScrollPosition? _scrollPosition;
  ValueListenable<LiquidGlassHoverState> _hoverNotifier;
  double _radius;
  Color _tint;
  double _baseRefraction;
  double _chroma;
  bool _isDark;
  bool _useShader;
  ui.FragmentShader? _shader;
  double _lastPaintedScrollOffset = double.nan;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scrollPosition?.isScrollingNotifier.addListener(_onScrollStateChanged);
    _hoverNotifier.addListener(_onHover);
  }

  @override
  void detach() {
    _scrollPosition?.isScrollingNotifier.removeListener(_onScrollStateChanged);
    _hoverNotifier.removeListener(_onHover);
    super.detach();
  }

  void _onHover() {
    if (attached) markNeedsPaint();
  }

  void _onScrollStateChanged() {
    // Keep GPU-cached card layer untouched during high-FPS scroll; refresh exact
    // backdrop UV cleanly as soon as scroll settles for visible cards only.
    if (!attached || !_useShader || !hasSize) return;
    final pos = _scrollPosition;
    if (pos == null || pos.isScrollingNotifier.value) return;
    if (_lastPaintedScrollOffset.isFinite &&
        (pos.pixels - _lastPaintedScrollOffset).abs() < 4.0) {
      return;
    }
    final box = _scope?.backdropBox;
    if (box != null && box.attached) {
      try {
        final origin = localToGlobal(Offset.zero, ancestor: box);
        final bh = box.size.height;
        if (origin.dy > bh + 32 || origin.dy + size.height < -32) {
          return;
        }
      } catch (_) {}
    }
    markNeedsPaint();
  }

  set scope(LiquidBackdropData? v) {
    if (_scope?.version == v?.version &&
        _scope?.blurred == v?.blurred &&
        _scope?.size == v?.size) {
      return;
    }
    _scope = v;
    markNeedsPaint();
  }

  set scrollPosition(ScrollPosition? v) {
    if (_scrollPosition == v) return;
    if (attached) {
      _scrollPosition?.isScrollingNotifier.removeListener(_onScrollStateChanged);
    }
    _scrollPosition = v;
    if (attached) {
      _scrollPosition?.isScrollingNotifier.addListener(_onScrollStateChanged);
    }
  }

  set hoverNotifier(ValueListenable<LiquidGlassHoverState> v) {
    if (_hoverNotifier == v) return;
    if (attached) _hoverNotifier.removeListener(_onHover);
    _hoverNotifier = v;
    if (attached) _hoverNotifier.addListener(_onHover);
  }

  set radius(double v) {
    if (_radius == v) return;
    _radius = v;
    markNeedsPaint();
  }

  set tint(Color v) {
    if (_tint == v) return;
    _tint = v;
    markNeedsPaint();
  }

  set baseRefraction(double v) {
    if (_baseRefraction == v) return;
    _baseRefraction = v;
    markNeedsPaint();
  }

  set chroma(double v) {
    if (_chroma == v) return;
    _chroma = v;
    markNeedsPaint();
  }

  set isDark(bool v) {
    if (_isDark == v) return;
    _isDark = v;
    markNeedsPaint();
  }

  set useShader(bool v) {
    if (_useShader == v) return;
    _useShader = v;
    markNeedsPaint();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.width < 1 || size.height < 1) return;
    _lastPaintedScrollOffset = _scrollPosition?.pixels ?? 0.0;
    final canvas = context.canvas;
    final scope = _scope;
    final blurred = scope?.blurred;

    Offset originInBackdrop = Offset.zero;
    Size backdropSize = scope?.size ?? size;
    if (scope != null) {
      final box = scope.backdropBox;
      if (box != null && box.attached) {
        try {
          originInBackdrop = localToGlobal(Offset.zero, ancestor: box);
          backdropSize = box.size;
        } catch (_) {}
      }
    }

    final effRadius = _radius.clamp(0.0, size.shortestSide / 2);
    final hover = _hoverNotifier.value;
    final effRefraction =
        (_baseRefraction + hover.refractionBoost).clamp(0.0, 1.0);

    // Shader path: SDF mask inside shader renders anti-aliased rounded corners with zero stencil clip
    if (_useShader && blurred != null && LiquidGlassShader.program != null) {
      _shader ??= LiquidGlassShader.program!.fragmentShader();
      final s = _shader!;
      s
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, originInBackdrop.dx)
        ..setFloat(3, originInBackdrop.dy)
        ..setFloat(4, backdropSize.width > 0 ? backdropSize.width : size.width)
        ..setFloat(5, backdropSize.height > 0 ? backdropSize.height : size.height)
        ..setFloat(6, effRadius)
        ..setFloat(7, effRefraction)
        ..setFloat(8, _chroma)
        ..setFloat(9, _tint.r)
        ..setFloat(10, _tint.g)
        ..setFloat(11, _tint.b)
        ..setFloat(12, _tint.a)
        ..setFloat(13, hover.light.dx)
        ..setFloat(14, hover.light.dy)
        ..setFloat(15, scope?.imageScale ?? 0.25)
        ..setFloat(16, _isDark ? 1.0 : 0.0)
        ..setImageSampler(0, blurred);

      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      canvas.drawRect(Offset.zero & size, Paint()..shader = s);
      canvas.restore();
      return;
    }

    // Lite path (zero BackdropFilter: hardware RRect clip + precomputed blurred wallpaper + tint + rim)
    final rect = offset & size;
    final rRect = RRect.fromRectAndRadius(rect, Radius.circular(effRadius));
    canvas.save();
    canvas.clipRRect(rRect);

    if (blurred != null && backdropSize.width > 0 && backdropSize.height > 0) {
      final scaleX = blurred.width / backdropSize.width;
      final scaleY = blurred.height / backdropSize.height;
      final src = Rect.fromLTWH(
        (originInBackdrop.dx * scaleX).clamp(0.0, blurred.width - 1.0),
        (originInBackdrop.dy * scaleY).clamp(0.0, blurred.height - 1.0),
        (size.width * scaleX).clamp(1.0, blurred.width.toDouble()),
        (size.height * scaleY).clamp(1.0, blurred.height.toDouble()),
      );
      canvas.drawImageRect(
        blurred,
        src,
        rect,
        Paint()..filterQuality = FilterQuality.low,
      );
    }

    // Glass tint overlay
    canvas.drawRect(rect, Paint()..color = _tint);

    // Subtle top specular highlight
    final specRect =
        Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height * 0.38);
    canvas.drawRect(
      specRect,
      Paint()
        ..shader = ui.Gradient.linear(
          specRect.topCenter,
          specRect.bottomCenter,
          [
            Colors.white.withValues(alpha: _isDark ? 0.09 : 0.35),
            Colors.white.withValues(alpha: 0.0),
          ],
        ),
    );

    // Subtle gradient rim stroke inside edge
    canvas.drawRRect(
      rRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomRight,
          [
            Colors.white.withValues(alpha: _isDark ? 0.24 : 0.72),
            Colors.white.withValues(alpha: _isDark ? 0.05 : 0.22),
          ],
        ),
    );
    canvas.restore();
  }
}
