import 'dart:convert';

import 'package:coco/mobile/mobile_inbox_page.dart';
import 'package:coco/mobile/mobile_local_store.dart';
import 'package:coco/mobile/mobile_sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  testWidgets('320 像素屏幕可显示照片收集和全部整理操作', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = await databaseFactoryMemory.openDatabase('mobile_inbox_test');
    addTearDown(db.close);
    final store = MobileLocalStore.forTesting(db);
    final photo = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lq8AAAAASUVORK5CYII=',
    );
    final hash = await tester.runAsync(() => store.saveAsset(photo));
    await tester.runAsync(
      () => store.upsert('inbox', {
        'text': '午餐的照片，顺便想起明天去游泳',
        'imageAsset': hash,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'processed': false,
      }, syncId: 'inbox-test'),
    );
    final controller = MobileSyncController.forTesting(store);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileInboxPage(
            controller: controller,
            onOrganize: (_) {},
            onRecordDiet: (_, _) async => true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('收集箱'), findsOneWidget);
    final entry = find.textContaining('午餐的照片');
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('记为饮食'));
    expect(find.text('按文字整理'), findsOneWidget);
    expect(find.text('归入今日日记'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
