import 'dart:typed_data';

import 'package:coco/mobile/mobile_local_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  late Database db;
  late MobileLocalStore store;
  var databaseNumber = 0;

  setUp(() async {
    db = await databaseFactoryMemory.openDatabase(
      'mobile-assets-test-${++databaseNumber}.db',
    );
    store = MobileLocalStore.forTesting(db);
  });

  tearDown(() => db.close());

  test('照片字节从普通列表读回后仍可进入上传队列', () async {
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    final hash = sha256.convert(bytes).toString();
    await stringMapStoreFactory.store('assets').record(hash).put(db, {
      'hash': hash,
      'bytes': [1, 2, 3, 4],
      'uploaded': false,
    });

    final pending = await store.pendingAssets();
    expect(pending, hasLength(1));
    expect(pending.single['bytes'], isA<Uint8List>());
    expect(pending.single['bytes'], bytes);
  });

  test('服务器重置也不会清除未上传的日记和照片引用', () async {
    await store.upsert('journal', {
      'content': '离线写的日记',
      'imageAssets': ['photo-hash'],
    }, syncId: 'local-journal');
    await store.applyPull({
      'reset': true,
      'changes': <Map<String, dynamic>>[],
      'cursor': 10,
    });

    final records = await store.records('journal');
    expect(records, hasLength(1));
    expect(records.single['syncId'], 'local-journal');
    expect((records.single['payload'] as Map)['imageAssets'], ['photo-hash']);
    expect(await store.pendingCount(), 1);
  });

  test('重新使用缓存照片时会重新检查并上传到电脑', () async {
    final hash = await store.saveAsset(Uint8List.fromList([5, 6, 7]));
    await store.markAssetUploaded(hash);
    expect(await store.pendingAssets(), isEmpty);

    await store.markAssetPending(hash);
    expect(await store.pendingAssets(), hasLength(1));
    expect(await store.cachedAssetHashes(), contains(hash));
  });

  test('同步自检列出待上传的具体记录与照片', () async {
    final hash = await store.saveAsset(Uint8List.fromList([8, 9, 10]));
    await store.upsert('journal', {
      'title': '海边的一天',
      'imageAssets': [hash],
    }, syncId: 'journal-1');
    final pending = await store.pendingDiagnostics();
    expect(
      pending.map((item) => item.label),
      containsAll(['手账照片', '手账 · 海边的一天']),
    );
    expect(pending.first.detail, contains(hash.substring(0, 8)));
    expect(await store.pendingCount(), 2);
  });

  test('离线收集的文字和照片在全量重置后保留，整理状态可同步', () async {
    final hash = await store.saveAsset(Uint8List.fromList([11, 12, 13]));
    await store.upsert('inbox', {
      'text': '明天想去游泳',
      'imageAsset': hash,
      'processed': false,
    }, syncId: 'inbox-1');
    await store.applyPull({
      'reset': true,
      'changes': <Map<String, dynamic>>[],
      'cursor': 24,
    });
    final record = (await store.records('inbox')).single;
    expect(record['syncId'], 'inbox-1');
    expect((record['payload'] as Map)['imageAsset'], hash);
    expect(await store.pendingCount(), 2);
    expect(
      (await store.pendingDiagnostics()).map((item) => item.label),
      containsAll(['收集箱照片', '收集箱 · 明天想去游泳']),
    );

    await store.upsert('inbox', {
      ...Map<String, dynamic>.from(record['payload'] as Map),
      'processed': true,
    }, syncId: 'inbox-1');
    expect(
      ((await store.records('inbox')).single['payload'] as Map)['processed'],
      isTrue,
    );
  });

  test('未完成手账草稿可跨会话读取并在保存后清除', () async {
    await store.saveJournalDraft('daily:new', {
      'title': '未完成的一天',
      'layout': '{"version":1,"pages":[]}',
    });
    expect((await store.journalDraft('daily:new'))?['title'], '未完成的一天');
    await store.removeJournalDraft('daily:new');
    expect(await store.journalDraft('daily:new'), isNull);
  });

  test('手账历史版本去重并限制为最近八个', () async {
    for (var i = 0; i < 10; i++) {
      await store.addJournalVersion('journal-1', {
        'title': '版本 $i',
        'layout': 'layout-$i',
      });
    }
    await store.addJournalVersion('journal-1', {
      'title': '版本 9',
      'layout': 'layout-9',
    });
    final versions = await store.journalVersions('journal-1');
    expect(versions, hasLength(8));
    expect(versions.first['title'], '版本 2');
    expect(versions.last['title'], '版本 9');
  });
}
