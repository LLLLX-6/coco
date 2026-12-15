import 'package:coco/mobile/mobile_reminder_actions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('手机完成复习与桌面复习间隔一致，保留原有详情', () {
    final now = DateTime(2026, 9, 22, 9);
    final completed = completeMobileReview({
      'title': '英语单词',
      'note': '第 3 章',
      'reviewCount': 0,
    }, now);
    expect(completed['reviewCount'], 1);
    expect(
      DateTime.parse(completed['nextReviewAt'] as String).toLocal(),
      now.add(const Duration(days: 2)),
    );
    expect(completed['note'], '第 3 章');
  });
}
