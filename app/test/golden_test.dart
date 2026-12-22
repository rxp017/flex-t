@Tags(['golden'])
library;

import 'dart:typed_data';

import 'package:flex_core/flex_core.dart';
import 'package:flex_t/demo/demo_data.dart';
import 'package:flex_t/main.dart';
import 'package:flex_t/state/app_controller.dart';
import 'package:flex_t/state/settings_store.dart';
import 'package:flex_t/sync/sync_config.dart';
import 'package:flex_t/sync/sync_service.dart';
import 'package:flex_t/ui/liquid/liquid.dart';
import 'package:flex_t/ui/screens/share_modal.dart';
import 'package:flex_t/viewer/viewer_controller.dart';
import 'package:flex_t/viewer/viewer_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final DateTime _refToday = DateTime(2026, 12, 22, 20, 30);
final Uint8List _dummyKey =
    Uint8List.fromList(List<int>.generate(32, (i) => (i * 7 + 3) & 0xFF));

Future<void> _setSurface(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _pumpGlass(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 90)),
  );
  await tester.pumpAndSettle();
}

SyncService _fixtureSync() => SyncService.forFixture(
      pairing: PairingConfig(
        deviceId: '00000000-1111-4222-8333-444444444444',
        key: _dummyKey,
        lanIps: const ['192.168.1.42'],
        port: kLanPort,
        relayUrl: kDefaultRelayUrl,
        pcName: 'STUDIO-PC',
      ),
      lastPhoneFetchAt: _refToday.subtract(const Duration(minutes: 4)),
      lastRelayPushAt: _refToday.subtract(const Duration(minutes: 2)),
    );

void main() {
  final snap = buildDemoSnapshot();

  group('Desktop, Mobile & Share Goldens (Apple Liquid Glass)', () {
    testWidgets('desktop overview top dark 1440x900', (tester) async {
      debugPrint(
        '[GoldenCheck] LiquidGlassShader.isReady=${LiquidGlassShader.isReady} '
        'lastError=${LiquidGlassShader.lastError}',
      );
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(snapshot: snap);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(controller: ctrl, referenceToday: _refToday),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_overview_top.png'),
      );
    });

    testWidgets('desktop overview lower dark 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final ctrl = AppController.forFixture(snapshot: snap);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(
          controller: ctrl,
          dashboardScrollController: scroll,
          referenceToday: _refToday,
        ),
      );
      await _pumpGlass(tester);
      scroll.jumpTo(1060);
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_overview_lower.png'),
      );
    });

    testWidgets('desktop chats dark 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        initialTab: NavTab.chats,
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(controller: ctrl, referenceToday: _refToday),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_chats.png'),
      );
    });

    testWidgets('desktop sources dark 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        initialTab: NavTab.plugins,
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(controller: ctrl, referenceToday: _refToday),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_sources.png'),
      );
    });

    testWidgets('desktop phone hidden QR dark 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        initialTab: NavTab.phone,
      );
      final sync = _fixtureSync();
      addTearDown(() {
        sync.dispose();
        ctrl.dispose();
      });

      await tester.pumpWidget(
        FlexApp(
          controller: ctrl,
          syncService: sync,
          referenceToday: _refToday,
        ),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_phone_hidden.png'),
      );
    });

    testWidgets('desktop phone revealed QR dark 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        initialTab: NavTab.phone,
      );
      final sync = _fixtureSync();
      addTearDown(() {
        sync.dispose();
        ctrl.dispose();
      });

      await tester.pumpWidget(
        FlexApp(
          controller: ctrl,
          syncService: sync,
          referenceToday: _refToday,
        ),
      );
      await _pumpGlass(tester);

      await tester.tap(find.text('Reveal QR'));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_phone_revealed.png'),
      );
    });

    testWidgets('desktop settings dark 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        initialTab: NavTab.settings,
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(controller: ctrl, referenceToday: _refToday),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_settings.png'),
      );
    });

    testWidgets('desktop onboarding step 1 dark 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        settings: AppSettingsData(
          profile: snap.profile,
          onboardingDone: false,
          enabledSources: const {'antigravity', 'codex', 'claude_code'},
        ),
        showOnboarding: true,
        onboardingStep: OnboardingStep.configure,
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(controller: ctrl, referenceToday: _refToday),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_onboarding_step1.png'),
      );
    });

    testWidgets('desktop onboarding indexing dark 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        settings: AppSettingsData(
          profile: snap.profile,
          onboardingDone: false,
          enabledSources: const {'antigravity', 'codex', 'claude_code'},
        ),
        showOnboarding: true,
        onboardingStep: OnboardingStep.indexing,
        progressMap: const {
          'antigravity': ScanProgressEvent(
            sourceId: 'antigravity',
            done: 64,
            total: 64,
            detail: 'Done',
          ),
          'codex': ScanProgressEvent(
            sourceId: 'codex',
            done: 58,
            total: 78,
            detail: 'rollout-2026-12-20.jsonl.zst',
          ),
          'claude_code': ScanProgressEvent(
            sourceId: 'claude_code',
            done: 18,
            total: 24,
            detail: 'session-api-rate-limiter.jsonl',
          ),
        },
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(controller: ctrl, referenceToday: _refToday),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 90)),
      );
      await tester.pump(const Duration(milliseconds: 300));

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_onboarding_indexing.png'),
      );
    });

    testWidgets('desktop account swap prompt dark 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        prompts: const [
          AccountPrompt(
            source: 'codex',
            account: AccountInfo(
              source: 'codex',
              accountKey: 'codex:demo-side',
              label: 'side-project@example.com',
              email: 'side-project@example.com',
              status: AccountStatus.pending,
              chatCount: 14,
              tokens: 84200000,
            ),
            chats: 14,
            tokens: 84200000,
          ),
        ],
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(controller: ctrl, referenceToday: _refToday),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_account_prompt.png'),
      );
    });

    testWidgets('desktop overview top light 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        themeMode: ThemeMode.light,
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(controller: ctrl, referenceToday: _refToday),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_overview_top_light.png'),
      );
    });

    testWidgets('desktop settings light 1440x900', (tester) async {
      await _setSurface(tester, const Size(1440, 900));
      final ctrl = AppController.forFixture(
        snapshot: snap,
        initialTab: NavTab.settings,
        themeMode: ThemeMode.light,
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(controller: ctrl, referenceToday: _refToday),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(FlexApp),
        matchesGoldenFile('goldens/desktop_settings_light.png'),
      );
    });

    testWidgets('share card Glass 1200x675', (tester) async {
      await _setSurface(tester, const Size(1200, 675));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: LiquidTheme.build(Brightness.dark),
          home: Scaffold(
            backgroundColor: Colors.black,
            body: GlassShareCard(
              profile: snap.profile,
              view: snap.viewFor('all'),
              referenceToday: _refToday,
            ),
          ),
        ),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(GlassShareCard),
        matchesGoldenFile('goldens/share_glass_1200x675.png'),
      );
    });

    testWidgets('share card Story 1080x1920', (tester) async {
      await _setSurface(tester, const Size(1080, 1920));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: LiquidTheme.build(Brightness.dark),
          home: Scaffold(
            backgroundColor: Colors.black,
            body: StoryShareCard(
              profile: snap.profile,
              view: snap.viewFor('all'),
              referenceToday: _refToday,
            ),
          ),
        ),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(StoryShareCard),
        matchesGoldenFile('goldens/share_story_1080x1920.png'),
      );
    });

    // Mobile 412x915 iOS-inspired Viewer Goldens
    testWidgets('mobile summary dark 412x915', (tester) async {
      await _setSurface(tester, const Size(412, 915));
      final dash = AppController.forFixture(snapshot: snap);
      final viewer = ViewerController.forFixture(
        dashboardController: dash,
        state: ViewerState.ready,
        fetchedAt: _refToday.subtract(const Duration(minutes: 3)),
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
          referenceToday: _refToday,
          initialTab: 0,
        ),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(ViewerApp),
        matchesGoldenFile('goldens/mobile_summary_dark.png'),
      );
    });

    testWidgets('mobile summary light 412x915', (tester) async {
      await _setSurface(tester, const Size(412, 915));
      final dash = AppController.forFixture(
        snapshot: snap,
        themeMode: ThemeMode.light,
      );
      final viewer = ViewerController.forFixture(
        dashboardController: dash,
        state: ViewerState.ready,
        fetchedAt: _refToday.subtract(const Duration(minutes: 3)),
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
          referenceToday: _refToday,
          initialTab: 0,
        ),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(ViewerApp),
        matchesGoldenFile('goldens/mobile_summary_light.png'),
      );
    });

    testWidgets('mobile activity dark 412x915', (tester) async {
      await _setSurface(tester, const Size(412, 915));
      final dash = AppController.forFixture(snapshot: snap);
      final viewer = ViewerController.forFixture(
        dashboardController: dash,
        state: ViewerState.ready,
        fetchedAt: _refToday.subtract(const Duration(minutes: 3)),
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
          referenceToday: _refToday,
          initialTab: 1,
        ),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(ViewerApp),
        matchesGoldenFile('goldens/mobile_activity_dark.png'),
      );
    });

    testWidgets('mobile models dark 412x915', (tester) async {
      await _setSurface(tester, const Size(412, 915));
      final dash = AppController.forFixture(snapshot: snap);
      final viewer = ViewerController.forFixture(
        dashboardController: dash,
        state: ViewerState.ready,
        fetchedAt: _refToday.subtract(const Duration(minutes: 3)),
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
          referenceToday: _refToday,
          initialTab: 2,
        ),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(ViewerApp),
        matchesGoldenFile('goldens/mobile_models_dark.png'),
      );
    });

    testWidgets('mobile awards dark 412x915', (tester) async {
      await _setSurface(tester, const Size(412, 915));
      final dash = AppController.forFixture(snapshot: snap);
      final viewer = ViewerController.forFixture(
        dashboardController: dash,
        state: ViewerState.ready,
        fetchedAt: _refToday.subtract(const Duration(minutes: 3)),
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
          referenceToday: _refToday,
          initialTab: 3,
        ),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(ViewerApp),
        matchesGoldenFile('goldens/mobile_awards_dark.png'),
      );
    });

    testWidgets('mobile unpaired dark 412x915', (tester) async {
      await _setSurface(tester, const Size(412, 915));
      final dash = AppController.forFixture(snapshot: snap);
      final viewer = ViewerController.forFixture(
        dashboardController: dash,
        state: ViewerState.unpaired,
        pcName: 'STUDIO-PC',
      );
      addTearDown(() {
        viewer.dispose();
        dash.dispose();
      });

      await tester.pumpWidget(
        ViewerApp(
          controller: viewer,
          referenceToday: _refToday,
          showQrScanButton: true,
        ),
      );
      await _pumpGlass(tester);

      await expectLater(
        find.byType(ViewerApp),
        matchesGoldenFile('goldens/mobile_unpaired_dark.png'),
      );
    });
  });
}
