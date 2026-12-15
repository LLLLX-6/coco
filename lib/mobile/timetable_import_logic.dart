import '../ai/timetable_models.dart';

List<int> parseCourseWeeks(String input) {
  final result = <int>{};
  final normalized = input
      .replaceAll('，', ',')
      .replaceAll('、', ',')
      .replaceAll('－', '-')
      .replaceAll('～', '-')
      .replaceAll('至', '-');
  for (final part in normalized.split(',')) {
    final match = RegExp(r'^(\d{1,2})(?:\s*-\s*(\d{1,2}))?\s*(单|双)?$')
        .firstMatch(part.trim());
    if (match == null) throw const FormatException('周次格式示例：1-16、1-16单、2,4,6');
    final first = int.parse(match.group(1)!);
    final last = int.parse(match.group(2) ?? match.group(1)!);
    if (first < 1 || last > 30 || first > last) {
      throw const FormatException('周次须在 1–30 周内');
    }
    for (var week = first; week <= last; week++) {
      if (match.group(3) == '单' && week.isEven) continue;
      if (match.group(3) == '双' && week.isOdd) continue;
      result.add(week);
    }
  }
  if (result.isEmpty) throw const FormatException('请填写上课周次');
  return result.toList()..sort();
}

Map<String, dynamic> courseSchedulePayload({
  required TimetableCourse course,
  required DateTime termMonday,
  required String weeksText,
  required String title,
  required String startTime,
  required String endTime,
  required String location,
  required int weekday,
}) {
  if (termMonday.weekday != DateTime.monday) {
    throw const FormatException('请选择学期第一周的周一');
  }
  if (title.trim().isEmpty) throw const FormatException('请填写课程名称');
  if (weekday < 1 || weekday > 7) throw const FormatException('请选择星期');
  final weeks = parseCourseWeeks(weeksText);
  final startParts = _timeParts(startTime);
  final endParts = _timeParts(endTime);
  final start = DateTime(
    termMonday.year,
    termMonday.month,
    termMonday.day + (weeks.first - 1) * 7 + weekday - 1,
    startParts.$1,
    startParts.$2,
  );
  final end = DateTime(
    start.year,
    start.month,
    start.day,
    endParts.$1,
    endParts.$2,
  );
  final duration = end.difference(start).inMinutes;
  if (duration < 5 || duration > 1440) {
    throw const FormatException('结束时间必须晚于开始时间');
  }
  return {
    'title': title.trim(),
    'location': location.trim(),
    'note': course.note,
    'start': start.toUtc().toIso8601String(),
    'durationMinutes': duration,
    'category': 'course',
    'repeat': 'weekly',
    'reminder': 'atTime',
    'isDone': false,
    'completedOccurrences': <String>[],
    'termStart': termMonday.toUtc().toIso8601String(),
    'courseWeeks': weeks,
  };
}

(int, int) _timeParts(String value) {
  final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(value.trim());
  if (match == null) throw const FormatException('时间格式应为 08:00');
  return (int.parse(match.group(1)!), int.parse(match.group(2)!));
}
