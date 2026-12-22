@Tags(['golden'])
library;

import 'package:flex_t/ui/liquid/brand_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _setSquareSurface(WidgetTester tester, double size) async {
  tester.view.physicalSize = Size(size, size);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets('render Flex T. full Liquid T app icon 1024x1024', (tester) async {
    await _setSquareSurface(tester, 1024);
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: FlexBrandMark(size: 1024, tile: true),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(FlexBrandMark),
      matchesGoldenFile('goldens/app_icon_1024.png'),
    );
  });

  testWidgets('render Flex T. adaptive foreground Liquid T icon 1024x1024',
      (tester) async {
    await _setSquareSurface(tester, 1024);
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 1024,
          height: 1024,
          child: ColoredBox(
            color: Colors.transparent,
            child: Center(
              child: FlexBrandMark(size: 614, tile: false),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(SizedBox).first,
      matchesGoldenFile('goldens/app_icon_foreground_1024.png'),
    );
  });
}
