import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flex_t/demo/demo_data.dart';
import 'package:flex_t/main.dart';
import 'package:flex_t/state/app_controller.dart';
import 'package:flex_t/update/update_service.dart';
import 'package:flex_t/viewer/viewer_controller.dart';
import 'package:flex_t/viewer/viewer_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  group('UpdateService version comparison & GitHub Release checks', () {
    test('compares semantic versions accurately', () {
      expect(UpdateService.isNewerVersion('v0.2.1', '0.2.0'), isTrue);
      expect(UpdateService.isNewerVersion('v0.3.0', '0.2.0'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.0', '0.9.9'), isTrue);
      expect(UpdateService.isNewerVersion('v0.2.0', '0.2.0'), isFalse);
      expect(UpdateService.isNewerVersion('0.2.0+2', '0.2.0'), isFalse);
      expect(UpdateService.isNewerVersion('v0.1.9', '0.2.0'), isFalse);
    });

    test('parses GitHub Releases API JSON response over loopback HTTP', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) {
        if (req.uri.path == '/repos/rxp017/flex-t/releases/latest') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'tag_name': 'v0.3.0',
                'name': 'Flex T. v0.3.0',
                'body': '- Faster startup\n- New dark wallpaper',
                'html_url': 'https://github.com/rxp017/flex-t/releases/tag/v0.3.0',
                'assets': [
                  {
                    'name': 'FlexT-windows-x64.zip',
                    'browser_download_url':
                        'https://example.test/FlexT-windows-x64.zip',
                    'size': 15500000,
                  },
                  {
                    'name': 'FlexT-Setup-x64.exe',
                    'browser_download_url':
                        'https://example.test/FlexT-Setup-x64.exe',
                    'size': 12600000,
                  },
                  {
                    'name': 'FlexT-android.apk',
                    'browser_download_url':
                        'https://example.test/FlexT-android.apk',
                    'size': 76300000,
                  },
                ],
              }),
            );
          req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.notFound;
        req.response.close();
      });

      final base = 'http://127.0.0.1:${server.port}';
      final svc = UpdateService(
        currentVersion: '0.2.0',
        apiBaseUrl: base,
        webBaseUrl: base,
      );
      addTearDown(svc.dispose);

      final found = await svc.checkForUpdates(manual: true);
      expect(found, isNotNull);
      expect(found!.version, '0.3.0');
      expect(found.windowsZipUrl, 'https://example.test/FlexT-windows-x64.zip');
      expect(found.windowsZipSize, 15500000);
      expect(found.androidApkUrl, 'https://example.test/FlexT-android.apk');
      expect(found.notes, contains('Faster startup'));
      expect(svc.showBanner, isTrue);
    });

    test('falls back to 302 releases/latest redirect when GitHub API is rate-limited', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) {
        if (req.uri.path == '/repos/rxp017/flex-t/releases/latest') {
          req.response
            ..statusCode = HttpStatus.forbidden
            ..write('{"message":"API rate limit exceeded"}');
          req.response.close();
          return;
        }
        if (req.uri.path == '/rxp017/flex-t/releases/latest') {
          req.response
            ..statusCode = HttpStatus.found
            ..headers.set(
              HttpHeaders.locationHeader,
              'http://127.0.0.1:${server.port}/rxp017/flex-t/releases/tag/v0.4.0',
            );
          req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.notFound;
        req.response.close();
      });

      final base = 'http://127.0.0.1:${server.port}';
      final svc = UpdateService(
        currentVersion: '0.2.0',
        apiBaseUrl: base,
        webBaseUrl: base,
      );
      addTearDown(svc.dispose);

      final found = await svc.checkForUpdates();
      expect(found, isNotNull);
      expect(found!.version, '0.4.0');
      expect(
        found.windowsZipUrl,
        '$base/rxp017/flex-t/releases/download/v0.4.0/FlexT-windows-x64.zip',
      );
      expect(
        found.androidApkUrl,
        '$base/rxp017/flex-t/releases/download/v0.4.0/FlexT-android.apk',
      );
    });

    test('extractZipSafe and Windows robocopy portable updater script replace root and nested files cleanly', () async {
      final tmp = Directory.systemTemp.createTempSync('flext_updater_e2e_');
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });

      final appDir = Directory(p.join(tmp.path, 'app'))..createSync(recursive: true);
      final oldNested = File(p.join(appDir.path, 'data', 'flutter_assets', 'version.txt'));
      oldNested.parent.createSync(recursive: true);
      oldNested.writeAsStringSync('0.3.0');
      File(p.join(appDir.path, 'FlexT.exe')).writeAsStringSync('OLD_BIN');

      // Build a real ZIP containing FlexT/ root + nested asset + path-traversal entry (must be ignored!)
      final archive = Archive()
        ..addFile(ArchiveFile.string('FlexT/FlexT.exe', 'NEW_BIN_0_4_0'))
        ..addFile(ArchiveFile.string('FlexT/data/flutter_assets/version.txt', '0.4.0'))
        ..addFile(ArchiveFile.string('../evil.txt', 'SHOULD_NOT_ESCAPE'));
      final zipBytes = ZipEncoder().encode(archive);
      final stageDir = Directory(p.join(tmp.path, 'stage'))..createSync(recursive: true);
      final zipFile = File(p.join(stageDir.path, 'FlexT-windows-x64.zip'))
        ..writeAsBytesSync(zipBytes);
      final extractedDir = Directory(p.join(stageDir.path, 'extracted'));

      await UpdateService.extractZipSafe(zipFile.path, extractedDir.path);
      expect(File(p.join(extractedDir.path, 'FlexT', 'FlexT.exe')).readAsStringSync(), 'NEW_BIN_0_4_0');
      expect(File(p.join(stageDir.path, 'evil.txt')).existsSync(), isFalse);

      if (Platform.isWindows) {
        final logFile = p.join(tmp.path, 'update.log');
        final scriptFile = File(p.join(tmp.path, 'apply_test.cmd'));
        scriptFile.writeAsStringSync(
          UpdateService.buildWindowsPortableUpdateCmd(
            appPid: 999999, // non-existent PID -> proceeds straight to robocopy
            sourceDir: p.join(extractedDir.path, 'FlexT'),
            appDir: appDir.path,
            targetExe: p.join(appDir.path, 'FlexT.exe'),
            stageDir: stageDir.path,
            logFile: logFile,
          ),
        );

        final res = await Process.run(
          'cmd.exe',
          ['/d', '/c', scriptFile.path],
          environment: {'FLEXT_SKIP_RELAUNCH': '1'},
        );
        expect(res.exitCode, 0, reason: 'cmd exited ${res.exitCode}: ${res.stderr}');
        expect(File(p.join(appDir.path, 'FlexT.exe')).readAsStringSync(), 'NEW_BIN_0_4_0');
        expect(oldNested.readAsStringSync(), '0.4.0');
        expect(File(logFile).existsSync(), isTrue);
      }
    });
  });

  group('Update UI notifications (Desktop & Mobile)', () {
    const sampleUpdate = ReleaseUpdateInfo(
      version: '0.3.0',
      tagName: 'v0.3.0',
      title: 'Flex T. v0.3.0',
      notes: '- Improved Liquid Glass shaders\n- Faster sync',
      releasePageUrl: 'https://github.com/rxp017/flex-t/releases/tag/v0.3.0',
      windowsZipUrl:
          'https://github.com/rxp017/flex-t/releases/download/v0.3.0/FlexT-windows-x64.zip',
      windowsSetupUrl:
          'https://github.com/rxp017/flex-t/releases/download/v0.3.0/FlexT-Setup-x64.exe',
      androidApkUrl:
          'https://github.com/rxp017/flex-t/releases/download/v0.3.0/FlexT-android.apk',
    );

    testWidgets('DesktopShell shows Update toolbar pill, toast, and opens UpdateModal',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final updater = UpdateService(
        currentVersion: '0.2.0',
        initialAvailableUpdate: sampleUpdate,
      );
      final ctrl = AppController.forFixture(
        snapshot: buildDemoSnapshot(),
        updateService: updater,
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(
          controller: ctrl,
          referenceToday: DateTime(2026, 12, 22, 20, 30),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Update v0.3.0'), findsOneWidget);
      expect(find.text('Update v0.3.0 Available'), findsOneWidget);

      await tester.tap(find.text('Update v0.3.0'));
      await tester.pumpAndSettle();

      expect(find.text('Flex T. v0.3.0 is Ready'), findsOneWidget);
      expect(find.textContaining('Improved Liquid Glass shaders'), findsOneWidget);
    });

    testWidgets('ViewerShell shows Mobile update banner and opens UpdateModal',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final updater = UpdateService(
        currentVersion: '0.2.0',
        initialAvailableUpdate: sampleUpdate,
      );
      final dash = AppController.forFixture(
        snapshot: buildDemoSnapshot(),
        updateService: updater,
      );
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

      expect(find.text('Update v0.3.0 Available'), findsOneWidget);

      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();

      expect(find.text('Flex T. v0.3.0 is Ready'), findsOneWidget);
      expect(find.textContaining('Improved Liquid Glass shaders'), findsOneWidget);
    });
  });
}
