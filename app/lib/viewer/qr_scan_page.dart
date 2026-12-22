import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../ui/liquid/liquid.dart';

/// Full-screen iOS Liquid Glass QR scanner used on Android/iOS to capture `flext://pair?...`.
class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key});

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
  final MobileScannerController _scannerController = MobileScannerController();
  bool _captured = false;
  bool _torchOn = false;

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  void _handleDetect(BarcodeCapture capture) {
    if (_captured) return;
    for (final barcode in capture.barcodes) {
      final raw = (barcode.rawValue ?? '').trim();
      if (raw.startsWith('flext://pair')) {
        _captured = true;
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _scannerController.toggleTorch();
      if (mounted) {
        setState(() => _torchOn = !_torchOn);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.dark;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _scannerController,
            onDetect: _handleDetect,
          ),
          // Continuous superellipse framing reticle
          Center(
            child: Container(
              width: 260,
              height: 260,
              decoration: ShapeDecoration(
                shape: LiquidSpace.squircle(
                  28,
                  side: BorderSide(color: palette.blue, width: 3),
                ),
                shadows: [
                  BoxShadow(
                    color: palette.blue.withValues(alpha: 0.35),
                    blurRadius: 24,
                  ),
                ],
              ),
            ),
          ),
          // Top controls & bottom Liquid Glass instruction capsule
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      LiquidIconButton(
                        icon: CupertinoIcons.xmark,
                        tooltip: 'Close scanner',
                        size: 46,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      LiquidIconButton(
                        icon: _torchOn
                            ? CupertinoIcons.bolt_fill
                            : CupertinoIcons.bolt_slash_fill,
                        tooltip: 'Toggle flashlight',
                        active: _torchOn,
                        accent: palette.yellow,
                        size: 46,
                        onPressed: _toggleTorch,
                      ),
                    ],
                  ),
                  const Spacer(),
                  LiquidGlass(
                    radius: 20,
                    tint: const Color(0xB814141C),
                    refraction: 0.55,
                    chroma: 0.25,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    child: Text(
                      'Point your camera at the QR code shown in Flex T. → Phone on your PC.',
                      textAlign: TextAlign.center,
                      style: LiquidType.style(
                        size: 13.5,
                        color: Colors.white,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
