import 'package:coco/mobile/schedule_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> record({
  required DateTime start,
  String repeat = 'once',
  bool done = false,
  List<String> completed = const [],
}) => {
  'syncId': 'item-1',
  'payload': {
    'title': '散步',
    'start': start.toUtc().toIso8601String(),
    'durationMinutes': 60,
    'repeat': repeat,
    'isDone': done,
    'completedOccurrences': completed,
  },
};

void main() {
  test('旧的单次事项不会出现在今天，但仍在逾期待处理', () {
    final old = record(start: DateTime(2026, 9, 1, 9));
    expect(occurrencesForDay([old], DateTime(2026, 9, 21)), isEmpty);
    expect(
      overdueOneOffSchedules([old], DateTime(2026, 9, 21, 12)),
      hasLength(1),
    );
  });

  test('已完成的旧事项不再出现在逾期待处理', () {
    final old = record(start: DateTime(2026, 9, 1, 9), done: true);
    expect(overdueOneOffSchedules([old], DateTime(2026, 9, 21)), isEmpty);
  });

  test('每周重复只勾选选中这一期', () {
    final series = record(start: DateTime(2026, 9, 1, 9), repeat: 'weekly');
    final current = occurrencesForDay([series], DateTime(2026, 9, 8)).single;
    final changed = toggleOccurrencePayload(current);
    expect(changed['isDone'], isFalse);
    expect((changed['completedOccurrences'] as List), hasLength(1));
    final updated = {'syncId': series['syncId'], 'payload': changed};
    expect(
      occurrencesForDay([updated], DateTime(2026, 9, 8)).single.isDone,
      isTrue,
    );
    expect(
      occurrencesForDay([updated], DateTime(2026, 9, 15)).single.isDone,
      isFalse,
    );
    final unchecked = toggleOccurrencePayload(
      occurrencesForDay([updated], DateTime(2026, 9, 8)).single,
    );
    expect(unchecked['completedOccurrences'], isEmpty);
  });

  test('每天重复按日期展开，历史已完成不污染今天', () {
    final yesterday = DateTime(2026, 9, 20, 9);
    final series = record(
      start: DateTime(2026, 9, 1, 9),
      repeat: 'daily',
      completed: [yesterday.toUtc().toIso8601String()],
    );
    expect(occurrencesForDay([series], yesterday).single.isDone, isTrue);
    expect(
      occurrencesForDay([series], DateTime(2026, 9, 21)).single.isDone,
      isFalse,
    );
    expect(overdueOneOffSchedules([series], DateTime(2026, 9, 21)), isEmpty);
  });

  test('单次事项勾选仍只更新自身状态', () {
    final item = occurrencesForDay([
      record(start: DateTime(2026, 9, 21, 9)),
    ], DateTime(2026, 9, 21)).single;
    expect(toggleOccurrencePayload(item)['isDone'], isTrue);
  });
}
