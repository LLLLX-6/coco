import 'dart:convert';
import 'dart:typed_data';

import 'package:coco/cloud/cloud_sync.dart';
import 'package:coco/cloud/cloud_vault.dart';
import 'package:coco/mobile/mobile_local_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  test('云同步合并离线修改，保留照片和删除，拒绝错误密钥和损坏数据', () async {
    final db1 = await databaseFactoryMemory.openDatabase('cloud-a');
    final db2 = await databaseFactoryMemory.openDatabase('cloud-b');
    addTearDown(db1.close);
    addTearDown(db2.close);
    final a = MobileLocalStore.forTesting(db1);
    final b = MobileLocalStore.forTesting(db2);
    final files = <String, Uint8List>{};
    var writes = 0;
    var failNext = false;
    var editDuringSync = false;
    final client = MockClient((request) async {
      final name = request.url.path.split('CocoSync-v1/').last;
      expect(request.url.scheme, 'https');
      expect(request.url.host, 'dav.jianguoyun.com');
      expect(request.headers['authorization'], isNotEmpty);
      switch (request.method) {
        case 'MKCOL':
          return http.Response('', 405);
        case 'PROPFIND':
          return http.Response(
            '<d:multistatus xmlns:d="DAV:"><d:response><d:href>/dav/CocoSync-v1/</d:href></d:response>'
            '${files.keys.where((k) => !k.contains('/')).map((k) => '<d:response><d:href>/dav/CocoSync-v1/$k</d:href><d:propstat><d:prop><d:getetag>$writes</d:getetag></d:prop></d:propstat></d:response>').join()}'
            '</d:multistatus>',
            207,
          );
        case 'HEAD':
          return http.Response('', files.containsKey(name) ? 200 : 404);
        case 'PUT':
          if (failNext) {
            failNext = false;
            return http.Response('', 507);
          }
          if (editDuringSync) {
            editDuringSync = false;
            await b.upsert('schedule', {'title': '写入期间的更新'}, syncId: 'task');
          }
          files[name] = request.bodyBytes;
          writes++;
          return http.Response('', 201);
        case 'GET':
          return http.Response.bytes(files[name]!, 200);
        default:
          throw StateError(request.method);
      }
    });
    final key = randomCode(32);
    CloudVault vault(String secret) => CloudVault(
      CloudAccount('account', 'password', secret, randomCode(16)),
      client,
    );
    final first = CloudSync(a, vault(key));
    final second = CloudSync(b, vault(key));
    final photo = Uint8List.fromList(utf8.encode('secret image bytes'));
    final hash = await a.saveAsset(photo);
    await a.upsert('journal', {
      'title': '私人内容',
      'imageAssets': [hash],
    }, syncId: 'day');
    await first.run(create: true);
    expect(files.length, 2);
    expect(files.keys.join(), isNot(contains(hash)));
    expect(
      files.values
          .map((value) => utf8.decode(value, allowMalformed: true))
          .join(),
      isNot(contains('secret image')),
    );
    await expectLater(
      CloudSync(b, vault(randomCode(32))).run(),
      throwsA(isA<CloudFailure>()),
    );
    expect(await b.records('journal'), isEmpty);
    await b.applyPull({
      'cursor': 5,
      'changes': [
        {
          'entity': 'journal',
          'syncId': 'day',
          'op': 'upsert',
          'payload': {
            'title': '私人内容',
            'imageAssets': [hash],
          },
        },
      ],
    });
    expect(await b.assetBytes(hash), isNull);
    await b.upsert('schedule', {'title': '离线日程'}, syncId: 'task');
    failNext = true;
    await expectLater(second.run(), throwsA(isA<CloudFailure>()));
    expect(await b.pendingCount(), 1);
    await second.run();
    expect(await b.assetBytes(hash), photo);
    expect(await b.pendingCount(), 0);
    await first.run();
    expect((await a.records('schedule')).single['syncId'], 'task');
    final saved = writes;
    await first.run();
    await second.run();
    expect(writes, saved);
    await a.delete('journal', 'day');
    await first.run();
    await b.upsert('schedule', {'title': '手机新内容'}, syncId: 'task');
    editDuringSync = true;
    await second.run();
    expect(await b.pendingCount(), 1);
    expect(await b.records('journal'), isEmpty);
    await second.run();
    await first.run();
    expect((await a.records('schedule')).single['payload']['title'], '写入期间的更新');
    final file = files.keys.firstWhere((k) => !k.contains('/'));
    files[file]![12] ^= 1;
    writes++;
    await expectLater(second.run(), throwsA(isA<CloudFailure>()));
    expect((await b.records('schedule')).single['payload']['title'], '写入期间的更新');
  });
}
