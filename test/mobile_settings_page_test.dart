import 'package:coco/mobile/mobile_local_store.dart';
import 'package:coco/mobile/mobile_settings_page.dart';
import 'package:coco/mobile/mobile_sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  testWidgets('手机设置页在窄屏可修改外观和离线营养目标', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = await databaseFactoryMemory.openDatabase('mobile_settings_test');
    addTearDown(db.close);
    final store = MobileLocalStore.forTesting(db);
    await tester.runAsync(
      () => store.applyPull({
        'reset': true,
        'cursor': 1,
        'changes': [
          {
            'op': 'upsert',
            'entity': 'preferences',
            'syncId': 'preferences-1',
            'revision': 1,
            'payload': {
              'dailyCaloriesTarget': 2000,
              'dailyProteinTarget': 100,
              'proactiveAssistant': true,
            },
          },
        ],
      }),
    );
    final controller = MobileSyncController.forTesting(store);
    addTearDown(controller.dispose);
    ThemeMode? selectedMode;
    await tester.pumpWidget(
      MaterialApp(
        home: MobileSettingsPage(
          controller: controller,
          onThemeModeChanged: (mode) => selectedMode = mode,
          onOpenNotifications: () {},
          onOpenSync: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('设置'), findsOneWidget);
    await tester.tap(find.text('深色'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(selectedMode, ThemeMode.dark);
    expect(await tester.runAsync(() => store.themeModeName), 'dark');
    await tester.ensureVisible(find.text('保存目标'));
    await tester.enterText(find.widgetWithText(TextField, '每日热量'), '2300');
    await tester.tap(find.text('保存目标'));
    await tester.pump(const Duration(milliseconds: 300));
    final record = (await tester.runAsync(() => store.records('preferences')))!
        .single;
    expect((record['payload'] as Map)['dailyCaloriesTarget'], 2300);
    await tester.ensureVisible(find.text('添加一条偏好'));
    await tester.tap(find.text('添加一条偏好'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).last, '我习惯晚上七点后训练');
    await tester.tap(find.text('保存').last);
    await tester.pump(const Duration(milliseconds: 300));
    final updated = (await tester.runAsync(() => store.records('preferences')))!
        .single;
    expect((updated['payload'] as Map)['assistantMemories'], ['我习惯晚上七点后训练']);
  });
}
