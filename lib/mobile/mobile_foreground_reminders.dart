import 'schedule_view_model.dart';

class MobileForegroundReminder {
  const MobileForegroundReminder(
    this.key,
    this.title,
    this.kind,
    this.syncId,
    this.eventAt,
  );
  final String key;
  final String title;
  final String kind;
  final String syncId;
  final DateTime eventAt;
}

List<MobileForegroundReminder> dueForegroundReminders({
  required Iterable<Map<String, dynamic>> schedules,
  required Iterable<Map<String, dynamic>> reviews,
  required DateTime now,
  Duration lookback = const Duration(seconds: 45),
}) {
  final since = now.subtract(lookback);
  final result = <MobileForegroundReminder>[];
  final seen = <String>{};
  for (final day in [
    dayStart(now),
    DateTime(now.year, now.month, now.day + 1),
  ]) {
    for (final occurrence in occurrencesForDay(schedules, day)) {
      if (occurrence.isDone) continue;
      final reminder = occurrence.payload['reminder']?.toString() ?? 'atTime';
      final lead = switch (reminder) {
        'oneHourBefore' => const Duration(hours: 1),
        'oneDayBefore' => const Duration(days: 1),
        'none' => null,
        _ => Duration.zero,
      };
      if (lead == null) continue;
      final fireAt = occurrence.start.subtract(lead);
      if (fireAt.isBefore(since) || fireAt.isAfter(now)) continue;
      final key =
          'schedule:${occurrence.syncId}:${occurrence.start.millisecondsSinceEpoch}:$reminder';
      if (seen.add(key)) {
        result.add(
          MobileForegroundReminder(
            key,
            occurrence.payload['title']?.toString() ?? '日程',
            'schedule',
            occurrence.syncId,
            occurrence.start,
          ),
        );
      }
    }
  }
  for (final record in reviews) {
    final payload = record['payload'];
    if (payload is! Map || payload['isArchived'] == true) continue;
    final date = DateTime.tryParse('${payload['nextReviewAt']}')?.toLocal();
    if (date == null || date.isBefore(since) || date.isAfter(now)) continue;
    final key = 'review:${record['syncId']}:$date';
    if (seen.add(key)) {
      result.add(
        MobileForegroundReminder(
          key,
          payload['title']?.toString() ?? '复习',
          'review',
          record['syncId']?.toString() ?? '',
          date,
        ),
      );
    }
  }
  return result;
}
