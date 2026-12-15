import 'package:coco/mobile/mobile_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('新版本提示在窄屏上保留两个清晰操作', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var later = 0;
    var apply = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileUpdateBanner(
            onLater: () => later++,
            onApply: () => apply++,
          ),
        ),
      ),
    );

    expect(find.text('Coco 已准备好新版本'), findsOneWidget);
    expect(find.text('更新后继续使用，离线记录不会丢失。'), findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.tap(find.text('现在更新'));
    expect(later, 1);
    expect(apply, 1);
    expect(tester.takeException(), isNull);
  });
}
