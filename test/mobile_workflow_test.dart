import 'dart:async';

import 'package:coco/features/ai_agent/workflow.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('日历时间与边界', () {
    final d = DateTime(2026, 12, 15, 9);
    expect(ContextAssembler.clock(d), contains('星期二'));
    expect(
      () => ScheduleValidator.local('2026-02-31T09:30'),
      throwsFormatException,
    );
    for (final m in [9, 481]) {
      expect(() => ScheduleValidator.check(d, m, d), throwsFormatException);
    }
    expect(
      () => ScheduleValidator.check(d, 60, d.add(const Duration(minutes: 1))),
      throwsFormatException,
    );
    final events = [
      {'start': '2026-12-15T10:00', 'end': '2026-12-15T11:00', 'title': '数学'},
    ];
    expect(
      ScheduleValidator.conflict(d, d.add(const Duration(hours: 1)), events),
      isNull,
    );
    expect(
      ScheduleValidator.conflict(d, d.add(const Duration(minutes: 61)), events),
      contains('数学'),
    );
  });
  test('只读两轮，冲突只修正一次', () async {
    var calls = 0, reads = 0;
    final result = await AgentOrchestrator.run(
      trace: AgentTrace(),
      call: (extra) async {
        calls++;
        if (calls <= 2) return {'tool': 'get_deadlines'};
        if (calls == 4) expect(extra, contains('冲突'));
        return {
          'reply': '收到。请确认。第三句。',
          'actions': [{}],
        };
      },
      read: (_) => ++reads,
      validate: (_) => ['冲突'],
    );
    expect(reads, 2);
    expect(calls, 4);
    expect(result['reply'], '收到。请确认。');
  });
  test('停止后忽略晚到回复，纯文本可读', () async {
    final t = AgentTrace();
    final c = Completer<String>();
    final result = t.wait(c.future);
    t.stop();
    await expectLater(result, throwsFormatException);
    c.complete('late');
    expect(AgentOrchestrator.decode('正常文字')['reply'], '正常文字');
    expect(() => AgentOrchestrator.decode('{"reply":'), throwsFormatException);
  });
}
