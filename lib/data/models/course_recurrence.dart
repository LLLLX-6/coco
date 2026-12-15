/// Returns whether a weekly course runs at [date]. Other weekly schedules
/// have no term boundary and continue to run as before.
bool courseRunsOn(DateTime date, DateTime? termStart, List<int> weeks) {
  if (termStart == null || weeks.isEmpty) return true;
  final day = DateTime.utc(date.year, date.month, date.day);
  final monday = DateTime.utc(termStart.year, termStart.month, termStart.day);
  final elapsed = day.difference(monday).inDays;
  if (elapsed < 0) return false;
  final week = elapsed ~/ 7 + 1;
  return week > 0 && weeks.contains(week);
}

bool courseHasEnded(DateTime date, DateTime? termStart, List<int> weeks) {
  if (termStart == null || weeks.isEmpty) return false;
  final monday = DateTime.utc(termStart.year, termStart.month, termStart.day);
  final lastDay = monday.add(Duration(
    days: weeks.reduce((a, b) => a > b ? a : b) * 7,
  ));
  return DateTime.utc(date.year, date.month, date.day).isAfter(lastDay);
}
