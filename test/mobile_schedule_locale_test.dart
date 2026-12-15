import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:coco/mobile/schedule_view_model.dart';
import 'package:coco/mobile/mobile_app.dart';

void main() {
  test('手机月份标题无需加载额外语言包即可显示', () {
    expect(scheduleMonthLabel(DateTime(2026, 9)), '2026年9月');
  });

  testWidgets('320 像素窄屏可以绘制安排日期条', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileScheduleWeekStrip(
            selected: DateTime(2026, 9, 21),
            onSelected: (_) {},
            onPickDate: () {},
          ),
        ),
      ),
    );
    expect(find.text('2026年9月'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
