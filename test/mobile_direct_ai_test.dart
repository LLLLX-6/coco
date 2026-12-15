import 'dart:convert';
import 'dart:typed_data';

import 'package:coco/mobile/mobile_local_store.dart';
import 'package:coco/mobile/mobile_sync_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  test('手机无配对，聊天、重排、识图可独立完成，写入遵循确认和冲突检查', () async {
    final db = await databaseFactoryMemory.openDatabase('independent-ai');
    addTearDown(db.close);
    final store = MobileLocalStore.forTesting(db);
    final phone = MobileSyncController.forTesting(store, baseUrl: '');
    addTearDown(phone.dispose);
    await phone.initialize();
    expect(phone.hasDesktop, isFalse);
    expect(phone.canUseAI, isFalse);
    final start = DateTime.now().add(const Duration(days: 1)).toIso8601String();
    await phone.upsert('journal', {'date': start, 'content': 'private diary'});
    await phone.upsert('schedule', {
      'title': 'reading',
      'start': start,
      'durationMinutes': 60,
      'repeat': 'once',
    }, syncId: 'a');
    var response = <String, dynamic>{
      'reply': 'ok',
      'actions': [
        {
          'type': 'schedule',
          'title': 'reading',
          'moveId': 0,
          'start': start,
          'durationMinutes': 45,
        },
        {'type': 'inbox', 'title': 'later'},
      ],
    };
    phone.testAI(
      MockClient((req) async {
        expect(req.url.host, 'api.deepseek.com');
        expect(req.followRedirects, false);
        expect(utf8.decode(req.bodyBytes), isNot(contains('private diary')));
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': jsonEncode(response)},
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    expect(phone.canUseAI, isTrue);
    final plan = await phone.askCoco('reschedule', sessionId: 'one');
    expect(plan.actions, hasLength(2));
    expect(
      (await phone.records('schedule')).single['payload']['durationMinutes'],
      60,
    );
    await phone.confirmProposal(plan.id, [0]);
    expect(
      (await phone.records('schedule')).single['payload']['durationMinutes'],
      45,
    );
    expect(await phone.records('inbox'), isEmpty);
    await expectLater(phone.confirmProposal(plan.id, [0]), throwsStateError);
    await phone.undoAI(plan.id);
    expect(
      (await phone.records('schedule')).single['payload']['durationMinutes'],
      60,
    );
    final stale = await phone.askCoco('again', sessionId: 'one');
    await phone.delete('schedule', 'a');
    await expectLater(
      phone.confirmProposal(stale.id, [1, 0]),
      throwsStateError,
    );
    expect(await phone.records('inbox'), isEmpty);
    await phone.askCoco('draft', sessionId: 'write', writing: true);
    expect(await phone.records('chat'), hasLength(4));
    final d = DateTime.now().add(const Duration(days: 2));
    final day = d.toIso8601String().substring(0, 10);
    await phone.upsert('schedule', {
      'title': '必修',
      'start': '${day}T09:00',
      'durationMinutes': 60,
      'repeat': 'weekly',
      'isLocked': true,
    }, syncId: 'course');
    response = {
      'tool': 'propose_schedule_changes',
      'operations': [
        {
          'action': 'create',
          'title': '练习',
          'start_time': '${day}T09:20',
          'end_time': '${day}T10:20',
        },
      ],
    };
    final overlap = await phone.askCoco('new', sessionId: 'two');
    expect(overlap.actions.single['data']['warning'], contains('必修'));
    await expectLater(phone.confirmProposal(overlap.id, [0]), throwsStateError);
    phone.editTime(overlap.id, 0, DateTime(d.year, d.month, d.day, 10), 45);
    await phone.confirmProposal(overlap.id, [0]);
    expect(await phone.records('schedule'), hasLength(2));
    await phone.undoAI(overlap.id);
    expect(await phone.records('schedule'), hasLength(1));
    response = {
      'tool': 'propose_diary_draft',
      'title': '草稿',
      'content_markdown': '今天的事',
    };
    final draft = await phone.askCoco('今日日记', sessionId: 'two');
    await phone.confirmProposal(draft.id, [0]);
    expect(await phone.records('journal'), hasLength(2));
    await phone.undoAI(draft.id);
    expect(await phone.records('journal'), hasLength(1));
    response = {
      'foods': ['rice'],
      'calories': 120,
    };
    expect(
      (await phone.analyzeFood(
        Uint8List.fromList([137, 80, 78, 71]),
      ))['calories'],
      120,
    );
    response = {
      'courses': [],
      'warnings': ['check'],
    };
    expect(
      (await phone.analyzeTimetable(
        Uint8List.fromList([255, 216]),
        'image/jpeg',
      ))['warnings'],
      ['check'],
    );
  });
}
