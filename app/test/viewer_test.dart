import 'dart:io';
import 'dart:typed_data';

import 'package:flex_core/flex_core.dart';
import 'package:flex_t/demo/demo_data.dart';
import 'package:flex_t/state/app_controller.dart';
import 'package:flex_t/state/settings_store.dart';
import 'package:flex_t/sync/lan_server.dart';
import 'package:flex_t/sync/sync_service.dart';
import 'package:flex_t/sync/sync_store.dart';
import 'package:flex_t/viewer/viewer_controller.dart';
import 'package:flex_t/viewer/viewer_shell.dart';
import 'package:flex_t/viewer/viewer_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  testWidgets(
    'ViewerController pairs over in-process LanServer, shows 2.49B, and degrades to offline banner when server stops',
    (tester) async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final snap = buildDemoSnapshot();
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 7));
      final identity = SyncIdentity(
        deviceId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
        key: key,
        relayUrl: '',
        relayEnabled: false,
        createdAt: 1797900000,
      );

      late LanServer server;
      late Directory tmpDir;
      late String pairingUri;

      // All real socket/filesystem/crypto I/O runs inside runAsync outside FakeAsync.
      await tester.runAsync(() async {
        server = await LanServer.start(
          port: 0,
          bindAddress: InternetAddress.loopbackIPv4,
        );
        final channel = await CryptoEnvelope.deriveChannel(
          identity.key,
          identity.deviceId,
        );
        final sealed = await SyncService.buildSealedEnvelope(
          snapshot: snap,
          identity: identity,
          lanIps: const ['127.0.0.1'],
          port: server.actualPort,
          pcName: 'DEV-PC',
        );
        server.updateEnvelope(channel: channel, envelopeJson: sealed);
        tmpDir = await Directory.systemTemp.createTemp('flext_viewer_test_');
        pairingUri = PairingConfig(
          deviceId: identity.deviceId,
          key: key,
          lanIps: const ['127.0.0.1'],
          port: server.actualPort,
          relayUrl: '',
          pcName: 'DEV-PC',
        ).toUriString();
      });

      addTearDown(() async {
        await tester.runAsync(() async {
          await server.close();
          if (tmpDir.existsSync()) {
            tmpDir.deleteSync(recursive: true);
          }
        });
      });

      final store = ViewerStore(directoryOverride: tmpDir);
      final dashboard = AppController.viewer(
        settingsStore: SettingsStore(
          filePath: p.join(tmpDir.path, 'viewer_settings.json'),
        ),
      );
      final viewer = ViewerController(
        store: store,
        dashboardController: dashboard,
        autoInit: false,
      );
      addTearDown(() {
        viewer.dispose();
        dashboard.dispose();
      });

      await tester.pumpWidget(
        ViewerApp(
          controller: viewer,
          referenceToday: DateTime(2026, 12, 22, 20, 30),
        ),
      );
      await tester.pump();
      expect(find.text('Pair with your PC'), findsOneWidget);

      // Pair against in-process loopback LanServer
      await tester.runAsync(() async {
        final err = await viewer.pair(pairingUri);
        expect(err, isNull);
      });
      // Stop periodic polling timer so FakeAsync teardown stays clean
      viewer.stopForegroundPolling();
      await tester.pumpAndSettle();

      expect(viewer.state, ViewerState.ready);
      expect(viewer.via, 'wifi');
      expect(viewer.isOffline, isFalse);
      expect(dashboard.activeView.totals.tokens, 2486913507);
      expect(find.text('2,486,913,507 exact'), findsOneWidget);
      expect(find.textContaining('via Wi-Fi from DEV-PC'), findsOneWidget);
      expect(find.text('Offline — showing last sync'), findsNothing);

      // Stop LAN server and refresh again -> offline banner over cached data
      await tester.runAsync(() async {
        await server.close();
        await viewer.refresh();
      });
      await tester.pumpAndSettle();

      expect(viewer.state, ViewerState.ready);
      expect(viewer.isOffline, isTrue);
      expect(find.text('Offline — showing last sync'), findsOneWidget);
      expect(find.text('2,486,913,507 exact'), findsOneWidget);
    },
  );

  testWidgets('ViewerShell switches smoothly across all 4 LiquidTabBar tabs',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final snap = buildDemoSnapshot();
    final dash = AppController.forFixture(snapshot: snap);
    final viewer = ViewerController.forFixture(
      dashboardController: dash,
      state: ViewerState.ready,
      fetchedAt: DateTime(2026, 12, 22, 20, 27),
      via: 'wifi',
      pcName: 'STUDIO-PC',
    );
    addTearDown(() {
      viewer.dispose();
      dash.dispose();
    });

    await tester.pumpWidget(
      ViewerApp(
        controller: viewer,
        referenceToday: DateTime(2026, 12, 22, 20, 30),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2,486,913,507 exact'), findsOneWidget);

    await tester.tap(find.text('Activity').last);
    await tester.pumpAndSettle();
    expect(find.text('When You Code'), findsOneWidget);

    await tester.tap(find.text('Models').last);
    await tester.pumpAndSettle();
    expect(find.text('Token Mix'), findsOneWidget);

    await tester.tap(find.text('Awards').last);
    await tester.pumpAndSettle();
    expect(find.text('14 of 16 unlocked · Supernova tier'), findsOneWidget);

    await tester.tap(find.text('Summary').last);
    await tester.pumpAndSettle();
    expect(find.text('2,486,913,507 exact'), findsOneWidget);
  });
}
