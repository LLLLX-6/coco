import 'package:coco/ui/widgets/polished_widgets.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:coco/core/theme/app_theme.dart';
import 'package:coco/mobile/mobile_app.dart';
import 'package:coco/mobile/mobile_local_store.dart';
import 'package:coco/mobile/mobile_sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  const capture = bool.fromEnvironment('COCO_UI_CAPTURE');
  setUpAll(() async {
    if (capture && Platform.isWindows) {
      final font = FontLoader('Segoe UI')
        ..addFont(
          File('C:/Windows/Fonts/msyh.ttc')
              .readAsBytes()
              .then((value) => ByteData.sublistView(value)),
        );
      await font.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    }
  });
  testWidgets('窄屏今日页可查看重点并打开快速收集', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = await databaseFactoryMemory.openDatabase('mobile_today_visual');
    addTearDown(db.close);
    final store = MobileLocalStore.forTesting(db);
    final controller = MobileSyncController.forTesting(store);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: MobileTodayPage(
            controller: controller,
            onOpenSchedule: () {},
            onOpenAssistant: () {},
            onOpenInbox: () {},
            onOpenJournal: () {},
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('接下来'), findsOneWidget);
    await tester.ensureVisible(find.text('记下此刻想到的事…'));
    await tester.pump();
    await tester.tap(find.text('记下此刻想到的事…'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('快速记录'), findsOneWidget);

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    expect(tester.getBottomRight(find.text('保存')).dy, lessThanOrEqualTo(720));
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('实心图标按钮在${dark ? '深色' : '浅色'}模式有正确对比度', (tester) async {
      final theme = dark ? AppTheme.dark() : AppTheme.light();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: IconButton.filled(
              onPressed: () {},
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ),
      );
      final color = IconTheme.of(tester.element(find.byIcon(Icons.add_rounded)))
          .color;
      expect(color, theme.colorScheme.onPrimary);
      expect(color, isNot(theme.colorScheme.primary));
    });

    testWidgets('今日页 ${dark ? '深色' : '浅色'} 在小屏与大字下保持可读', (tester) async {
      tester.view.physicalSize = Size(dark ? 320 : 375, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = await databaseFactoryMemory.openDatabase('today_layout_$dark');
      addTearDown(db.close);
      final store = MobileLocalStore.forTesting(db);
      final now = DateTime.now();
      await tester.runAsync(
        () => store.upsert('schedule', {
          'title': '整理今天的课堂笔记',
          'start': DateTime(
            now.year,
            now.month,
            now.day,
            19,
          ).toUtc().toIso8601String(),
          'durationMinutes': 60,
          'location': '图书馆',
          'repeat': 'once',
          'isDone': false,
        }),
      );
      await tester.runAsync(
        () => store.upsert('schedule', {
          'title': '数据结构',
          'category': 'course',
          'start': DateTime(
            now.year,
            now.month,
            now.day + 1,
            10,
          ).toUtc().toIso8601String(),
          'durationMinutes': 90,
          'repeat': 'once',
          'isDone': false,
        }),
      );
      final controller = MobileSyncController.forTesting(store);
      addTearDown(controller.dispose);
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(dark ? 1.3 : 1)),
            child: child!,
          ),
          home: RepaintBoundary(
            key: boundaryKey,
            child: MobileShell(
              controller: controller,
              onThemeModeChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/mascot/idle.png'),
          tester.element(find.byType(MobileShell)),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 8 && find.text('整理今天的课堂笔记').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(
        tester.getSize(find.byType(MobileTodayPage)).height,
        greaterThan(500),
      );
      expect(find.text('整理今天的课堂笔记'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (capture) {
        await tester.runAsync(() async {
          final boundary =
              boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/ui-review').create(recursive: true);
          await File('build/ui-review/today-${dark ? 'dark' : 'light'}.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.tap(find.byType(ThingsCheckbox).first);
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.text('今天的安排都完成了。'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 400));
      for (final tab in [
        'dock-1',
        '3日',
        'dock-5',
        'dock-4',
        '周报',
        'dock-0',
        'coco-action',
        '快速记录',
      ]) {
        final target = tab.startsWith('dock') || tab == 'coco-action'
            ? find.byKey(ValueKey(tab))
            : find.text(tab).last;
        await tester.pump();
        expect(target, findsOneWidget, reason: tab);
        await tester.tap(target);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull, reason: tab);
        if (tab == '3日' && capture) {
          await tester.runAsync(() async {
            final boundary =
                boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('build/ui-review/agenda-${dark ? 'dark' : 'light'}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
      await tester.tap(find.text('新建日程').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '离线录入测试');
      await tester.tap(find.text('90m'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存').last);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pumpAndSettle();
      final saved = await tester.runAsync(() => controller.records('schedule'));
      expect(
        saved!.any(
          (r) =>
              r['payload']['title'] == '离线录入测试' &&
              r['payload']['durationMinutes'] == 90,
        ),
        isTrue,
      );
      await tester.longPress(find.byKey(const ValueKey('coco-action')));
      await tester.pumpAndSettle();
      expect(find.text('新建日程'), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(
        tester.getBottomRight(find.text('保存').last).dy,
        lessThanOrEqualTo(544),
      );
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('健康').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('饮食').last);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(844, 390);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: '横屏');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
