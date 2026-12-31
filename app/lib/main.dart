import 'dart:async';
import 'dart:io';

import 'package:flex_core/flex_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'demo/capture_director.dart';
import 'demo/demo_data.dart';
import 'state/app_controller.dart';
import 'state/tray_window_service.dart';
import 'sync/sync_config.dart';
import 'sync/sync_service.dart';
import 'sync/web_bridge_server.dart';
import 'ui/liquid/liquid.dart';
import 'ui/shell/desktop_shell.dart';
import 'viewer/viewer_controller.dart';
import 'viewer/viewer_shell.dart';

const String kFlextMode = String.fromEnvironment('FLEXT_MODE');
const String _kFlextDemoRaw = String.fromEnvironment('FLEXT_DEMO');
const String kFlextCaptureDir = String.fromEnvironment('FLEXT_CAPTURE_DIR');

bool get kFlextDemo =>
    _kFlextDemoRaw == '1' || _kFlextDemoRaw.toLowerCase() == 'true';

bool get _isViewerMode =>
    kFlextMode == 'viewer' || (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiquidGlassShader.warmUp();
  LiquidQuality.instance.startMonitoring();

  if (kFlextDemo && kFlextCaptureDir.isNotEmpty) {
    final trayService = TrayWindowService();
    await trayService.initWindow();
    runApp(const CaptureDirectorApp(outputDir: kFlextCaptureDir));
    return;
  }

  if (_isViewerMode) {
    if (!kIsWeb && Platform.isWindows) {
      try {
        await windowManager.ensureInitialized();
        const opts = WindowOptions(
          size: Size(412, 915),
          minimumSize: Size(360, 640),
          center: true,
          title: 'Flex T. (Viewer)',
          backgroundColor: Color(0xFF000000),
          titleBarStyle: TitleBarStyle.hidden,
          windowButtonVisibility: false,
        );
        await windowManager.waitUntilReadyToShow(opts, () async {
          await windowManager.show();
          await windowManager.focus();
        });
      } catch (_) {}
    }

    final viewerController = await ViewerController.createDefault();
    runApp(ViewerApp(controller: viewerController));
    return;
  }

  final trayService = TrayWindowService();
  await trayService.initWindow();

  if (kFlextDemo) {
    final demoSnap = buildDemoSnapshot();
    final refDate = DateTime(2026, 12, 22, 20, 30);
    final controller = AppController.forFixture(snapshot: demoSnap);
    final demoKey =
        Uint8List.fromList(List<int>.generate(32, (i) => (i * 11 + 5) & 0xFF));
    final syncService = SyncService.forFixture(
      pairing: PairingConfig(
        deviceId: '00000000-1111-4222-8333-444444444444',
        key: demoKey,
        lanIps: const ['192.168.1.42'],
        port: kLanPort,
        relayUrl: kDefaultRelayUrl,
        pcName: 'STUDIO-PC',
      ),
      lastPhoneFetchAt: refDate.subtract(const Duration(minutes: 4)),
      lastRelayPushAt: refDate.subtract(const Duration(minutes: 2)),
    );
    runApp(
      FlexApp(
        controller: controller,
        syncService: syncService,
        referenceToday: refDate,
      ),
    );
    return;
  }

  final controller = AppController(trayService: trayService);
  final syncService = SyncService();
  WebBridgeServer? webBridge;
  try {
    webBridge = await WebBridgeServer.start(
      onIngested: () => unawaited(controller.rescanNow()),
    );
  } catch (e) {
    debugPrint('[FlexT WebBridge] Failed to start loopback bridge: $e');
  }
  Future<void> prepareForUpdateExit() async {
    await Future.wait([
      if (webBridge != null) webBridge.close().catchError((_) {}),
      Future<void>.sync(() => syncService.dispose()).catchError((_) {}),
      trayService.prepareForExit().catchError((_) {}),
      controller.prepareForUpdateExit().catchError((_) {}),
    ]).timeout(const Duration(seconds: 2), onTimeout: () => const []);
  }

  trayService.setOnBeforeQuit(() async {
    await webBridge?.close();
    await syncService.pushBeforeQuit();
  });
  unawaited(syncService.attach(controller));
  runApp(
    FlexApp(
      controller: controller,
      syncService: syncService,
      webBridgeServer: webBridge,
      onBeforeUpdateExit: prepareForUpdateExit,
    ),
  );
}

class FlexApp extends StatelessWidget {
  const FlexApp({
    super.key,
    required this.controller,
    this.syncService,
    this.webBridgeServer,
    this.onBeforeUpdateExit,
    this.dashboardScrollController,
    this.referenceToday,
  });

  final AppController controller;
  final SyncService? syncService;
  final WebBridgeServer? webBridgeServer;
  final Future<void> Function()? onBeforeUpdateExit;
  final ScrollController? dashboardScrollController;
  final DateTime? referenceToday;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'Flex T.',
          debugShowCheckedModeBanner: false,
          theme: LiquidTheme.build(Brightness.light),
          darkTheme: LiquidTheme.build(Brightness.dark),
          themeMode: controller.themeMode,
          scrollBehavior: const LiquidScrollBehavior(),
          builder: (context, child) => LiquidBackdrop(
            child: child ?? const SizedBox.shrink(),
          ),
          home: DesktopShell(
            controller: controller,
            syncService: syncService,
            webBridgeServer: webBridgeServer,
            onBeforeUpdateExit: onBeforeUpdateExit,
            dashboardScrollController: dashboardScrollController,
            referenceToday: referenceToday,
          ),
        );
      },
    );
  }
}
