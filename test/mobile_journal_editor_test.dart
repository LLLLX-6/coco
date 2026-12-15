import 'package:coco/mobile/journal_editor_page.dart';
import 'package:coco/journal/journal_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('手机窄屏日记可以保存正文并给出结果', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Map<String, dynamic>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: MobileJournalEditorPage(
          onSave: (payload, syncId) async {
            saved = payload;
            expect(syncId, isNull);
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).at(1), '今天完成了训练，也拍了晚霞。');
    await tester.ensureVisible(find.text('保存日记'));
    await tester.tap(find.text('保存日记'));
    await tester.pumpAndSettle();

    expect(saved?['content'], '今天完成了训练，也拍了晚霞。');
    expect(saved?['layout'], isA<String>());
    expect(saved?['type'], 'daily');
    expect(saved?['date'], isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('保存失败时保留草稿并显示错误', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MobileJournalEditorPage(
          onSave: (_, _) async => throw StateError('本地写入失败'),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).at(1), '未保存的草稿');
    await tester.ensureVisible(find.text('保存日记'));
    await tester.tap(find.text('保存日记'));
    await tester.pumpAndSettle();

    expect(find.textContaining('保存失败'), findsOneWidget);
    expect(find.text('未保存的草稿'), findsOneWidget);
  });

  testWidgets('重新打开手机编辑器可以恢复自动草稿', (tester) async {
    Map<String, dynamic>? autosaved;
    var cleared = false;
    final layout = JournalLayout.fromLegacy('离开前写下的内容', 0);
    await tester.pumpWidget(
      MaterialApp(
        home: MobileJournalEditorPage(
          draftKey: 'draft-test',
          onSave: (_, _) async {},
          onLoadDraft: (_) async => {
            'savedAt': DateTime.now().toUtc().toIso8601String(),
            'title': '恢复的标题',
            'content': layout.plainText,
            'layout': layout.toJson(),
            'imageAssets': <String>[],
            'date': DateTime.now().toUtc().toIso8601String(),
            'mood': 'happy',
          },
          onSaveDraft: (_, draft) async => autosaved = draft,
          onClearDraft: (_) async => cleared = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('恢复未完成的手账？'), findsOneWidget);
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();
    expect(find.text('恢复的标题'), findsOneWidget);
    expect(find.text('离开前写下的内容'), findsWidgets);
    await tester.pump(const Duration(milliseconds: 400));
    expect(autosaved?['title'], '恢复的标题');
    expect(cleared, isFalse);
  });

  testWidgets('窄屏可找回缓存照片并随日记保存', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Map<String, dynamic>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: MobileJournalEditorPage(
          onSave: (payload, _) async => saved = payload,
          onLoadAsset: (_) async => null,
          onListCachedAssets: () async => ['cached-photo'],
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('找回缓存'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('找回缓存')),
      alignment: 0.2,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('找回缓存'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InkWell).last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存日记'));
    await tester.tap(find.text('保存日记'));
    await tester.pumpAndSettle();

    expect(saved?['imageAssets'], ['cached-photo']);
    expect(saved?['layout'], isA<String>());
    expect(tester.takeException(), isNull);
  });

  test('修改日记保留原始创建时间和类型', () {
    final payload = journalPayload(
      previous: {
        'type': 'weekly',
        'createdAt': '2026-09-01T02:00:00.000Z',
        'weather': '晴',
      },
      date: DateTime(2026, 9, 17),
      title: '新标题',
      content: '新正文',
      mood: 'happy',
      imageAssets: ['hash'],
      now: DateTime(2026, 9, 17, 12),
    );
    expect(payload['type'], 'weekly');
    expect(payload['createdAt'], '2026-09-01T02:00:00.000Z');
    expect(payload['weather'], '晴');
    expect(payload['content'], '新正文');
  });
}
