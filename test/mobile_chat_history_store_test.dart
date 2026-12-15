import 'package:coco/ai/assistant_conversations.dart';
import 'package:coco/mobile/mobile_local_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  test('手机缓存可保存并离线读取电脑同步来的聊天历史', () async {
    final db = await databaseFactoryMemory.openDatabase('mobile_chat_test');
    final store = MobileLocalStore.forTesting(db);
    await store.applyPull({
      'reset': true,
      'cursor': 12,
      'changes': [
        {
          'op': 'upsert',
          'entity': 'chat',
          'syncId': 'chat-user-1',
          'revision': 11,
          'payload': {
            'role': 'user',
            'content': '帮我安排运动',
            'sessionId': 'chat-fitness',
            'createdAt': '2026-09-22T09:00:00.000Z',
          },
        },
        {
          'op': 'upsert',
          'entity': 'chat',
          'syncId': 'chat-assistant-1',
          'revision': 12,
          'payload': {
            'role': 'assistant',
            'content': '我们先安排慢跑。',
            'sessionId': 'chat-fitness',
            'createdAt': '2026-09-22T09:00:01.000Z',
          },
        },
      ],
    });
    final records = await store.records('chat');
    expect(records, hasLength(2));
    final conversations = groupAssistantConversations(
      records.map((record) {
        final payload = record['payload'] as Map;
        return AssistantConversationEntry(
          role: payload['role'].toString(),
          content: payload['content'].toString(),
          sessionId: payload['sessionId'].toString(),
          createdAt: DateTime.parse(payload['createdAt'].toString()),
        );
      }),
    );
    expect(conversations.single.id, 'chat-fitness');
    expect(conversations.single.messages, hasLength(2));
    expect(await store.themeModeName, 'system');
    await store.setThemeModeName('dark');
    expect(await store.themeModeName, 'dark');
    await db.close();
  });
}
