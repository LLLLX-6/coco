import 'package:coco/mobile/mobile_foreground_reminders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('前台准点提醒显示事项名称，不显示已完成事项', () {
    final now = DateTime(2026, 9, 22, 10, 0, 20);
    final due = dueForegroundReminders(
      schedules: [
        {
          'syncId': 'a',
          'payload': {
            'title': '去图书馆',
            'start': DateTime(2026, 9, 22, 10).toIso8601String(),
            'repeat': 'once',
            'reminder': 'atTime',
            'isDone': false,
          },
        },
        {
          'syncId': 'b',
          'payload': {
            'title': '已完成的训练',
            'start': DateTime(2026, 9, 22, 10).toIso8601String(),
            'repeat': 'once',
            'reminder': 'atTime',
            'isDone': true,
          },
        },
      ],
      reviews: const [],
      now: now,
    );
    expect(due.map((item) => item.title), ['去图书馆']);
    expect(due.single.syncId, 'a');
    expect(due.single.eventAt, DateTime(2026, 9, 22, 10));
  });
}
