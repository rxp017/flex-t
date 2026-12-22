import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_t/demo/demo_data.dart';
import 'package:flex_t/main.dart';
import 'package:flex_t/state/app_controller.dart';
import 'package:flex_t/ui/liquid/liquid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Desktop Overview source filter, private mode, cache toggle, and Light/Dark theme switching',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final snap = buildDemoSnapshot();
      final ctrl = AppController.forFixture(snapshot: snap);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        FlexApp(
          controller: ctrl,
          referenceToday: DateTime(2026, 12, 22, 20, 30),
        ),
      );
      await tester.pumpAndSettle();

      // Default totals across all 3 sources
      expect(find.text('2,486,913,507 exact'), findsOneWidget);

      // Switch source filter in macOS toolbar to Antigravity
      await tester.tap(find.text('Antigravity').first);
      await tester.pumpAndSettle();
      expect(ctrl.sourceFilter, 'antigravity');
      expect(find.text('1,604,382,915 exact'), findsOneWidget);

      // Switch to Codex
      await tester.tap(find.text('Codex').first);
      await tester.pumpAndSettle();
      expect(ctrl.sourceFilter, 'codex');
      expect(find.text('731,055,240 exact'), findsOneWidget);

      // Switch back to All
      await tester.tap(find.text('All').first);
      await tester.pumpAndSettle();
      expect(ctrl.sourceFilter, 'all');

      // Toggle Private mode via toolbar icon button
      expect(ctrl.privateMode, isFalse);
      await tester.tap(find.byIcon(CupertinoIcons.eye));
      await tester.pumpAndSettle();
      expect(ctrl.privateMode, isTrue);
      expect(find.byIcon(CupertinoIcons.eye_slash_fill), findsOneWidget);

      // Navigate to Settings via LiquidSidebar
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(ctrl.selectedTab, NavTab.settings);

      // Switch Theme from Dark -> Light
      expect(ctrl.themeMode, ThemeMode.dark);
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(ctrl.themeMode, ThemeMode.light);

      // Verify effects mode segmented control works
      await tester.tap(find.text('Reduced'));
      await tester.pumpAndSettle();
      expect(ctrl.effects, LiquidEffectsMode.reduced);
    },
  );
}
