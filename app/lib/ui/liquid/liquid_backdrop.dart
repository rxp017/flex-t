import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'liquid_tokens.dart';

/// Shared snapshot of the precomputed blurred wallpaper exposed to every `LiquidGlass` surface.
class LiquidBackdropData {
  const LiquidBackdropData({
    required this.blurred,
    required this.imageScale,
    required this.size,
    required this.brightness,
    required this.backdropKey,
    required this.version,
  });

  final ui.Image? blurred;
  final double imageScale;
  final Size size;
  final Brightness brightness;
  final GlobalKey backdropKey;
  final int version;

  RenderBox? get backdropBox {
    final obj = backdropKey.currentContext?.findRenderObject();
    return obj is RenderBox && obj.hasSize ? obj : null;
  }
}

/// Inherited scope giving every glass surface zero-allocation access to the blurred wallpaper.
class LiquidBackdropScope extends InheritedWidget {
  const LiquidBackdropScope({
    super.key,
    required this.data,
    required super.child,
  });

  final LiquidBackdropData data;

  static LiquidBackdropData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiquidBackdropScope>()?.data;

  static LiquidBackdropData of(BuildContext context) {
    final res = maybeOf(context);
    assert(res != null, 'No LiquidBackdrop found in widget tree');
    return res!;
  }

  @override
  bool updateShouldNotify(covariant LiquidBackdropScope oldWidget) =>
      oldWidget.data.version != data.version ||
      oldWidget.data.size != data.size ||
      oldWidget.data.brightness != data.brightness ||
      oldWidget.data.blurred != data.blurred;
}

/// Procedural Apple mesh-gradient wallpaper + precomputed raster `ui.Image`s:
/// - `_sharpImage` (0.5x scale) blitted in 1 draw call instead of 5 full-screen radial shaders/frame
/// - `_blurredImage` (0.25x scale, sigma 10) sampled by every `LiquidGlass` card (zero BackdropFilter)
class LiquidBackdrop extends StatefulWidget {
  const LiquidBackdrop({
    super.key,
    required this.child,
    this.brightness,
    this.fixedSize,
  });

  final Widget child;
  final Brightness? brightness;
  final Size? fixedSize;

  @override
  State<LiquidBackdrop> createState() => _LiquidBackdropState();
}

class _LiquidBackdropState extends State<LiquidBackdrop> {
  static const double _sharpScale = 0.5;
  static const double _blurScale = 0.25;

  final GlobalKey _backdropKey = GlobalKey();
  ui.Picture? _sharpPicture;
  ui.Image? _sharpImage;
  ui.Image? _blurredImage;
  Size _builtSize = Size.zero;
  Brightness? _builtBrightness;
  int _version = 0;
  int _genToken = 0;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _sharpPicture?.dispose();
    _sharpImage?.dispose();
    _blurredImage?.dispose();
    super.dispose();
  }

  void _ensureFor(Size size, Brightness brightness) {
    if (size.width < 2 || size.height < 2) return;
    final rounded =
        Size(size.width.roundToDouble(), size.height.roundToDouble());
    if (_builtSize == rounded &&
        _builtBrightness == brightness &&
        (_sharpImage != null || _sharpPicture != null)) {
      return;
    }

    // Build sharp Picture synchronously so frame 1 paints immediately
    _sharpPicture?.dispose();
    _sharpPicture = _recordWallpaper(rounded, brightness);
    _builtSize = rounded;
    _builtBrightness = brightness;

    final immediate = _blurredImage == null || widget.fixedSize != null;
    _debounce?.cancel();
    if (immediate) {
      unawaited(_bakeImages(rounded, brightness));
    } else {
      _debounce = Timer(const Duration(milliseconds: 150), () {
        unawaited(_bakeImages(rounded, brightness));
      });
    }
  }

  static ui.Picture _recordWallpaper(Size size, Brightness brightness) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Offset.zero & size);
    paintProceduralWallpaper(canvas, size, brightness);
    return recorder.endRecording();
  }

  static void paintProceduralWallpaper(
    Canvas canvas,
    Size size,
    Brightness brightness,
  ) {
    final rect = Offset.zero & size;
    final isDark = brightness == Brightness.dark;
    canvas.drawRect(
      rect,
      Paint()
        ..color = isDark ? const Color(0xFF05050B) : const Color(0xFFF2F2F7),
    );

    void blob(Offset normCenter, double radiusFrac, Color color, double alpha) {
      final center =
          Offset(size.width * normCenter.dx, size.height * normCenter.dy);
      final radius = math.max(size.width, size.height) * radiusFrac;
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.42),
            color.withValues(alpha: 0.0),
          ],
          const [0.0, 0.48, 1.0],
        );
      canvas.drawRect(rect, paint);
    }

    if (isDark) {
      // Rich Apple macOS/iOS dark obsidian mesh: indigo, purple, pink, faint teal
      blob(const Offset(0.14, 0.12), 0.62, const Color(0xFF5E5CE6), 0.34);
      blob(const Offset(0.84, 0.16), 0.56, const Color(0xFFBF5AF2), 0.26);
      blob(const Offset(0.76, 0.84), 0.58, const Color(0xFFFF375F), 0.22);
      blob(const Offset(0.22, 0.86), 0.52, const Color(0xFF64D2FF), 0.16);
      blob(const Offset(0.52, 0.48), 0.48, const Color(0xFF0A84FF), 0.12);
    } else {
      // Airy Apple light pastel mesh over #F2F2F7
      blob(const Offset(0.14, 0.10), 0.60, const Color(0xFF5856D6), 0.18);
      blob(const Offset(0.86, 0.14), 0.55, const Color(0xFF32ADE6), 0.17);
      blob(const Offset(0.80, 0.86), 0.56, const Color(0xFFFF2D55), 0.12);
      blob(const Offset(0.18, 0.88), 0.52, const Color(0xFFAF52DE), 0.12);
      blob(const Offset(0.50, 0.45), 0.46, const Color(0xFF007AFF), 0.08);
    }
  }

  Future<void> _bakeImages(Size size, Brightness brightness) async {
    final token = ++_genToken;
    final pic = _sharpPicture;
    if (pic == null) return;

    final sw = math.max(2, (size.width * _sharpScale).round());
    final sh = math.max(2, (size.height * _sharpScale).round());
    final bw = math.max(2, (size.width * _blurScale).round());
    final bh = math.max(2, (size.height * _blurScale).round());

    try {
      // 1. Pre-bake sharp wallpaper at 0.5x scale (1 GPU blit/frame instead of 5 radial shaders)
      final sharpRec = ui.PictureRecorder();
      final sharpCanvas =
          Canvas(sharpRec, Rect.fromLTWH(0, 0, sw.toDouble(), sh.toDouble()));
      sharpCanvas.scale(_sharpScale, _sharpScale);
      sharpCanvas.drawPicture(pic);
      final sharpScaledPic = sharpRec.endRecording();
      final sharpImg = await sharpScaledPic.toImage(sw, sh);
      sharpScaledPic.dispose();

      // 2. Pre-bake blurred wallpaper at 0.25x scale for LiquidGlass shader/lite sampling
      final blurRec = ui.PictureRecorder();
      final blurCanvas =
          Canvas(blurRec, Rect.fromLTWH(0, 0, bw.toDouble(), bh.toDouble()));
      blurCanvas.saveLayer(
        Rect.fromLTWH(0, 0, bw.toDouble(), bh.toDouble()),
        Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
      );
      blurCanvas.scale(_blurScale, _blurScale);
      blurCanvas.drawPicture(pic);
      blurCanvas.restore();
      final blurPic = blurRec.endRecording();
      final blurImg = await blurPic.toImage(bw, bh);
      blurPic.dispose();

      if (!mounted || token != _genToken) {
        sharpImg.dispose();
        blurImg.dispose();
        return;
      }

      final oldSharp = _sharpImage;
      final oldBlur = _blurredImage;
      setState(() {
        _sharpImage = sharpImg;
        _blurredImage = blurImg;
        _version++;
      });

      if (oldSharp != null || oldBlur != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          oldSharp?.dispose();
          oldBlur?.dispose();
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final brightness = widget.brightness ?? Theme.of(context).brightness;
    return LayoutBuilder(
      builder: (context, constraints) {
        final targetSize = widget.fixedSize ??
            Size(
              constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : MediaQuery.sizeOf(context).width,
              constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : MediaQuery.sizeOf(context).height,
            );
        _ensureFor(targetSize, brightness);

        final data = LiquidBackdropData(
          blurred: _blurredImage,
          imageScale: _blurScale,
          size: targetSize,
          brightness: brightness,
          backdropKey: _backdropKey,
          version: _version,
        );

        return LiquidBackdropScope(
          data: data,
          child: SizedBox(
            key: _backdropKey,
            width: widget.fixedSize?.width,
            height: widget.fixedSize?.height,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _PictureWallpaperPainter(
                        sharpImage: _sharpImage,
                        picture: _sharpPicture,
                        fallbackColor: LiquidPalette.forBrightness(brightness)
                            .wallpaperBase,
                      ),
                    ),
                  ),
                ),
                widget.child,
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PictureWallpaperPainter extends CustomPainter {
  const _PictureWallpaperPainter({
    required this.sharpImage,
    required this.picture,
    required this.fallbackColor,
  });

  final ui.Image? sharpImage;
  final ui.Picture? picture;
  final Color fallbackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final img = sharpImage;
    if (img != null) {
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.low,
      );
      return;
    }
    final pic = picture;
    if (pic != null) {
      canvas.drawPicture(pic);
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = fallbackColor);
    }
  }

  @override
  bool shouldRepaint(covariant _PictureWallpaperPainter old) =>
      old.sharpImage != sharpImage ||
      old.picture != picture ||
      old.fallbackColor != fallbackColor;
}
