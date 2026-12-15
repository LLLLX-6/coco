class TimetableCourse {
  const TimetableCourse({
    required this.title,
    required this.weekday,
    required this.startTime,
    required this.endTime,
    required this.location,
    required this.weeks,
    required this.weekText,
    required this.note,
  });

  final String title;
  final int weekday;
  final String? startTime;
  final String? endTime;
  final String location;
  final List<int> weeks;
  final String weekText;
  final String note;

  factory TimetableCourse.fromJson(Map<String, dynamic> json) {
    final weekday = num.tryParse('${json['weekday']}')?.toInt() ?? 0;
    final weeks =
        (json['weeks'] as List? ?? const [])
            .map((value) => num.tryParse('$value')?.toInt())
            .whereType<int>()
            .where((value) => value >= 1 && value <= 30)
            .toSet()
            .toList()
          ..sort();
    return TimetableCourse(
      title: json['title']?.toString().trim() ?? '',
      weekday: weekday,
      startTime: _time(json['startTime']),
      endTime: _time(json['endTime']),
      location: json['location']?.toString().trim() ?? '',
      weeks: weeks,
      weekText: json['weekText']?.toString().trim() ?? '',
      note: json['note']?.toString().trim() ?? '',
    );
  }

  static String? _time(Object? value) {
    final text = value?.toString().trim();
    if (text == null || !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(text)) {
      return null;
    }
    return text;
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'weekday': weekday,
    'startTime': startTime,
    'endTime': endTime,
    'location': location,
    'weeks': weeks,
    'weekText': weekText,
    'note': note,
  };
}

class TimetableAnalysis {
  const TimetableAnalysis(this.courses, this.warnings);
  final List<TimetableCourse> courses;
  final List<String> warnings;

  factory TimetableAnalysis.fromJson(Map<String, dynamic> json) =>
      TimetableAnalysis(
        (json['courses'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (value) =>
                  TimetableCourse.fromJson(Map<String, dynamic>.from(value)),
            )
            .where(
              (value) =>
                  value.title.isNotEmpty &&
                  value.weekday >= 1 &&
                  value.weekday <= 7,
            )
            .toList(),
        (json['warnings'] as List? ?? const [])
            .map((value) => value.toString())
            .toList(),
      );

  Map<String, dynamic> toJson() => {
    'courses': courses.map((value) => value.toJson()).toList(),
    'warnings': warnings,
  };
}
