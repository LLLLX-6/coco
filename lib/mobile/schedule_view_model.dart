import '../data/models/course_recurrence.dart';

/// Mobile schedule projection. The synced record remains the source of truth;
/// recurring occurrences are never duplicated in the offline store.
class MobileScheduleOccurrence {
  const MobileScheduleOccurrence({
    required this.record,
    required this.start,
    required this.isDone,
    required this.isRecurring,
  });

  final Map<String, dynamic> record;
  final DateTime start;
  final bool isDone;
  final bool isRecurring;

  Map<String, dynamic> get payload => Map<String, dynamic>.from(
    record['payload'] is Map ? record['payload'] as Map : const {},
  );

  DateTime get end => start.add(Duration(minutes: _duration(payload)));
  String get syncId => record['syncId'].toString();
}

DateTime dayStart(DateTime date) => DateTime(date.year, date.month, date.day);

/// Numeric Chinese month label needs no intl locale data at PWA startup.
String scheduleMonthLabel(DateTime date) => '${date.year}年${date.month}月';

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

List<MobileScheduleOccurrence> occurrencesForDay(
  Iterable<Map<String, dynamic>> records,
  DateTime day,
) {
  final startOfDay = dayStart(day);
  final endOfDay = DateTime(day.year, day.month, day.day + 1);
  final result = <MobileScheduleOccurrence>[];
  for (final record in records) {
    final payload = record['payload'];
    if (payload is! Map) continue;
    final anchor = DateTime.tryParse('${payload['start']}')?.toLocal();
    if (anchor == null) continue;
    final repeat = payload['repeat']?.toString() ?? 'once';
    final duration = Duration(minutes: _duration(payload));
    if (repeat == 'once') {
      if (anchor.isBefore(endOfDay) &&
          anchor.add(duration).isAfter(startOfDay)) {
        result.add(
          MobileScheduleOccurrence(
            record: record,
            start: anchor,
            isDone: payload['isDone'] == true,
            isRecurring: false,
          ),
        );
      }
      continue;
    }
    if (repeat != 'daily' && repeat != 'weekly') continue;
    final dayDifference = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(anchor.year, anchor.month, anchor.day)).inDays;
    final step = repeat == 'daily' ? 1 : 7;
    // Cross-midnight events can be visible on both calendar days.
    final firstIndex = ((dayDifference - 1) / step).floor().clamp(0, 1000000);
    final lastIndex = (dayDifference / step).floor().clamp(0, 1000000);
    for (var index = firstIndex; index <= lastIndex; index++) {
      final occurrence = DateTime(
        anchor.year,
        anchor.month,
        anchor.day + index * step,
        anchor.hour,
        anchor.minute,
        anchor.second,
        anchor.millisecond,
        anchor.microsecond,
      );
      if (occurrence.isBefore(anchor) ||
          !occurrence.isBefore(endOfDay) ||
          !occurrence.add(duration).isAfter(startOfDay)) {
        continue;
      }
      final termStart = DateTime.tryParse('${payload['termStart']}')?.toLocal();
      final courseWeeks = (payload['courseWeeks'] as List? ?? const [])
          .whereType<num>()
          .map((value) => value.toInt())
          .toList();
      if (!courseRunsOn(occurrence, termStart, courseWeeks)) continue;
      final completed = (payload['completedOccurrences'] as List? ?? const [])
          .any(
            (value) =>
                DateTime.tryParse('$value')?.millisecondsSinceEpoch ==
                occurrence.millisecondsSinceEpoch,
          );
      result.add(
        MobileScheduleOccurrence(
          record: record,
          start: occurrence,
          isDone: payload['isDone'] == true || completed,
          isRecurring: true,
        ),
      );
    }
  }
  return result..sort((a, b) => a.start.compareTo(b.start));
}

List<MobileScheduleOccurrence> overdueOneOffSchedules(
  Iterable<Map<String, dynamic>> records,
  DateTime now,
) {
  final result = <MobileScheduleOccurrence>[];
  for (final record in records) {
    final payload = record['payload'];
    if (payload is! Map ||
        (payload['repeat'] != null && payload['repeat'] != 'once') ||
        payload['isDone'] == true) {
      continue;
    }
    final start = DateTime.tryParse('${payload['start']}')?.toLocal();
    if (start == null ||
        !start.add(Duration(minutes: _duration(payload))).isBefore(now)) {
      continue;
    }
    result.add(
      MobileScheduleOccurrence(
        record: record,
        start: start,
        isDone: false,
        isRecurring: false,
      ),
    );
  }
  return result..sort((a, b) => b.start.compareTo(a.start));
}

Map<String, dynamic> toggleOccurrencePayload(MobileScheduleOccurrence item) {
  final payload = item.payload;
  if (!item.isRecurring) return {...payload, 'isDone': !item.isDone};
  final completed = (payload['completedOccurrences'] as List? ?? const [])
      .map((value) => value.toString())
      .toList();
  completed.removeWhere(
    (value) =>
        DateTime.tryParse(value)?.millisecondsSinceEpoch ==
        item.start.millisecondsSinceEpoch,
  );
  if (!item.isDone) completed.add(item.start.toUtc().toIso8601String());
  return {...payload, 'completedOccurrences': completed};
}

int _duration(Map payload) =>
    (num.tryParse('${payload['durationMinutes']}')?.round() ?? 60).clamp(
      5,
      1440,
    );
