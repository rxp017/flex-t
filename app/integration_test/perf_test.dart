import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_t/demo/demo_data.dart';
import 'package:flex_t/main.dart';
import 'package:flex_t/state/app_controller.dart';
import 'package:flex_t/ui/liquid/liquid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:window_manager/window_manager.dart';

/// Pumps fixed frames cleanly (never calls `pumpAndSettle`, which hangs on infinite
/// ambient animations such as the sidebar live pulse dot).
Future<void> _pumpFrames(WidgetTester tester, {int count = 20}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Desktop Liquid Glass 120 FPS profile benchmark', (tester) async {
    try {
      await windowManager.ensureInitialized();
    } catch (_) {}

    await LiquidGlassShader.warmUp();
    LiquidQuality.instance.startMonitoring();
    LiquidMotion.ambientEnabled = true;

    final snap = buildDemoSnapshot();
    final ctrl = AppController.forFixture(snapshot: snap);
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      FlexApp(
        controller: ctrl,
        referenceToday: DateTime(2026, 12, 22, 20, 30),
      ),
    );
    // Let initial LiquidBackdrop blur image bake and entrance animations settle
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await _pumpFrames(tester, count: 35);

    // 1. Overview scroll fling down & up 3x
    await binding.watchPerformance(() async {
      final scroller = find.byType(SingleChildScrollView).first;
      for (var i = 0; i < 3; i++) {
        await tester.fling(scroller, const Offset(0, -1200), 3000);
        await _pumpFrames(tester, count: 30);
        await tester.fling(scroller, const Offset(0, 1200), 3000);
        await _pumpFrames(tester, count: 30);
      }
    }, reportKey: 'overview_scroll');

    // 2. Source segmented filter switches + Share modal open/close
    await binding.watchPerformance(() async {
      for (final label in ['Antigravity', 'Codex', 'Claude Code', 'All']) {
        await tester.tap(find.text(label).first);
        await _pumpFrames(tester, count: 22);
      }

      await tester.tap(find.text('Share').first);
      await _pumpFrames(tester, count: 24);
      await tester.tap(find.byIcon(CupertinoIcons.xmark).last);
      await _pumpFrames(tester, count: 20);
    }, reportKey: 'interactions');

    binding.reportData = {
      ...?binding.reportData,
      'meta': {
        'shader_ready': LiquidGlassShader.isReady,
        'auto_demoted': LiquidQuality.instance.autoDemoted,
        'effects_mode': LiquidQuality.instance.mode.value,
      },
    };
    debugPrint(
      '[PerfResult] shaderReady=${LiquidGlassShader.isReady} '
      'autoDemoted=${LiquidQuality.instance.autoDemoted}',
    );
  });
}
