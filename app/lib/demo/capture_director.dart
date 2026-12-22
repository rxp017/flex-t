import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flex_core/flex_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../main.dart';
import '../state/app_controller.dart';
import '../sync/sync_config.dart';
import '../sync/sync_service.dart';
import '../ui/liquid/liquid.dart';
import '../ui/screens/share_modal.dart';
import '../viewer/viewer_controller.dart';
import '../viewer/viewer_shell.dart';
import 'demo_data.dart';

class _CaptureShot {
  const _CaptureShot({
    required this.filename,
    required this.size,
    required this.pixelRatio,
    required this.build,
    this.scrollOffset,
  });

  final String filename;
  final Size size;
  final double pixelRatio;
  final Widget Function(ScrollController scrollCtrl) build;
  final double? scrollOffset;
}

/// Automated screenshot director activated ONLY via
/// `--dart-define=FLEXT_DEMO=1 --dart-define=FLEXT_CAPTURE_DIR=<path>`.
/// Renders every view with the live Flutter GPU engine & GLSL Liquid Glass shader,
/// writes crisp PNGs to [outputDir], and exits cleanly.
class CaptureDirectorApp extends StatefulWidget {
  const CaptureDirectorApp({super.key, required this.outputDir});

  final String outputDir;

  @override
  State<CaptureDirectorApp> createState() => _CaptureDirectorAppState();
}

class _CaptureDirectorAppState extends State<CaptureDirectorApp> {
  final GlobalKey _boundaryKey = GlobalKey();
  final DateTime _refDate = DateTime(2026, 12, 22, 20, 30);

  late final Snapshot _snap;
  late final AppController _desktopDark;
  late final AppController _desktopLight;
  late final AppController _mobileDark;
  late final AppController _mobileLight;
  late final SyncService _sync;
  late final ViewerController _viewerDark;
  late final ViewerController _viewerLight;
  late final List<_CaptureShot> _shots;

  ScrollController _scrollCtrl = ScrollController();
  int _index = 0;

  @override
  void initState() {
    super.initState();
    LiquidMotion.ambientEnabled = false;
    LiquidQuality.instance.setMode(LiquidEffectsMode.full);

    _snap = buildDemoSnapshot();
    _desktopDark = AppController.forFixture(
      snapshot: _snap,
      themeMode: ThemeMode.dark,
      effects: LiquidEffectsMode.full,
    );
    _desktopLight = AppController.forFixture(
      snapshot: _snap,
      themeMode: ThemeMode.light,
      effects: LiquidEffectsMode.full,
    );
    _mobileDark = AppController.forFixture(
      snapshot: _snap,
      themeMode: ThemeMode.dark,
      effects: LiquidEffectsMode.full,
    );
    _mobileLight = AppController.forFixture(
      snapshot: _snap,
      themeMode: ThemeMode.light,
      effects: LiquidEffectsMode.full,
    );

    final demoKey =
        Uint8List.fromList(List<int>.generate(32, (i) => (i * 11 + 5) & 0xFF));
    _sync = SyncService.forFixture(
      pairing: PairingConfig(
        deviceId: '00000000-1111-4222-8333-444444444444',
        key: demoKey,
        lanIps: const ['192.168.1.42'],
        port: kLanPort,
        relayUrl: kDefaultRelayUrl,
        pcName: 'STUDIO-PC',
      ),
      lastPhoneFetchAt: _refDate.subtract(const Duration(minutes: 4)),
      lastRelayPushAt: _refDate.subtract(const Duration(minutes: 2)),
    );

    _viewerDark = ViewerController.forFixture(
      dashboardController: _mobileDark,
      state: ViewerState.ready,
      fetchedAt: _refDate.subtract(const Duration(minutes: 3)),
      via: 'wifi',
      pcName: 'STUDIO-PC',
    );
    _viewerLight = ViewerController.forFixture(
      dashboardController: _mobileLight,
      state: ViewerState.ready,
      fetchedAt: _refDate.subtract(const Duration(minutes: 3)),
      via: 'wifi',
      pcName: 'STUDIO-PC',
    );

    _shots = [
      _CaptureShot(
        filename: 'desktop-overview-dark.png',
        size: const Size(1440, 900),
        pixelRatio: 1.5,
        build: (sc) {
          _desktopDark.selectTab(NavTab.dashboard);
          return FlexApp(
            controller: _desktopDark,
            syncService: _sync,
            dashboardScrollController: sc,
            referenceToday: _refDate,
          );
        },
      ),
      _CaptureShot(
        filename: 'desktop-overview-light.png',
        size: const Size(1440, 900),
        pixelRatio: 1.5,
        build: (sc) {
          _desktopLight.selectTab(NavTab.dashboard);
          return FlexApp(
            controller: _desktopLight,
            syncService: _sync,
            dashboardScrollController: sc,
            referenceToday: _refDate,
          );
        },
      ),
      _CaptureShot(
        filename: 'desktop-overview-analytics.png',
        size: const Size(1440, 900),
        pixelRatio: 1.5,
        scrollOffset: 980,
        build: (sc) {
          _desktopDark.selectTab(NavTab.dashboard);
          return FlexApp(
            controller: _desktopDark,
            syncService: _sync,
            dashboardScrollController: sc,
            referenceToday: _refDate,
          );
        },
      ),
      _CaptureShot(
        filename: 'desktop-chats.png',
        size: const Size(1440, 900),
        pixelRatio: 1.5,
        build: (_) {
          _desktopDark.selectTab(NavTab.chats);
          return FlexApp(
            controller: _desktopDark,
            syncService: _sync,
            referenceToday: _refDate,
          );
        },
      ),
      _CaptureShot(
        filename: 'desktop-phone-sync.png',
        size: const Size(1440, 900),
        pixelRatio: 1.5,
        build: (_) {
          _desktopDark.selectTab(NavTab.phone);
          return FlexApp(
            controller: _desktopDark,
            syncService: _sync,
            referenceToday: _refDate,
          );
        },
      ),
      _CaptureShot(
        filename: 'desktop-settings.png',
        size: const Size(1440, 900),
        pixelRatio: 1.5,
        build: (_) {
          _desktopDark.selectTab(NavTab.settings);
          return FlexApp(
            controller: _desktopDark,
            syncService: _sync,
            referenceToday: _refDate,
          );
        },
      ),
      _CaptureShot(
        filename: 'mobile-summary-dark.png',
        size: const Size(412, 915),
        pixelRatio: 2.0,
        build: (_) => ViewerApp(
          controller: _viewerDark,
          referenceToday: _refDate,
          initialTab: 0,
        ),
      ),
      _CaptureShot(
        filename: 'mobile-summary-light.png',
        size: const Size(412, 915),
        pixelRatio: 2.0,
        build: (_) => ViewerApp(
          controller: _viewerLight,
          referenceToday: _refDate,
          initialTab: 0,
        ),
      ),
      _CaptureShot(
        filename: 'mobile-activity-dark.png',
        size: const Size(412, 915),
        pixelRatio: 2.0,
        build: (_) => ViewerApp(
          controller: _viewerDark,
          referenceToday: _refDate,
          initialTab: 1,
        ),
      ),
      _CaptureShot(
        filename: 'mobile-awards-dark.png',
        size: const Size(412, 915),
        pixelRatio: 2.0,
        build: (_) => ViewerApp(
          controller: _viewerDark,
          referenceToday: _refDate,
          initialTab: 3,
        ),
      ),
      _CaptureShot(
        filename: 'share-glass.png',
        size: const Size(1200, 675),
        pixelRatio: 1.5,
        build: (_) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: LiquidTheme.build(Brightness.dark),
          home: Scaffold(
            backgroundColor: Colors.black,
            body: GlassShareCard(
              profile: _snap.profile,
              view: _snap.viewFor('all'),
              referenceToday: _refDate,
            ),
          ),
        ),
      ),
    ];

    unawaited(_runSequence());
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _viewerDark.dispose();
    _viewerLight.dispose();
    _sync.dispose();
    _desktopDark.dispose();
    _desktopLight.dispose();
    _mobileDark.dispose();
    _mobileLight.dispose();
    super.dispose();
  }

  Future<void> _waitForFrames({int waitMs = 600}) async {
    await Future<void>.delayed(Duration(milliseconds: waitMs));
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> _runSequence() async {
    final outDir = Directory(widget.outputDir);
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }

    for (var i = 0; i < _shots.length; i++) {
      if (!mounted) return;
      final shot = _shots[i];
      _scrollCtrl.dispose();
      _scrollCtrl = ScrollController();
      setState(() => _index = i);

      await _waitForFrames(waitMs: 650);

      if (shot.scrollOffset != null && _scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(shot.scrollOffset!);
        await _waitForFrames(waitMs: 250);
      }

      final boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: shot.pixelRatio);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (data != null) {
          final outPath = p.join(outDir.path, shot.filename);
          await File(outPath).writeAsBytes(
            data.buffer.asUint8List(),
            flush: true,
          );
          debugPrint('[CaptureDirector] Saved $outPath (${data.lengthInBytes} B)');
        }
      }
    }

    debugPrint('[CaptureDirector] All ${_shots.length} screenshots captured.');
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    final shot = _shots[_index];
    return ColoredBox(
      color: Colors.black,
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: shot.size.width,
        maxWidth: shot.size.width,
        minHeight: shot.size.height,
        maxHeight: shot.size.height,
        child: MediaQuery(
          data: MediaQueryData(
            size: shot.size,
            devicePixelRatio: shot.pixelRatio,
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: RepaintBoundary(
              key: _boundaryKey,
              child: KeyedSubtree(
                key: ValueKey('shot_$_index'),
                child: SizedBox(
                  width: shot.size.width,
                  height: shot.size.height,
                  child: shot.build(_scrollCtrl),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
